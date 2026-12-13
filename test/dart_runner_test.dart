import 'dart:io';

import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:flutter_test/flutter_test.dart';

/// A canned answer from the run service, so these tests never touch the
/// network.
DartRunner runnerAnswering({required int statusCode, required String body}) {
  return DartRunner(
    sender: (code, stdin) async =>
        RunHttpResponse(statusCode: statusCode, body: body),
  );
}

void main() {
  test('a clean run reports the output and exit 0', () async {
    final runner = runnerAnswering(
      statusCode: 200,
      body:
          '{"output":"hello\\n","error":"","status":"success",'
          '"exit_code":0,"truncated":false,"time":"0.3501","memory":"223280"}',
    );

    final outcome = await runner.run('void main() { print("hello"); }');

    expect(outcome, isA<RunFinished>());
    final result = (outcome as RunFinished).result;
    expect(result.output, 'hello\n');
    expect(result.exitCode, 0);
    expect(result.isSuccess, isTrue);
    expect(result.timeSeconds, closeTo(0.35, 0.001));
    expect(result.memoryKb, 223280);
    expect(result.truncated, isFalse);
  });

  test('an uncaught exception keeps stdout and reports exit 255', () async {
    final runner = runnerAnswering(
      statusCode: 200,
      body:
          '{"output":"before\\n","error":"Unhandled exception:\\nBad state: boom",'
          '"status":"error","exit_code":255,"truncated":false}',
    );

    final result = (await runner.run('void main() {}') as RunFinished).result;

    expect(result.isSuccess, isFalse);
    expect(result.exitCode, 255);
    expect(result.output, 'before\n');
    expect(result.error, contains('Bad state: boom'));
    expect(result.compileFailed, isFalse);
  });

  test('a compile failure is recognised by its exit code', () async {
    final runner = runnerAnswering(
      statusCode: 200,
      body:
          '{"output":"","error":"code.dart:1:23: Error: A value of type ...",'
          '"status":"error","exit_code":254}',
    );

    final result = (await runner.run('void main() {}') as RunFinished).result;

    expect(result.compileFailed, isTrue);
    expect(result.timedOut, isFalse);
    expect(result.error, contains('Error'));
  });

  test('the service time limit is recognised', () async {
    final runner = runnerAnswering(
      statusCode: 200,
      body:
          '{"output":"","error":"","status":"error","exit_code":124,'
          '"time":"5.0162","truncated":false}',
    );

    final result = (await runner.run('void main() {}') as RunFinished).result;

    expect(result.timedOut, isTrue);
    expect(result.isSuccess, isFalse);
  });

  test('output the service cut off is flagged', () async {
    final runner = runnerAnswering(
      statusCode: 200,
      body:
          '{"output":"line\\n","error":"","status":"success","exit_code":0,'
          '"truncated":true}',
    );

    final result = (await runner.run('void main() {}') as RunFinished).result;

    expect(result.truncated, isTrue);
  });

  test('429 is the hourly limit, not a broken run', () async {
    final runner = runnerAnswering(statusCode: 429, body: '');

    final outcome = await runner.run('void main() {}');

    expect(outcome, isA<RunRateLimited>());
  });

  test('a server error is a failure and does not throw', () async {
    final runner = runnerAnswering(
      statusCode: 503,
      body: 'no healthy upstream',
    );

    final outcome = await runner.run('void main() {}');

    expect(outcome, isA<RunFailed>());
    expect((outcome as RunFailed).message, contains('503'));
  });

  test('a response that is not a run is a failure, not a crash', () async {
    final runner = runnerAnswering(statusCode: 200, body: '<html>hello</html>');

    final outcome = await runner.run('void main() {}');

    expect(outcome, isA<RunFailed>());
  });

  test('a network error is reported as a failure', () async {
    final runner = DartRunner(
      sender: (code, stdin) async => throw const SocketException('offline'),
    );

    final outcome = await runner.run('void main() {}');

    expect(outcome, isA<RunFailed>());
    expect((outcome as RunFailed).message, contains('connection'));
  });

  test(
    'an answer that never comes times out instead of hanging forever',
    () async {
      final runner = DartRunner(
        timeout: const Duration(milliseconds: 50),
        sender: (code, stdin) => Future<RunHttpResponse>.delayed(
          const Duration(seconds: 5),
          () => const RunHttpResponse(statusCode: 200, body: '{}'),
        ),
      );

      final outcome = await runner.run('void main() {}');

      expect(outcome, isA<RunFailed>());
      expect((outcome as RunFailed).message, contains('in time'));
    },
  );

  test('the code and stdin are what reach the service', () async {
    String? sentCode;
    String? sentStdin;
    final runner = DartRunner(
      sender: (code, stdin) async {
        sentCode = code;
        sentStdin = stdin;
        return const RunHttpResponse(
          statusCode: 200,
          body: '{"status":"success","exit_code":0}',
        );
      },
    );

    await runner.run('void main() { print(1); }', stdin: 'ziad');

    expect(sentCode, 'void main() { print(1); }');
    expect(sentStdin, 'ziad');
    expect(
      DartRunner.compilerId,
      'dart-3.13',
      reason: 'Dart 3.13 is the version the guest service actually runs',
    );
    expect(DartRunner.endpoint, contains('onlinecompiler.io'));
  });

  test('missing fields do not throw', () async {
    final runner = runnerAnswering(statusCode: 200, body: '{}');

    final outcome = await runner.run('void main() {}');

    expect(outcome, isA<RunFinished>());
    final result = (outcome as RunFinished).result;
    expect(result.output, '');
    expect(result.exitCode, isNull);
    expect(result.isSuccess, isFalse);
  });
}
