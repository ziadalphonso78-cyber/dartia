import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the run service said about one run.
class RunResult {
  const RunResult({
    this.output = '',
    this.error = '',
    this.status = '',
    this.exitCode,
    this.truncated = false,
    this.timeSeconds,
    this.memoryKb,
    this.cached = false,
    this.runner = '',
  });

  /// Everything the program printed.
  final String output;

  /// The compiler's or the program's error output.
  final String error;

  /// `success` or `error`, as the service reports it.
  final String status;

  /// The process exit code. 0 is a clean run, 124 is the service's time limit,
  /// 254 is a compile failure, 255 is an uncaught exception.
  final int? exitCode;

  /// True when the service cut the output off at its size limit (64 KB).
  final bool truncated;

  final double? timeSeconds;
  final int? memoryKb;

  /// True when the answer is a saved one from an identical project rather than
  /// a run that just happened.
  final bool cached;

  /// Which runner produced the answer, when it is not the shared service.
  final String runner;

  bool get isSuccess => status == 'success' && exitCode == 0;
  bool get timedOut => exitCode == 124;
  bool get compileFailed => exitCode == 254;
}

/// The three ways a run can end.
sealed class RunOutcome {
  const RunOutcome();
}

/// The code ran and the service reported what happened, successfully or not.
final class RunFinished extends RunOutcome {
  const RunFinished(this.result);

  final RunResult result;
}

/// The free hourly allowance is used up (HTTP 429).
final class RunRateLimited extends RunOutcome {
  const RunRateLimited();
}

/// The run never happened: no network, no answer, or a response that made no
/// sense.
final class RunFailed extends RunOutcome {
  const RunFailed(this.message);

  final String message;
}

/// A raw response from the service, so the parsing above can be tested without
/// a network.
class RunHttpResponse {
  const RunHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

typedef RunSender = Future<RunHttpResponse> Function(String code, String stdin);

/// Runs Dart by sending the code to a service that compiles and executes it.
///
/// Nothing on a phone can run Dart: there is no Dart SDK in the app, and a
/// store build cannot ship one. So the code leaves the device, is run by the
/// service, and comes back as text.
///
/// The service is onlinecompiler.io's guest endpoint: no key, no account, and
/// it runs Dart 3.13. The guest allowance is 20 runs per hour per address, so a
/// 429 is a normal answer, not a bug, and it is surfaced as one.
class DartRunner {
  DartRunner({RunSender? sender, this.timeout = const Duration(seconds: 30)})
    : _send = sender ?? _post;

  static const String endpoint =
      'https://api.onlinecompiler.io/api/guest/run-code/';

  /// The compiler id the service uses for Dart 3.13.
  static const String compilerId = 'dart-3.13';

  /// The output the service keeps is 64 KB.
  static const int outputLimitBytes = 65536;

  final RunSender _send;
  final Duration timeout;

  Future<RunOutcome> run(String code, {String stdin = ''}) async {
    final RunHttpResponse response;
    try {
      response = await _send(code, stdin).timeout(timeout);
    } on TimeoutException {
      return const RunFailed('The run service did not answer in time.');
    } on SocketException {
      return const RunFailed(
        'Could not reach the run service. Check the connection.',
      );
    } catch (error) {
      return RunFailed('Could not run the code: $error');
    }

    if (response.statusCode == 429) return const RunRateLimited();
    if (response.statusCode != 200) {
      return RunFailed('The run service answered ${response.statusCode}.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (error) {
      return RunFailed('Could not read the run service response: $error');
    }
    if (decoded is! Map) {
      return const RunFailed(
        'The run service sent something that is not a run.',
      );
    }

    final rawTime = decoded['time'];
    final rawMemory = decoded['memory'];
    final rawExit = decoded['exit_code'];
    return RunFinished(
      RunResult(
        output: _asString(decoded['output']),
        error: _asString(decoded['error']),
        status: _asString(decoded['status']),
        exitCode: rawExit is int ? rawExit : int.tryParse(_asString(rawExit)),
        truncated: decoded['truncated'] == true,
        timeSeconds: rawTime is num
            ? rawTime.toDouble()
            : double.tryParse(_asString(rawTime)),
        memoryKb: rawMemory is num
            ? rawMemory.toInt()
            : int.tryParse(_asString(rawMemory)),
      ),
    );
  }

  static String _asString(Object? value) {
    if (value == null) return '';
    return value is String ? value : value.toString();
  }

  static Future<RunHttpResponse> _post(String code, String stdin) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(Uri.parse(endpoint));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.userAgentHeader, 'Dartia/0.2');
      request.add(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'compiler': compilerId,
            'code': code,
            if (stdin.isNotEmpty) 'input': stdin,
          }),
        ),
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return RunHttpResponse(statusCode: response.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }
}
