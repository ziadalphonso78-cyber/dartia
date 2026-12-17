import 'package:dart_code_editor/screens/terminal_screen.dart';
import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DartRunner cannedRunner({
  required int statusCode,
  required String body,
  void Function(String code, String stdin)? onSend,
}) {
  return DartRunner(
    sender: (code, stdin) async {
      onSend?.call(code, stdin);
      return RunHttpResponse(statusCode: statusCode, body: body);
    },
  );
}

Future<void> pumpTerminal(WidgetTester tester, DartRunner runner) async {
  // A phone-sized surface: the panel splits the screen between the code and
  // the output, and the default 800x600 test window leaves the output too
  // small to lay out.
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: TerminalScreen(runner: runner)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('runs the code in the panel and shows what it printed', (
    tester,
  ) async {
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"hi\\n","error":"","status":"success","exit_code":0,'
          '"truncated":false,"time":"0.4","memory":"220000"}',
    );
    await pumpTerminal(tester, runner);

    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    expect(find.text('hi\n'), findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
    expect(find.textContaining('exit 0'), findsOneWidget);
  });

  testWidgets('says that nothing carries over between runs', (tester) async {
    await pumpTerminal(tester, cannedRunner(statusCode: 200, body: '{}'));

    expect(
      find.textContaining('كل تشغيل مستقل'),
      findsOneWidget,
      reason: 'the panel must not look like it remembers anything',
    );
    expect(find.textContaining('nothing carries over'), findsOneWidget);
  });

  testWidgets('sends stdin with the code', (tester) async {
    String? sentStdin;
    String? sentCode;
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"ziad\\n","error":"","status":"success",'
          '"exit_code":0,"truncated":false}',
      onSend: (code, stdin) {
        sentCode = code;
        sentStdin = stdin;
      },
    );
    await pumpTerminal(tester, runner);

    await tester.tap(find.text('stdin'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'stdin'), 'ziad');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    expect(sentStdin, 'ziad');
    expect(sentCode, contains('void main()'));
    expect(find.text('ziad\n'), findsOneWidget);
  });

  testWidgets('reports the hourly limit the same way the editor does', (
    tester,
  ) async {
    await pumpTerminal(tester, cannedRunner(statusCode: 429, body: ''));

    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    expect(find.textContaining('٢٠ تشغيل في الساعة'), findsOneWidget);
  });

  testWidgets('a compile error is shown with its message', (tester) async {
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"","error":"code.dart:1:5: Error: expected ;",'
          '"status":"error","exit_code":254,"truncated":false}',
    );
    await pumpTerminal(tester, runner);

    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    expect(find.text('code.dart:1:5: Error: expected ;'), findsOneWidget);
    expect(find.textContaining('exit 254'), findsOneWidget);
  });

  testWidgets('Clear empties the output without touching the code', (
    tester,
  ) async {
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"hi\\n","error":"","status":"success","exit_code":0,'
          '"truncated":false}',
    );
    await pumpTerminal(tester, runner);

    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(find.text('hi\n'), findsNothing);
    expect(find.textContaining('شغّل الكود'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, contains('void main()'));
  });

  testWidgets('the debugger opens on the tab it was asked for', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TerminalScreen(
          initialCode: 'void main() {\n  print(1);\n}\n',
          initialName: 'main.dart',
          runner: cannedRunner(statusCode: 200, body: '{"output":"1\\n","error":"","status":"success","exit_code":0}'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Debugger · main.dart'), findsOneWidget);
  });
}
