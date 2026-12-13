import 'package:dart_code_editor/services/dart_code_controller.dart';
import 'package:dart_code_editor/widgets/code_editor_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A long line that has to wrap several times at phone width.
const _code =
    'void main() {\n'
    '  final message = "a long line that does not fit the width of a phone '
    'screen at all, so it has to wrap somewhere";\n'
    '  print(message);\n'
    '}\n';

Future<void> pumpField(WidgetTester tester, {required bool wordWrap}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final controller = DartCodeController(text: _code);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CodeEditorField(controller: controller, wordWrap: wordWrap),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('with wrapping off, one number a line', (tester) async {
    await pumpField(tester, wordWrap: false);
    final first = tester.getTopLeft(find.text('1')).dy;
    final second = tester.getTopLeft(find.text('2')).dy;
    final third = tester.getTopLeft(find.text('3')).dy;
    expect(second - first, closeTo(20, 1));
    expect(third - second, closeTo(20, 1));
  });

  testWidgets(
    'a wrapped line pushes the next number down by the rows it took',
    (tester) async {
      await pumpField(tester, wordWrap: true);
      final second = tester.getTopLeft(find.text('2')).dy;
      final third = tester.getTopLeft(find.text('3')).dy;
      expect(
        third - second,
        greaterThan(21),
        reason: 'line 2 wraps, so its number must not sit on the next row down',
      );
      // Four logical lines, and the wrapped one is the tall one.
      expect(find.text('4'), findsOneWidget);
      expect(find.text('5'), findsOneWidget, reason: 'the trailing empty line');
    },
  );
}
