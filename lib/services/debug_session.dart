import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Where the debugger is: the file it stopped in, and the line.
class DebugLocation {
  const DebugLocation({required this.line, required this.function});

  final int line;
  final String function;

  @override
  String toString() => 'line $line in $function';
}

/// One debug session on the relay.
///
/// The relay keeps the project running with the Dart VM service on a loopback
/// port, proxies the JSON-RPC to this client, and keeps the VM service's own
/// token to itself. This class is the app's half: open a session, resume, step,
/// write to the program's stdin, and close it again. Closing is not optional —
/// a session that is left open holds the relay's one slot.
class DebugSessionClient {
  DebugSessionClient._({
    required this.sessionId,
    required this.seconds,
    required this.httpBase,
    required HttpClient http,
    required WebSocket rpc,
    required WebSocket output,
  })  :
        // ignore: prefer_initializing_formals
        _http = http,
        // ignore: prefer_initializing_formals
        _rpc = rpc,
        // ignore: prefer_initializing_formals
        _output = output;

  /// The relay's own address, for the calls that are not JSON-RPC.
  final String httpBase;

  final String sessionId;
  final int seconds;
  final HttpClient _http;
  final WebSocket _rpc;
  final WebSocket _output;

  final StreamController<String> _outputController = StreamController<String>.broadcast();
  final Map<String, Completer<Map<String, dynamic>>> _pending = <String, Completer<Map<String, dynamic>>>{};
  var _nextId = 0;
  String? _isolateId;
  String? _entryName;
  bool _closed = false;

  final List<String> _history = <String>[];

  /// What the program prints, as it prints it — starting from what it has
  /// already printed. A screen that opens a moment late still sees the first
  /// line instead of a program that looks silent.
  Stream<String> get output async* {
    yield* Stream<String>.fromIterable(List<String>.of(_history));
    yield* _outputController.stream;
  }

  bool get isClosed => _closed;

  /// Opens a session for one project and pauses it at the start, so a
  /// breakpoint can be set before the first line runs.
  static Future<DebugSessionClient> open({
    required Uri relay,
    required String entry,
    required String pubspec,
    required Map<String, String> files,
    HttpClient? httpClient,
  }) async {
    final http = httpClient ?? HttpClient();
    final body = jsonEncode({
      'entry': entry,
      'pubspec': pubspec,
      'files': [
        for (final file in files.entries)
          {'path': file.key, 'content': file.value},
      ],
    });
    final request = await http.postUrl(relay.resolve('/debug'));
    request.headers.contentType = ContentType.json;
    request.write(body);
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      final reason = response.statusCode == 429
          ? 'a debug session is already open on the relay; close it or wait '
              'for its time limit'
          : 'the relay answered ${response.statusCode}';
      throw StateError('$reason${text.trim().isEmpty ? '' : ' ($text)'}');
    }
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final id = decoded['sessionId'] as String;
    final base = relay.replace(
      scheme: relay.scheme == 'https' ? 'wss' : 'ws',
      path: '',
    );
    final rpc = await WebSocket.connect(base.resolve('/debug/$id/ws').toString());
    final output = await WebSocket.connect(base.resolve('/debug/$id/out').toString());
    final client = DebugSessionClient._(
      sessionId: id,
      seconds: decoded['seconds'] as int? ?? 180,
      httpBase: relay.resolve('/').toString().replaceAll(RegExp(r'/+$'), ''),
      http: http,
      rpc: rpc,
      output: output,
    );
    client._entryName = entry;
    client._listen();
    await client._handshake();
    return client;
  }

  void _listen() {
    _rpc.listen((data) {
      final decoded = jsonDecode(data as String) as Map<String, dynamic>;
      final id = decoded['id'];
      if (id is! String) return;
      final completer = _pending.remove(id);
      completer?.complete(decoded);
    }, onDone: () => _markClosed());
    _output.listen((data) {
      final text = (data as String).replaceAll('\r\n', '\n');
      if (_outputController.isClosed) return;
      // The VM service says where it listens on the program's own output. That
      // is the relay's business, not the person's program, so it is dropped.
      if (text.contains('VM service is listening') ||
          text.contains('DevTools debugger and profiler')) {
        return;
      }
      _history.add(text);
      _outputController.add(text);
    }, onDone: _markClosed);
  }

  void _markClosed() {
    if (_closed) return;
    _closed = true;
    if (!_outputController.isClosed) _outputController.close();
  }

  Future<Map<String, dynamic>> _call(String method, [Map<String, Object?> params = const {}]) async {
    if (_closed) throw StateError('the session is closed');
    final id = '${_nextId++}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _rpc.add(jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
    return completer.future.timeout(const Duration(seconds: 15));
  }

  /// Finds the isolate and the entry script the app is debugging.
  Future<void> _handshake() async {
    final vm = await _call('getVM');
    final isolates = ((vm['result'] as Map?)?['isolates'] as List?) ?? const [];
    if (isolates.isEmpty) throw StateError('the relay started no isolate');
    _isolateId = (isolates.first as Map)['id'] as String;
  }

  /// The script id the entry file has inside the VM, which is what a
  /// breakpoint is set on.
  Future<String> _entryScriptId() async {
    final isolate = await _call('getIsolate', {'isolateId': _isolateId});
    final libraries = ((isolate['result'] as Map?)?['libraries'] as List?) ?? const [];
    final root = (isolate['result'] as Map?)?['rootLib'];
    final rootId = root is Map ? root['id'] : (libraries.isEmpty ? null : (libraries.first as Map)['id']);
    final library = await _call('getObject', {'isolateId': _isolateId, 'objectId': rootId});
    final scripts = ((library['result'] as Map?)?['scripts'] as List?) ?? const [];
    if (scripts.isEmpty) throw StateError('the entry file has no script');
    final match = scripts.cast<Map>().firstWhere(
          (script) => '${script['uri']}'.endsWith('/${_entryName ?? 'main.dart'}'),
          orElse: () => scripts.first as Map,
        );
    return match['id'] as String;
  }

  /// Stops on [line] of the entry file. Called before the first resume, so the
  /// program stops before it runs the line.
  Future<void> breakpointAt(int line) async {
    final scriptId = await _entryScriptId();
    await _call('addBreakpoint', {
      'isolateId': _isolateId,
      'scriptId': scriptId,
      'line': line,
    });
  }

  Future<void> resume() => _call('resume', {'isolateId': _isolateId});

  Future<void> stepOver() => _call('resume', {'isolateId': _isolateId, 'step': 'Over'});

  Future<void> stepInto() => _call('resume', {'isolateId': _isolateId, 'step': 'Into'});

  Future<void> stepOut() => _call('resume', {'isolateId': _isolateId, 'step': 'Out'});

  Future<void> pause() => _call('pause', {'isolateId': _isolateId});

  /// Where the program is now, or null while it is running.
  Future<DebugLocation?> where() async {
    try {
      final stack = await _call('getStack', {'isolateId': _isolateId});
      final frames = ((stack['result'] as Map?)?['frames'] as List?) ?? const [];
      if (frames.isEmpty) return null;
      final frame = frames.first as Map;
      final location = frame['location'] as Map? ?? const {};
      final function = frame['function'] is Map ? (frame['function'] as Map)['name'] : null;
      return DebugLocation(
        line: location['line'] as int? ?? 0,
        function: '${function ?? 'main'}',
      );
    } on Object {
      return null;
    }
  }

  /// Real bytes to the program's stdin, as if they were typed.
  Future<void> writeStdin(String text) async {
    final request = await _http.postUrl(
      Uri.parse('$httpBase/debug/$sessionId/stdin'),
    );
    request.headers.contentType = ContentType.text;
    request.write(text);
    final response = await request.close();
    await response.drain<void>();
  }

  /// Ends the session now: the relay kills the program and frees its one slot.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      final request = await _http.deleteUrl(
        Uri.parse('$httpBase/debug/$sessionId'),
      );
      final response = await request.close();
      await response.drain<void>();
    } on Object {
      // The relay may have closed it already.
    }
    await _rpc.close();
    await _output.close();
    _http.close(force: true);
    if (!_outputController.isClosed) await _outputController.close();
  }
}
