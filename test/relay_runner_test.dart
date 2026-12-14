import 'dart:convert';

import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/relay_runner.dart';
import 'package:flutter_test/flutter_test.dart';

const RelayProject project = RelayProject(
  entry: 'main.dart',
  pubspec: "name: demo\nenvironment:\n  sdk: ^3.0.0\n",
  files: <String, String>{
    'main.dart':
        "import 'package:path/path.dart' as p;\n"
        "void main() => print(p.join('a', 'b'));\n",
  },
);

/// Answers the way the relay does, from a list of prepared bodies.
RelaySender senderOf(List<String> bodies, {int status = 200}) {
  var calls = 0;
  return (method, url, body) async {
    final index = calls < bodies.length ? calls : bodies.length - 1;
    calls += 1;
    return RelayHttpResponse(statusCode: status, body: bodies[index]);
  };
}

void main() {
  group('the project as the relay takes it', () {
    test('carries the entry, the pubspec and every file', () {
      final json = project.toJson();
      expect(json['entry'], 'main.dart');
      expect(json['pubspec'] as String, contains('name: demo'));
      final files = json['files']! as List<Map<String, String>>;
      expect(files.single['path'], 'main.dart');
      expect(files.single['content'], contains('package:path'));
    });
  });

  group('a run', () {
    test('waits for the job and reports what it printed', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        pollInterval: const Duration(milliseconds: 1),
        sender: senderOf(<String>[
          jsonEncode(<String, Object?>{'status': 'running', 'jobId': 'j1'}),
          jsonEncode(<String, Object?>{'status': 'running', 'jobId': 'j1'}),
          jsonEncode(<String, Object?>{
            'status': 'done',
            'seconds': 34,
            'result': <String, Object?>{
              'output': 'a/b\n',
              'error': '',
              'exitCode': 0,
              'runner': 'github-actions',
            },
          }),
        ]),
      );
      final outcome = await runner.run(project);
      expect(outcome, isA<RunFinished>());
      final result = (outcome as RunFinished).result;
      expect(result.output, 'a/b\n');
      expect(result.isSuccess, isTrue);
      expect(result.runner, 'github-actions');
      expect(result.cached, isFalse);
    });

    test('a compile failure comes back with the compiler text', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        pollInterval: const Duration(milliseconds: 1),
        sender: senderOf(<String>[
          jsonEncode(<String, Object?>{
            'status': 'done',
            'jobId': 'j2',
            'result': <String, Object?>{
              'output': '',
              'error': "lib/app.dart:3:9: Error: Undefined name 'x'.",
              'exitCode': 254,
            },
          }),
        ]),
      );
      final outcome = await runner.run(project);
      final result = (outcome as RunFinished).result;
      expect(result.compileFailed, isTrue);
      expect(result.error, contains('lib/app.dart:3:9'));
    });

    test('a saved answer says it is one', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        sender: senderOf(<String>[
          jsonEncode(<String, Object?>{
            'status': 'done',
            'cached': true,
            'result': <String, Object?>{'output': 'a/b\n', 'exitCode': 0},
          }),
        ]),
      );
      final result = ((await runner.run(project)) as RunFinished).result;
      expect(result.cached, isTrue);
    });

    test('a relay that is down is a clear failure, not a hang', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        sender: (method, url, body) async => throw const _NoNetwork(),
      );
      final outcome = await runner.run(project);
      expect(outcome, isA<RunFailed>());
      expect((outcome as RunFailed).message, contains('Could not reach'));
    });

    test('an error from the relay is passed on', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        sender: senderOf(<String>[
          jsonEncode(<String, Object?>{'error': 'no such path'}),
        ], status: 404),
      );
      final outcome = await runner.run(project);
      expect((outcome as RunFailed).message, contains('404'));
    });

    test('a job that never finishes stops at the limit', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        pollInterval: const Duration(milliseconds: 1),
        waitLimit: const Duration(milliseconds: 30),
        sender: senderOf(<String>[
          jsonEncode(<String, Object?>{'status': 'running', 'jobId': 'j3'}),
        ]),
      );
      final outcome = await runner.run(project);
      expect((outcome as RunFailed).message, contains('did not finish in time'));
    });

    test('a run the relay rate limits says so', () async {
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        sender: senderOf(<String>['{}'], status: 429),
      );
      expect(await runner.run(project), isA<RunRateLimited>());
    });
  });
}

/// A stand-in for a network that is not there.
class _NoNetwork implements Exception {
  const _NoNetwork();

  @override
  String toString() => 'no network';
}
