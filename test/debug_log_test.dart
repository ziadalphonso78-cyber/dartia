import 'package:dart_code_editor/services/debug_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a step that exited cleanly is not a failure', () {
    final step = DebugStep(
      command: 'dart main.dart',
      directory: '/storage/emulated/0/Documents',
      files: const <DebugFile>[DebugFile('main.dart', 120), DebugFile('math.dart', 40)],
      output: '5\n',
      exitCode: 0,
    );
    expect(step.failed, isFalse);
    expect(step.bytes, 160);
  });

  test('an error on the stream, or an exit code, marks the step', () {
    final withError = DebugStep(
      command: 'dart main.dart',
      directory: '/tmp',
      error: 'Unhandled exception',
      exitCode: 0,
    );
    final withCode = DebugStep(
      command: 'dart main.dart',
      directory: '/tmp',
      exitCode: 254,
    );
    final stopped = DebugStep(
      command: 'dart gone.dart',
      directory: '/tmp',
      exitCode: 254,
      note: 'dart: no such file: gone.dart',
    );
    expect(withError.failed, isTrue);
    expect(withCode.failed, isTrue);
    expect(stopped.failed, isTrue);
  });

  test('the log keeps the newest step first and can be emptied', () {
    final log = DebugLog();
    log.add(DebugStep(command: 'first', directory: '/tmp'));
    log.add(DebugStep(command: 'second', directory: '/tmp'));
    expect(log.steps.map((step) => step.command), <String>['second', 'first']);
    log.clear();
    expect(log.isEmpty, isTrue);
  });

  test('sizes and times read the way a person says them', () {
    expect(debugSize(900), '900 B');
    expect(debugSize(2048), '2.0 KB');
    expect(debugSize(3 * 1024 * 1024), '3.0 MB');
    expect(debugSeconds(const Duration(milliseconds: 2400)), '2.4 s');
    expect(debugSeconds(const Duration(seconds: 12)), '12 s');
  });
}
