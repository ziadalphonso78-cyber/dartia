import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart_runner.dart';

/// One project as the relay takes it: the file a run starts from, the
/// `pubspec.yaml` that names its packages, and the files themselves.
class RelayProject {
  const RelayProject({
    required this.entry,
    required this.pubspec,
    required this.files,
  });

  /// The path inside the project of the file holding `main`, e.g. `main.dart`.
  final String entry;

  /// The `pubspec.yaml` the project runs with.
  final String pubspec;

  /// Path inside the project to its text.
  final Map<String, String> files;

  Map<String, Object?> toJson() => <String, Object?>{
    'entry': entry,
    'pubspec': pubspec,
    'files': <Map<String, String>>[
      for (final entry in files.entries)
        <String, String>{'path': entry.key, 'content': entry.value},
    ],
  };
}

/// What the relay answered about one job.
class RelayAnswer {
  const RelayAnswer({
    required this.status,
    this.result,
    this.cached = false,
    this.seconds = 0,
    this.error = '',
    this.jobId = '',
  });

  /// `running` or `done`.
  final String status;

  /// The run's answer, once [status] is `done`.
  final Map<String, Object?>? result;

  final bool cached;
  final int seconds;

  /// Why the relay could not be asked at all.
  final String error;

  /// The job the relay started, which the answer is asked for by.
  final String jobId;

  bool get isDone => status == 'done';

  factory RelayAnswer.fromJson(Map<String, Object?> json) {
    final result = json['result'];
    return RelayAnswer(
      status: (json['status'] as String?) ?? 'running',
      result: result is Map ? Map<String, Object?>.from(result) : null,
      cached: json['cached'] == true,
      seconds: (json['seconds'] as num?)?.toInt() ?? 0,
      jobId: (json['jobId'] as String?) ?? '',
    );
  }
}

/// Sends one request and returns what came back, so the runner can be tested
/// without a network.
typedef RelaySender = Future<RelayHttpResponse> Function(
  String method,
  Uri url,
  String body,
);

class RelayHttpResponse {
  const RelayHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// Runs a whole project on a runner the app does not own.
///
/// The relay starts one job, hands the project over, and the job runs on a
/// machine of its own. This class is the app's side of that conversation: start
/// a job, then ask for its answer until it has one. A free runner is asleep
/// until someone asks, so the first wait can be a minute before the compile
/// even starts; [coldStart] is what the sheet says while that is happening.
class RelayRunner {
  RelayRunner({
    required this.baseUrl,
    RelaySender? sender,
    this.pollInterval = const Duration(milliseconds: 400),
    this.waitLimit = const Duration(seconds: 180),
    this.requestTimeout = const Duration(seconds: 30),
  }) : _send = sender ?? _http;

  /// The relay's address, without a trailing slash.
  final String baseUrl;

  final RelaySender _send;

  /// How often the answer is asked for while a run is going. The relay answers
  /// in a moment and the run is short, so this is the difference between the
  /// run finishing and the sheet saying so: at 1.5 s a run that took six
  /// seconds was shown as up to seven and a half.
  final Duration pollInterval;

  /// How long to keep asking before giving up on a job.
  final Duration waitLimit;

  final Duration requestTimeout;

  /// How long a job usually takes before it starts running the program.
  static const Duration coldStart = Duration(seconds: 75);

  Future<RunOutcome> run(RelayProject project) async {
    final RelayAnswer started;
    try {
      started = await _ask(
        'POST',
        _url('/run'),
        jsonEncode(project.toJson()),
      );
    } on Object catch (error) {
      return RunFailed('Could not reach the runner: $error');
    }
    if (started.error.isNotEmpty) return RunFailed(started.error);
    if (started.isDone) return _finished(started);

    final jobId = started.jobId;
    if (jobId.isEmpty) {
      return const RunFailed('The runner did not say which job it started.');
    }

    final deadline = DateTime.now().add(waitLimit);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollInterval);
      final RelayAnswer answer;
      try {
        answer = await _ask('GET', _url('/result/$jobId'), '');
      } on Object catch (error) {
        return RunFailed('Lost the runner: $error');
      }
      if (answer.error.isNotEmpty) return RunFailed(answer.error);
      if (answer.isDone) return _finished(answer);
    }
    return const RunFailed(
      'The runner did not finish in time. Try again, or run it as one file.',
    );
  }

  Uri _url(String path) => Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<RelayAnswer> _ask(String method, Uri url, String body) async {
    final response = await _send(method, url, body).timeout(requestTimeout);
    if (response.statusCode == 429) {
      return const RelayAnswer(
        status: 'done',
        result: <String, Object?>{'rateLimited': true},
      );
    }
    if (response.statusCode >= 400) {
      return RelayAnswer(
        status: 'done',
        error: 'The runner answered ${response.statusCode}: '
            '${response.body.trim()}',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      return const RelayAnswer(
        status: 'done',
        error: 'The runner sent something that is not an answer.',
      );
    }
    if (decoded is! Map) {
      return const RelayAnswer(
        status: 'done',
        error: 'The runner sent something that is not an answer.',
      );
    }
    return RelayAnswer.fromJson(Map<String, Object?>.from(decoded));
  }

  RunOutcome _finished(RelayAnswer answer) {
    final result = answer.result;
    if (result == null) {
      return const RunFailed('The runner finished without saying what happened.');
    }
    if (result['rateLimited'] == true) return const RunRateLimited();
    final exitCode = result['exitCode'];
    return RunFinished(
      RunResult(
        output: _text(result['output']),
        error: _text(result['error']),
        status: (exitCode == 0) ? 'success' : 'error',
        exitCode: exitCode is int ? exitCode : int.tryParse(_text(exitCode)),
        truncated: result['truncated'] == true,
        timeSeconds: answer.seconds > 0 ? answer.seconds.toDouble() : null,
        cached: answer.cached,
        runner: _text(result['runner']),
      ),
    );
  }

  static String _text(Object? value) {
    if (value == null) return '';
    return value is String ? value : value.toString();
  }

  static Future<RelayHttpResponse> _http(
    String method,
    Uri url,
    String body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.openUrl(method, url);
      request.headers.set(HttpHeaders.userAgentHeader, 'Dartia/0.9');
      if (body.isNotEmpty) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(body));
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return RelayHttpResponse(statusCode: response.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}
