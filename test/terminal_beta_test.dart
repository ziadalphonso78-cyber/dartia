import 'dart:io';

import 'package:dart_code_editor/screens/terminal_beta_screen.dart';
import 'package:dart_code_editor/services/terminal_shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pty/flutter_pty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

/// Starts the shell the way the screen does on a desktop run: the system's
/// own, on the other end of a pseudo terminal.
Pty startShell() => Pty.start(
  '/bin/sh',
  arguments: const ['-i'],
  environment: <String, String>{
    'TERM': 'xterm-256color',
    'PS1': r'$ ',
    'HOME': '/tmp',
  },
);

/// Waits until the screen says [needle], or gives up.
Future<bool> says(Terminal terminal, String needle,
    {Duration limit = const Duration(seconds: 15)}) async {
  final deadline = DateTime.now().add(limit);
  while (DateTime.now().isBefore(deadline)) {
    if (terminal.buffer.getText().contains(needle)) return true;
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
  return false;
}

const monoFont = 'DejaVu Sans Mono';

/// Loads a real monospace font, so the picture is the picture a person sees
/// and not the placeholder boxes a test draws without one.
Future<void> loadMonospaceFont() async {
  const path = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf';
  if (!File(path).existsSync()) return;
  final bytes = await File(path).readAsBytes();
  for (final family in <String>[monoFont, 'monospace']) {
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

void main() {
  setUpAll(loadMonospaceFont);

  testWidgets('a shell on a pseudo terminal answers on the screen',
      (tester) async {
    // The shell is a native extension: a machine without its shared library
    // (a bare CI runner, for one) has nothing to drive here. That is a skip,
    // not a failure, and it says so.
    try {
      final probe = Pty.start('/bin/sh', arguments: const ['-i']);
      probe.kill();
    } on Object catch (error) {
      markTestSkipped('no pseudo terminal on this machine: $error');
      return;
    }
    final terminal = Terminal(maxLines: 5000);
    await tester.binding.setSurfaceSize(const Size(900, 700));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: TerminalBetaScreen(
        terminal: terminal,
        startPty: (_, __) => startShell(),
        probeWindow: Duration.zero,
        textStyle: const TerminalStyle(fontFamily: monoFont, fontSize: 13),
      ),
    ));
    await tester.pump();

    await tester.runAsync(() async {
      // The prompt is the shell talking, not something the app wrote.
      expect(await says(terminal, r'$'), isTrue, reason: 'no prompt appeared');

      terminal.textInput('echo hi\n');
      expect(await says(terminal, 'hi'), isTrue, reason: 'echo hi did not answer');

      terminal.textInput('tty\n');
      expect(await says(terminal, '/dev/pts/'), isTrue,
          reason: 'tty did not name a pseudo terminal');

      terminal.textInput('ls / | head -5\n');
      expect(await says(terminal, 'bin'), isTrue, reason: 'ls did not list');

      // A long command, interrupted the way a person interrupts one.
      terminal.textInput('sleep 100\n');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      terminal.keyInput(TerminalKey.keyC, ctrl: true);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      terminal.textInput('echo after\n');
      expect(await says(terminal, 'after'), isTrue,
          reason: 'the shell did not survive Ctrl-C');
    });

    await tester.pump();
    // The picture is for a person to look at, and a golden is rendered by one
    // engine on one machine: it is written when it is asked for, not compared
    // on every run.
    if (Platform.environment['DARTA_TERMINAL_GOLDEN'] == '1') {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      await tester.pump();
      await expectLater(
        find.byType(TerminalBetaScreen),
        matchesGoldenFile('goldens/terminal_beta.png'),
      );
    }
  });

  testWidgets('a shell that cannot open shared storage starts in the app folder and says so',
      (tester) async {
    String? startedIn;
    final fallbackTerminal = Terminal(maxLines: 500);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: TerminalBetaScreen(
        probeWindow: Duration.zero,
        terminal: fallbackTerminal,
        resolveStart: () async => const TerminalStart(
          '/data/user/0/com.vecobytex.dartia/app_flutter',
          note: 'shared storage (/storage/emulated/0) is not open to this app yet',
          needsAllFilesAccess: true,
        ),
        startPty: (executable, arguments) {
          startedIn = executable;
          throw StateError('no shell in this test');
        },
      ),
    ));
    await tester.pumpAndSettle();

    // The folder note is the one line the screen adds, and the only thing said
    // about the shell is one message that lists what was tried.
    expect(startedIn, isNotNull);
    expect(fallbackTerminal.buffer.getText(), contains('shared storage'));
    expect(find.textContaining('No shell could be started'), findsOneWidget);
    expect(find.textContaining('Last result'), findsOneWidget);
    // The person is told where the shell is and offered the one tap that
    // changes it, and the screen still works when the shell cannot start.
    expect(find.textContaining('shared storage'), findsWidgets);
    expect(find.text('Allow access'), findsOneWidget);
    expect(find.textContaining('The shell did not start'), findsOneWidget);
  });
}
