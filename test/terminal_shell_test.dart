import 'dart:io';

import 'package:dart_code_editor/services/terminal_shell.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where a busybox for this machine can be found.
///
/// The app ships an ARM build for the phone; a desktop needs its own, so the
/// test takes the one it is pointed at and skips when there is none. On a
/// machine with no pseudo terminal library the whole file skips: a test that
/// cannot start a shell has nothing to say about one.
const _busyboxCandidates = <String>[
  '/tmp/bbx/busybox.so',
  '/usr/bin/busybox',
  '/bin/busybox',
];

String? _busyboxPath() {
  final fromEnv = Platform.environment['DARTA_BUSYBOX'];
  for (final path in [
    if (fromEnv != null && fromEnv.isNotEmpty) fromEnv,
    ..._busyboxCandidates,
  ]) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

void main() {
  group('the bundled shell is started as the sh applet', () {
    test('the arguments name the applet and ask for an interactive shell', () {
      // This is the whole bug: busybox picks its applet from the name it is
      // started under, so the name and the first argument have to agree.
      expect(terminalShellArguments('/data/app/x/lib/arm64/busybox.so'),
          const ['sh', '-i']);
      expect(terminalShellArguments('busybox.so'), const ['sh', '-i']);
      expect(terminalShellArguments('/system/bin/sh'), isEmpty);
      expect(terminalShellArguments('/bin/sh'), isEmpty);
    });

    test('the app looks for the shell under a name busybox recognises', () {
      expect(bundledShellName, 'busybox.so');
      expect(bundledShellName.endsWith('.so'), isTrue,
          reason: 'Android only unpacks .so files out of the APK');
      expect(bundledShellName.startsWith('busybox'), isTrue,
          reason: 'busybox only reads its applet from the arguments when the '
              'name it is started under begins with "busybox"');
    });
  });

  group('the shell the app ships answers as sh', () {
    Directory? scratch;
    String shell = '';

    setUpAll(() {
      final source = _busyboxPath();
      if (source == null) return;
      scratch = Directory.systemTemp.createTempSync('dartia-shell-');
      // The name is the point: the app ships the binary as busybox.so, and a
      // copy under any other name would not prove what runs on the phone.
      shell = '${scratch!.path}/busybox.so';
      File(source).copySync(shell);
      Process.runSync('chmod', ['755', shell]);
    });

    tearDownAll(() {
      // A machine without busybox never made a folder, and that is not a
      // failure: it is the same skip the tests take.
      final dir = scratch;
      if (dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('busybox.so started with the app arguments is the sh applet', () async {
      if (_busyboxPath() == null) {
        markTestSkipped('no busybox on this machine');
        return;
      }
      // What the app starts, minus the pseudo terminal: the same binary, the
      // same arguments, the same name.
      final arguments = terminalShellArguments(shell);
      expect(arguments, const ['sh', '-i']);

      final result = await Process.run(shell, [...arguments.take(1), '-c', r'echo applet=$0']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('applet=sh'),
          reason: 'the shell did not run as sh: ${result.stdout}${result.stderr}');
    });

    test('the old name is the bug that showed on the phone', () async {
      if (_busyboxPath() == null) {
        markTestSkipped('no busybox on this machine');
        return;
      }
      final wrongName = '${scratch!.path}/libbusybox.so';
      File(shell).copySync(wrongName);
      Process.runSync('chmod', ['755', wrongName]);

      // Exactly what a phone showed: the applet is the file name, and busybox
      // has no applet by that name, so the shell never becomes a shell.
      final result = await Process.run(wrongName, const ['sh', '-i']);
      final said = '${result.stdout}${result.stderr}';
      expect(said, contains('applet not found'), reason: said);
      expect(result.exitCode, isNot(0), reason: said);
    });
  });
}
