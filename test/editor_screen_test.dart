import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dart_code_editor/screens/editor_screen.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:dart_code_editor/widgets/file_tab_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for [FileService] so these tests exercise the screen without
/// touching the file system or the platform file picker.
class _FakeFileService extends FileService {
  _FakeFileService({this.openResult});

  OpenedFile? openResult;
  final List<({String path, String content})> saves = [];

  @override
  Future<OpenedFile?> pickAndOpen() async => openResult;

  @override
  Future<String> save({
    required String content,
    String? path,
    required String suggestedName,
  }) async {
    final target = path ?? '/app/documents/dartia/$suggestedName';
    saves.add((path: target, content: content));
    return target;
  }
}

Future<void> pumpEditor(WidgetTester tester, FileService service) async {
  await tester.pumpWidget(MaterialApp(
    home: EditorScreen(fileService: service),
  ));
  await tester.pumpAndSettle();
}

String activeName(WidgetTester tester) {
  final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
  return bar.files[bar.activeIndex].name;
}

/// Sends the Android back button, the same platform message the framework
/// handles for the system back gesture.
Future<void> pressSystemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
}

void main() {
  testWidgets('closing a tab before the active one keeps the same file active',
      (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.tap(find.byTooltip('New file'));
    await tester.pump();
    await tester.tap(find.byTooltip('New file'));
    await tester.pump();

    await tester.tap(find.text('untitled1.dart'));
    await tester.pump();
    expect(activeName(tester), 'untitled1.dart');

    // Close main.dart, the tab to the left of the one being edited.
    await tester.tap(find.byIcon(Icons.close).at(0));
    await tester.pumpAndSettle();

    expect(activeName(tester), 'untitled1.dart',
        reason: 'closing a tab to the left must not switch the editor');
  });

  testWidgets('closing the last tab leaves one empty file open', (tester) async {
    await pumpEditor(tester, _FakeFileService());

    await tester.tap(find.byIcon(Icons.close).at(0));
    await tester.pumpAndSettle();

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(bar.files, hasLength(1));
    expect(bar.activeIndex, 0);
    expect(bar.files.single.name, startsWith('untitled'));
  });

  testWidgets('double-tapping close shows one dialog and closes one file',
      (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'void main() {}\n// edited');
    await tester.pump();
    expect(find.text('main.dart •'), findsOneWidget);

    await tester.tap(find.byTooltip('New file'));
    await tester.pump();

    // Two taps on the same close button before a frame is pumped, which is
    // what a double tap delivers. Both callbacks run while the first
    // confirmation is still open.
    final tabBar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    tabBar.onClose(0);
    tabBar.onClose(0);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget,
        reason: 'the second tap must not stack another dialog');

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    final afterClose = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(afterClose.files, hasLength(1),
        reason: 'only the tab that was chosen may be closed');
    expect(afterClose.files.single.name, 'untitled1.dart');
  });

  testWidgets('the back button asks before discarding unsaved edits',
      (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'void main() {}\n// edited');
    await tester.pump();

    await pressSystemBack(tester);
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsNothing);
    expect(find.text('void main() {}\n// edited'), findsOneWidget,
        reason: 'cancelling must leave the edits in place');
  });

  testWidgets('the back button is not blocked when nothing is unsaved',
      (tester) async {
    await pumpEditor(tester, _FakeFileService());

    final popScope = tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).first as PopScope;
    expect(popScope.canPop, isTrue);
  });

  testWidgets('the back button is blocked while an edit is unsaved',
      (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'changed');
    await tester.pump();

    final popScope = tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).first as PopScope;
    expect(popScope.canPop, isFalse);
  });

  testWidgets('pausing the app writes dirty edits to the app-owned file',
      (tester) async {
    final service = _FakeFileService();
    await pumpEditor(tester, service);
    await tester.enterText(find.byType(TextField), 'void main() {}\n// edited');
    await tester.pump();
    expect(find.text('main.dart •'), findsOneWidget);

    // The framework validates transitions, so step through them in order.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(service.saves, hasLength(1));
    expect(service.saves.single.content, 'void main() {}\n// edited');
    expect(service.saves.single.path, endsWith('/dartia/main.dart'));
    expect(find.text('main.dart •'), findsNothing,
        reason: 'the tab is no longer dirty once the autosave landed');
  });

  testWidgets('Save writes to the path the app owns and clears the dot',
      (tester) async {
    final service = _FakeFileService(
      openResult: OpenedFile(
        name: 'notes.dart',
        path: '/app/documents/dartia/notes.dart',
        content: 'void main() {}\n',
      ),
    );
    await pumpEditor(tester, service);

    await tester.tap(find.byTooltip('Open file'));
    await tester.pumpAndSettle();
    expect(activeName(tester), 'notes.dart');

    await tester.enterText(find.byType(TextField), 'void main() { print(1); }');
    await tester.pump();
    expect(find.text('notes.dart •'), findsOneWidget);

    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();

    expect(service.saves, hasLength(1));
    expect(service.saves.single.path, '/app/documents/dartia/notes.dart');
    expect(service.saves.single.content, 'void main() { print(1); }');
    expect(find.text('notes.dart •'), findsNothing);
  });

  testWidgets('there is no Save As control', (tester) async {
    await pumpEditor(tester, _FakeFileService());

    expect(find.byTooltip('Save as'), findsNothing);
    expect(find.byIcon(Icons.save_as), findsNothing);
  });
}
