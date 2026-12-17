import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter_pty/flutter_pty.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:xterm/xterm.dart';

import '../services/debug_log.dart';
import '../services/editor_settings.dart';
import '../services/storage_access.dart';
import '../services/terminal_commands.dart';
import '../services/terminal_shell.dart';
import '../widgets/debugger_panel.dart';

/// A shell running on this device, in a real terminal.
///
/// The old terminal sent a command to the run service and showed what came
/// back. This one is a process of its own on the phone, on the other end of a
/// pseudo terminal: it has a working directory, an environment, a prompt, and
/// Ctrl-C means what it means.
class TerminalBetaScreen extends StatefulWidget {
  const TerminalBetaScreen({
    super.key,
    this.startPty,
    this.resolveStart,
    this.storageAccess,
    this.settingsStore,
    this.terminal,
    this.textStyle,
    this.title = 'Terminal',
    this.probeWindow = const Duration(milliseconds: 1500),
  });

  /// The terminal to draw. The screen makes its own; a test hands in one so it
  /// can read the screen's text as a person would.
  final Terminal? terminal;

  /// The font the terminal draws with. The default is the platform's
  /// monospace; a run that carries its own font names it here.
  final TerminalStyle? textStyle;

  /// How a shell is started, given the executable and its arguments. The
  /// screen starts busybox itself; a test hands in its own so the same widgets
  /// can be driven without a phone.
  final Pty Function(String executable, List<String> arguments)? startPty;

  /// Where the shell should start. The screen works it out from the device; a
  /// test hands in its own so both answers can be driven.
  final Future<TerminalStart> Function()? resolveStart;

  /// Reaching the storage permission, which the screen offers to turn on.
  final StorageAccess? storageAccess;

  /// Where the settings live, so `dart` knows which relay to ask.
  final SettingsStore? settingsStore;

  final String title;

  /// How long a shell is watched before it is called running. A test that has
  /// its own clock passes zero and takes the shell as it is.
  final Duration probeWindow;

  @override
  State<TerminalBetaScreen> createState() => _TerminalBetaScreenState();
}

class _TerminalBetaScreenState extends State<TerminalBetaScreen> {
  late final Terminal _terminal =
      widget.terminal ?? Terminal(maxLines: 5000);
  final TerminalController _controller = TerminalController();
  Pty? _pty;
  bool _ctrl = false;
  String? _failure;
  TerminalStart? _startInfo;
  bool _askedForAccess = false;
  String _line = '';
  String _relayUrl = '';
  /// The folder the shell is in, as far as the app can tell: it starts where
  /// the shell started and follows the `cd`s it watches go by.
  String? _cwd;

  /// Every command the app ran, kept so the debugger can show it apart from
  /// the terminal's own text.
  final DebugLog _debug = DebugLog();
  bool _bannerDismissed = false;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = _onTyped;
    _terminal.onResize = (width, height, pixelWidth, pixelHeight) =>
        _pty?.resize(width, height);
    unawaited(_loadRelay());
    _start();
  }

  Future<void> _loadRelay() async {
    try {
      final settings = await (widget.settingsStore ?? SettingsStore()).load();
      if (mounted) _relayUrl = settings.relayUrl;
    } on Object {
      // No settings is the same as no relay: `dart` says so when it is used.
    }
  }

  /// Watches what is typed before the shell gets it, so the app can answer the
  /// two commands the phone cannot: `clear` that really clears, and `dart`
  /// that runs on the relay.
  void _onTyped(String data) {
    for (final char in data.split('')) {
      if (char == '\r' || char == '\n') {
        final line = _line;
        _line = '';
        final command = parseTerminalCommand(line);
        if (command != null) {
          unawaited(_answer(command, line));
          continue;
        }
        _noteChangeOfFolder(line);
        _pty?.write(utf8.encode(char));
        continue;
      }
      if (char == '\u0003') {
        _line = '';
      } else if (char == '\u007f' || char == '\b') {
        if (_line.isNotEmpty) _line = _line.substring(0, _line.length - 1);
      } else if (char.codeUnitAt(0) >= 0x20) {
        _line += char;
      }
      _pty?.write(utf8.encode(char));
    }
  }

  /// Follows the `cd`s the shell is about to run, so a path typed after one
  /// is read in the folder the person is actually standing in.
  void _noteChangeOfFolder(String line) {
    final match = RegExp(r'^\s*cd(?:\s+(.+?))?\s*$').firstMatch(line);
    if (match == null) return;
    final target = match.group(1)?.trim();
    final here = _cwd;
    if (here == null) return;
    if (target == null || target == '~' || target == '-') {
      // A bare cd goes to HOME, which is the folder the shell started in.
      _cwd = _startInfo?.directory ?? here;
      return;
    }
    final next = target.startsWith('/')
        ? target
        : p.normalize(p.join(here, target));
    if (Directory(next).existsSync()) _cwd = next;
  }

  /// Answers a command the shell does not get to see.
  Future<void> _answer(TerminalCommand command, String line) async {
    // The characters were echoed as they were typed, so the shell is holding a
    // line it must not run: Ctrl-U takes it back before anything else happens.
    _pty?.write(utf8.encode('\u0015'));
    switch (command) {
      case ClearScreen():
        // The shell's own clear only scrolls the old lines out of sight and
        // leaves the caret on the last row, so the next output lands under a
        // screen that is still there. Take the lines away for good and put the
        // caret back on the first row, then let the shell redraw its prompt
        // there.
        _terminal.buffer.clearScrollback();
        _terminal.eraseDisplay();
        _terminal.buffer.setCursorX(0);
        _terminal.buffer.setCursorY(0);
        _pty?.write(utf8.encode('clear\r'));
      case RelayDartRun(:final path):
        final directory = _cwd ?? _startInfo?.directory ?? '.';
        final entry = p.isAbsolute(path) ? path : p.join(directory, path);
        if (!File(entry).existsSync()) {
          // Said here, before the relay is asked: a phone has no dart of its
          // own, so a missing file is the end of it. A folder the app may not
          // read is a different answer from a file that is not there.
          if (!canEnterDirectory(directory)) {
            _note('dart: this app cannot read $directory yet. Turn on "All files '
                'access" from the banner above, then try again.');
          } else {
            _note('dart: no such file: $path (looked in $directory)');
          }
          _pty?.write(utf8.encode('\r'));
          return;
        }
        _note('dart → relay: $line');
        final clock = Stopwatch()..start();
        final result = await runDartOnRelay(
          directory: directory,
          entryPath: path,
          relayUrl: _relayUrl,
        );
        clock.stop();
        _debug.add(DebugStep(
          command: line.trim(),
          directory: directory,
          files: [
            for (final name in result.files)
              DebugFile(name, _sizeOf(p.join(directory, name))),
          ],
          packages: result.packages,
          output: result.exitCode == 0 ? result.text : '',
          error: result.exitCode == 0 ? '' : result.text,
          exitCode: result.exitCode,
          note: result.note,
          elapsed: clock.elapsed,
          at: DateTime.now(),
        ));
        final text = result.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\n', '\r\n');
        _terminal.write(text.endsWith('\r\n') ? text : '$text\r\n');
        _note('exit ${result.exitCode}');
        // The shell never saw the line, so it owes the screen a prompt.
        _pty?.write(utf8.encode('\r'));
    }
  }

  /// How big a file is, without failing the whole step when it cannot be read.
  int _sizeOf(String path) {
    try {
      return File(path).lengthSync();
    } on Object {
      return 0;
    }
  }

  /// Writes a line the screen owns, so it reads as the app talking and not as
  /// something the shell printed.
  void _note(String line) => _terminal.write('[$line]\r\n');

  /// The shells this screen tries, in order. The first one that stays running
  /// is the one the person gets: the shell the app carries, and the phone's own
  /// as the one thing that is always there.
  List<_ShellCandidate> _candidates() {
    final bundled = terminalShell();
    final candidates = <_ShellCandidate>[
      _ShellCandidate(bundled, terminalShellArguments(bundled)),
    ];
    if (bundled != '/system/bin/sh') {
      candidates.add(const _ShellCandidate('/system/bin/sh', <String>[]));
    }
    return candidates;
  }

  Future<void> _start() async {
    final start = await (widget.resolveStart ?? terminalStartDirectory)();
    if (!mounted) return;
    setState(() => _startInfo = start);
    _cwd = start.directory;
    final unreadable = unreadableSharedFolders();
    if (unreadable.isNotEmpty) {
      // Said once, up front: a folder the app may not list is a shell command
      // that fails for a reason the person cannot see from the error.
      _note('not open to this app: ${unreadable.join(', ')} — '
          'turn on "All files access" from the banner to reach them');
    }
    if (start.note != null) {
      // Said before the shell speaks, so it reads as a note about where the
      // shell is rather than as something the shell printed.
      _note(start.note!);
    }

    final tried = <String>[];
    var lastResult = 'nothing was tried';
    for (final candidate in _candidates()) {
      tried.add(candidate.line);
      Pty pty;
      try {
        pty = widget.startPty?.call(candidate.executable, candidate.arguments) ??
            _ptyFor(candidate, start.directory);
      } on Object catch (error) {
        lastResult = '$error';
        continue;
      }
      final probe = await _probe(pty, window: widget.probeWindow);
      if (!probe.alive) {
        final said = probe.output.trim();
        lastResult = 'exit code ${probe.code ?? 'unknown'}'
            '${said.isEmpty ? ', with no output' : ', and it said: $said'}';
        continue;
      }
      _attach(pty, probe);
      return;
    }

    if (!mounted) return;
    // One message, and only when there is nothing to show: what was tried and
    // what came back, so the next report of it is worth something.
    setState(() => _failure = 'No shell could be started on this phone.\n\n'
        'Tried:\n${tried.map((line) => '· $line').join('\n')}\n\n'
        'Last result: $lastResult');
  }

  /// Watches a shell long enough to tell a shell that runs from one that dies
  /// at once, and keeps whatever it said either way.
  Future<_Probe> _probe(Pty pty, {required Duration window}) async {
    final said = StringBuffer();
    var exited = false;
    int? code;
    final subscription = pty.output.listen(
      (data) => said.write(utf8.decode(data, allowMalformed: true)),
    );
    unawaited(pty.exitCode.then((value) {
      exited = true;
      code = value;
    }));
    if (window > Duration.zero) {
      final deadline = DateTime.now().add(window);
      while (DateTime.now().isBefore(deadline) && !exited) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (exited) {
      // Give the last bytes a moment to arrive before saying it is over.
      if (window > Duration.zero) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      await subscription.cancel();
      return _Probe(alive: false, code: code, output: said.toString());
    }
    return _Probe(alive: true, output: said.toString(), subscription: subscription);
  }

  /// Hands a running shell to the screen, keeping what it already said.
  void _attach(Pty pty, _Probe probe) {
    _pty = pty;
    final already = probe.output;
    if (already.isNotEmpty) _terminal.write(already);
    probe.subscription?.onData(
      (data) => _terminal.write(utf8.decode(data, allowMalformed: true)),
    );
    probe.subscription?.onDone(() => _terminal.write('\r\n[the shell has ended]\r\n'));

  }

  Pty _ptyFor(_ShellCandidate candidate, String directory) => Pty.start(
    candidate.executable,
    arguments: candidate.arguments,
    workingDirectory: directory,
    rows: _terminal.viewHeight,
    columns: _terminal.viewWidth,
    environment: <String, String>{
      'TERM': 'xterm-256color',
      'HOME': directory,
      'PATH': '/system/bin:/system/xbin',
    },
  );

  /// Turns on "All files access", then starts the shell again in the folder it
  /// was meant for. Nothing happens when the app cannot ask.
  Future<void> _askForAccess() async {
    setState(() => _askedForAccess = true);
    final access = widget.storageAccess ?? StorageAccess();
    try {
      await access.openAllFilesSettings();
    } on Object {
      return;
    }
  }

  @override
  void dispose() {
    _pty?.kill();
    _controller.dispose();
    super.dispose();
  }

  /// The same run the terminal printed, taken apart.
  void _showDebugger() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Debugger',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: _debug.isEmpty ? null : _debug.clear,
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
            Expanded(child: DebuggerPanel(log: _debug)),
          ],
        ),
      ),
    );
  }

  void _key(TerminalKey key) => _terminal.keyInput(key);

  void _ctrlKey(TerminalKey key) {
    if (_ctrl) {
      _terminal.keyInput(key, ctrl: true);
      setState(() => _ctrl = false);
    } else {
      _terminal.keyInput(key);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Debugger',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: _showDebugger,
          ),
          IconButton(
            tooltip: 'Close the shell',
            icon: const Icon(Icons.close),
            onPressed: () {
              _pty?.kill();
              Navigator.of(context).maybePop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (_accessBannerVisible) _accessBanner(),
          Expanded(
            child: _failure == null
                ? TerminalView(
                    _terminal,
                    controller: _controller,
                    autofocus: true,
                    backgroundOpacity: 1,
                    textStyle: widget.textStyle ?? const TerminalStyle(),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('The shell did not start: $_failure'),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  _keyButton('Ctrl', active: _ctrl, onTap: () => setState(() => _ctrl = !_ctrl)),
                  _keyButton('Tab', onTap: () => _key(TerminalKey.tab)),
                  _keyButton('Esc', onTap: () => _key(TerminalKey.escape)),
                  _keyButton('↑', onTap: () => _ctrlKey(TerminalKey.arrowUp)),
                  _keyButton('↓', onTap: () => _ctrlKey(TerminalKey.arrowDown)),
                  _keyButton('←', onTap: () => _ctrlKey(TerminalKey.arrowLeft)),
                  _keyButton('→', onTap: () => _ctrlKey(TerminalKey.arrowRight)),
                  _keyButton('C', onTap: () => _terminal.keyInput(TerminalKey.keyC, ctrl: true)),
                  _keyButton('D', onTap: () => _terminal.keyInput(TerminalKey.keyD, ctrl: true)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// True while the app has not been able to open shared storage and has not
  /// been told to stop asking.
  bool get _accessBannerVisible =>
      (_startInfo?.needsAllFilesAccess ?? false) && !_askedForAccess && !_bannerDismissed;

  /// Says where the shell started and offers the one tap that changes it.
  Widget _accessBanner() {
    return MaterialBanner(
      content: Text(
        'The shell started in ${_startInfo?.directory ?? 'the app folder'}: '
        'shared storage is not open to this app yet.',
      ),
      actions: [
        TextButton(onPressed: _askForAccess, child: const Text('Allow access')),
        TextButton(
          onPressed: () => setState(() => _bannerDismissed = true),
          child: const Text('Not now'),
        ),
      ],
    );
  }

  Widget _keyButton(String label, {VoidCallback? onTap, bool active = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: active ? Theme.of(context).colorScheme.primaryContainer : null,
          minimumSize: const Size(44, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        child: Text(label, style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}

/// One way of starting a shell, and how to say it out loud.
class _ShellCandidate {
  const _ShellCandidate(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;

  String get line => [executable, ...arguments].join(' ');
}

/// What a shell did in the moment after it was started.
class _Probe {
  _Probe({required this.alive, this.code, required this.output, this.subscription});

  final bool alive;
  final int? code;
  final String output;
  final StreamSubscription<List<int>>? subscription;
}
