import 'dart:io';

import 'package:dart_code_editor/services/dart_runner.dart';

/// Runs one program through the app's own runner, over the real network, and
/// prints what came back. This is the check that the code the app ships can
/// actually reach the service and read its answer; the unit tests only prove
/// the parsing.
///
///     dart run tool/run_probe.dart
Future<void> main() async {
  final runner = DartRunner();
  final outcome = await runner.run('''
void main() {
  print('hello from dartia');
  final squares = [1, 2, 3].map((n) => n * n).toList();
  print(squares);
  print((1, 'record'));
}
''');

  switch (outcome) {
    case RunFinished(result: final result):
      stdout.writeln(
        'status=${result.status} exit=${result.exitCode} '
        'time=${result.timeSeconds}s memory=${result.memoryKb}kB '
        'truncated=${result.truncated}',
      );
      stdout.writeln('--- stdout ---');
      stdout.write(result.output);
      if (result.error.isNotEmpty) {
        stdout.writeln('--- error ---');
        stdout.write(result.error);
      }
    case RunRateLimited():
      stdout.writeln('rate limited: the free hourly allowance is used up');
    case RunFailed(message: final message):
      stdout.writeln('failed: $message');
  }
}
