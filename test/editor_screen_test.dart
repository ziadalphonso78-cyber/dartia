import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dart_code_editor/screens/editor_screen.dart';
import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/editor_settings.dart';
import 'package:dart_code_editor/services/export_service.dart';
import 'package:dart_code_editor/services/relay_runner.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:dart_code_editor/services/saf_service.dart';
import 'package:dart_code_editor/services/session_store.dart';
import 'package:dart_code_editor/services/dart_code_controller.dart';
import 'package:dart_code_editor/services/dart_snippets.dart';
import 'package:dart_code_editor/widgets/code_editor_field.dart';
import 'package:dart_code_editor/widgets/editor_toolbar.dart';
import 'package:dart_code_editor/widgets/file_tab_bar.dart';
import 'package:dart_code_editor/widgets/symbol_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Stands in for [FileService] so these tests exercise the screen without
/// touching the file system or the platform file picker.
class _FakeFileService extends FileService {
  _FakeFileService({this.openResult, Map<String, String>? stored})
    : stored = stored ?? <String, String>{};

  OpenedFile? openResult;

  /// path -> content, standing in for the files the app owns.
  final Map<String, String> stored;
  final List<({String path, String content})> saves = [];

  /// Drafts of documents outside the app: uri -> text.
  final Map<String, String> drafts = {};

  @override
  Future<void> writeDraft(String uri, String content) async {
    drafts[uri] = content;
  }

  @override
  Future<String?> readDraft(String uri) async => drafts[uri];

  @override
  Future<void> deleteDraft(String uri) async {
    drafts.remove(uri);
  }

  @override
  Future<String> writeShareCopy({
    required String name,
    required String content,
  }) async {
    sharedCopies.add((name: name, content: content));
    return '/app/documents/dartia/.share/$name';
  }

  final List<({String name, String content})> sharedCopies = [];

  /// Names the app-owned folder already holds, for the "name is taken" path.
  final Set<String> takenNames = {};
  final List<({String path, String newName})> renames = [];

  @override
  Future<bool> nameTaken(String name) async => takenNames.contains(name);

  @override
  Future<String> rename({required String path, required String newName}) async {
    renames.add((path: path, newName: newName));
    final target = p.join(p.dirname(path), newName);
    final content = stored.remove(path);
    if (content != null) stored[target] = content;
    return target;
  }

  @override
  Future<String> readFile(String path) async {
    final content = stored[path];
    if (content == null) throw StateError('no such file: $path');
    return content;
  }

  @override
  Future<OpenedFile> openStored(String path) async {
    final content = stored[path];
    if (content == null) throw StateError('no such file: $path');
    return OpenedFile(
      name: p.basename(path),
      path: path,
      content: content,
      reused: true,
    );
  }

  @override
  Future<List<StoredFile>> listFiles() async => <StoredFile>[
    for (final entry in stored.entries)
      StoredFile(
        name: p.basename(entry.key),
        path: entry.key,
        modified: DateTime(2026, 12, 13, 12),
        size: entry.value.length,
      ),
  ];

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

/// Stands in for the Storage Access Framework: no picker, no content resolver.
class _FakeSafService extends SafService {
  _FakeSafService({Map<String, String>? documents, this.granted = true})
    : documents = documents ?? <String, String>{};

  /// uri -> text, standing in for the documents on the device.
  final Map<String, String> documents;

  /// False stands for a grant the user took away.
  bool granted;

  SafDocument? nextOpen;
  SafDocument? nextCreate;
  int openCount = 0;
  int createCount = 0;
  final List<({String uri, String content})> writes = [];
  final List<String> released = [];

  @override
  Future<SafDocument?> open() async {
    openCount++;
    return nextOpen;
  }

  @override
  Future<SafDocument?> create({required String suggestedName}) async {
    createCount++;
    return nextCreate;
  }

  @override
  Future<String> read(String uri) async {
    final content = documents[uri];
    if (content == null) {
      throw const SafUnavailable(SafReason.gone, 'the document is gone');
    }
    return content;
  }

  @override
  Future<void> write(String uri, String content) async {
    if (!granted) {
      throw const SafUnavailable(SafReason.denied, 'no permission');
    }
    documents[uri] = content;
    writes.add((uri: uri, content: content));
  }

  @override
  Future<bool> hasPermission(String uri) async => granted;

  @override
  Future<void> releasePermission(String uri) async {
    released.add(uri);
  }
}

/// Counts the undo and redo the toolbar asks for, without a real edit history.
class _RecordingUndoHistory extends UndoHistoryController {
  int undos = 0;
  int redos = 0;

  @override
  void undo() {
    undos++;
  }

  @override
  void redo() {
    redos++;
  }
}

/// Settings that stay in memory, so a test never writes to app storage.
class _FakeSettingsStore extends SettingsStore {
  EditorSettings settings = const EditorSettings();

  @override
  Future<EditorSettings> load() async => settings;

  @override
  Future<void> save(EditorSettings next) async {
    settings = next;
  }
}

class _FakeSessionStore extends SessionStore {
  _FakeSessionStore({this.session});

  Session? session;
  Session? saved;
  int saveCount = 0;

  @override
  Future<Session?> load() async => session;

  @override
  Future<void> save(Session session) async {
    saved = session;
    saveCount++;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

class _FakeExportService extends ExportService {
  final List<({String path, String? name})> shared = [];

  @override
  Future<void> shareFile({required String path, String? name}) async {
    shared.add((path: path, name: name));
  }
}

/// Hands back the settings the test is about, instead of reading the disk.
class _FixedSettings extends SettingsStore {
  _FixedSettings(this.settings);

  final EditorSettings settings;

  @override
  Future<EditorSettings> load() async => settings;

  @override
  Future<void> save(EditorSettings next) async {}
}

Future<void> pumpEditor(
  WidgetTester tester,
  FileService service, {
  SessionStore? sessionStore,
  ExportService? exportService,
  DartRunner? dartRunner,
  SettingsStore? settingsStore,
  SafService? safService,
  RelayRunner? relayRunner,
}) async {
  // A phone-sized window: the editor, the toolbar, the symbol row and a
  // fifteen-item menu do not fit in the default 800x600 test surface.
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: EditorScreen(
        fileService: service,
        sessionStore: sessionStore,
        exportService: exportService ?? const ExportService(),
        dartRunner: dartRunner,
        settingsStore: settingsStore ?? _FakeSettingsStore(),
        safService: safService,
        relayRunner: relayRunner,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A runner that answers with [body] and [statusCode] instead of a network
/// round trip.
DartRunner cannedRunner({required int statusCode, required String body}) {
  return DartRunner(
    sender: (code, stdin) async =>
        RunHttpResponse(statusCode: statusCode, body: body),
  );
}

String activeName(WidgetTester tester) {
  final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
  return bar.files[bar.activeIndex].name;
}

/// Sends the Android back button, the same platform message the framework
/// handles for the system back gesture.
/// Opens the file menu and taps one of its items, scrolling the menu when the
/// item is below the fold.
Future<void> tapMenu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('File'));
  await tester.pumpAndSettle();
  final target = find.text(item).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> pressSystemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
}

void main() {
  testWidgets(
    'closing a tab before the active one keeps the same file active',
    (tester) async {
      await pumpEditor(tester, _FakeFileService());
      await tester.tap(find.byTooltip('New file'));
      await tester.pump();
      await tester.tap(find.byTooltip('New file'));
      await tester.pump();

      // The tab strip scrolls sideways, so bring the tab into view before
      // tapping it, the way a user scrolls to it.
      final tabLabel = find.text('untitled1.dart');
      await tester.ensureVisible(tabLabel);
      await tester.pumpAndSettle();
      await tester.tap(tabLabel);
      await tester.pump();
      expect(activeName(tester), 'untitled1.dart');

      // Close main.dart, the tab to the left of the one being edited.
      await tester.tap(find.byIcon(Icons.close).at(0));
      await tester.pumpAndSettle();

      expect(
        activeName(tester),
        'untitled1.dart',
        reason: 'closing a tab to the left must not switch the editor',
      );
    },
  );

  testWidgets('closing the last tab leaves one empty file open', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());

    await tester.tap(find.byIcon(Icons.close).at(0));
    await tester.pumpAndSettle();

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(bar.files, hasLength(1));
    expect(bar.activeIndex, 0);
    expect(bar.files.single.name, startsWith('untitled'));
  });

  testWidgets('double-tapping close shows one dialog and closes one file', (
    tester,
  ) async {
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

    expect(
      find.byType(AlertDialog),
      findsOneWidget,
      reason: 'the second tap must not stack another dialog',
    );

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    final afterClose = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(
      afterClose.files,
      hasLength(1),
      reason: 'only the tab that was chosen may be closed',
    );
    expect(afterClose.files.single.name, 'untitled1.dart');
  });

  testWidgets('the back button asks before discarding unsaved edits', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'void main() {}\n// edited');
    await tester.pump();

    await pressSystemBack(tester);
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsNothing);
    expect(
      find.text('void main() {}\n// edited'),
      findsOneWidget,
      reason: 'cancelling must leave the edits in place',
    );
  });

  testWidgets('the back button is not blocked when nothing is unsaved', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());

    final popScope =
        tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).first
            as PopScope;
    expect(popScope.canPop, isTrue);
  });

  testWidgets('the back button is blocked while an edit is unsaved', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'changed');
    await tester.pump();

    final popScope =
        tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).first
            as PopScope;
    expect(popScope.canPop, isFalse);
  });

  testWidgets('pausing the app writes dirty edits to the app-owned file', (
    tester,
  ) async {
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
    expect(
      find.text('main.dart •'),
      findsNothing,
      reason: 'the tab is no longer dirty once the autosave landed',
    );
  });

  testWidgets('Save writes to the path the app owns and clears the dot', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/notes.dart': 'void main() {}\n'},
    );
    await pumpEditor(tester, service);

    await tapMenu(tester, 'Open');
    await tester.tap(find.text('notes.dart'));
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

  testWidgets('Save As writes a new file and moves the tab to it', (
    tester,
  ) async {
    final service = _FakeFileService();
    await pumpEditor(tester, service);

    await tester.enterText(find.byType(TextField), 'void main() { print(1); }');
    await tester.pump();
    await tapMenu(tester, 'Save As…');

    expect(find.text('Save as'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'copy.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(service.saves, hasLength(1));
    expect(service.saves.single.path, endsWith('/dartia/copy.dart'));
    expect(service.saves.single.content, 'void main() { print(1); }');
    expect(activeName(tester), 'copy.dart');
    expect(
      find.text('copy.dart •'),
      findsNothing,
      reason: 'the buffer was written, so the tab is clean',
    );
  });

  Finder dialogField() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextField),
  );

  /// The find box, told apart from the replace box and the code field by its
  /// hint text.
  Finder searchBox() => find.ancestor(
    of: find.text('Find in file'),
    matching: find.byType(TextField),
  );

  Finder replaceBox() => find.ancestor(
    of: find.text('Replace with'),
    matching: find.byType(TextField),
  );

  testWidgets('a new file takes the name the user types', (tester) async {
    final service = _FakeFileService();
    await pumpEditor(tester, service);
    final before = tester
        .widget<FileTabBar>(find.byType(FileTabBar))
        .files
        .length;

    await tapMenu(tester, 'New…');
    expect(find.text('New file'), findsOneWidget);
    await tester.enterText(dialogField(), 'hello.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(bar.files.length, before + 1);
    expect(activeName(tester), 'hello.dart');
  });

  testWidgets('a new file refuses a name that is already open', (tester) async {
    final service = _FakeFileService();
    await pumpEditor(tester, service);
    final before = tester
        .widget<FileTabBar>(find.byType(FileTabBar))
        .files
        .length;

    await tapMenu(tester, 'New…');
    await tester.enterText(dialogField(), 'main.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('"main.dart" is already open.'), findsOneWidget);
    expect(
      tester.widget<FileTabBar>(find.byType(FileTabBar)).files.length,
      before,
      reason: 'a duplicate name must not open a second tab',
    );
  });

  testWidgets('a new file refuses a name already on disk', (tester) async {
    final service = _FakeFileService();
    service.takenNames.add('notes.dart');
    await pumpEditor(tester, service);
    final before = tester
        .widget<FileTabBar>(find.byType(FileTabBar))
        .files
        .length;

    await tapMenu(tester, 'New…');
    await tester.enterText(dialogField(), 'notes.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(
      find.text('"notes.dart" already exists. Open it instead.'),
      findsOneWidget,
    );
    expect(
      tester.widget<FileTabBar>(find.byType(FileTabBar)).files.length,
      before,
    );
  });

  testWidgets('rename moves the file on disk and keeps the tab and its text', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/notes.dart': 'void main() {}\n'},
    );
    await pumpEditor(tester, service);
    await tapMenu(tester, 'Open');
    await tester.tap(find.text('notes.dart'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'void main() { print(2); }');
    await tester.pump();

    await tapMenu(tester, 'Rename…');
    await tester.enterText(dialogField(), 'ideas.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();

    expect(service.renames.single.newName, 'ideas.dart');
    expect(service.renames.single.path, '/app/documents/dartia/notes.dart');
    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.name, 'ideas.dart');
    expect(file.path, '/app/documents/dartia/ideas.dart');
    expect(
      file.controller.text,
      'void main() { print(2); }',
      reason: 'renaming must not touch what the user typed',
    );
    expect(
      file.isDirty.value,
      isTrue,
      reason: 'the unsaved edit is still unsaved after a rename',
    );
  });

  testWidgets('rename refuses a name another tab already has', (tester) async {
    final service = _FakeFileService(
      stored: {
        '/app/documents/dartia/notes.dart': 'void main() {}\n',
        '/app/documents/dartia/ideas.dart': 'void main() { print(1); }\n',
      },
    );
    // Seeded through the session rather than the files screen: that screen
    // shows a snackbar per open, and a queued snackbar would hide the one this
    // test is about.
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(path: '/app/documents/dartia/ideas.dart', cursor: 0),
          SessionTab(path: '/app/documents/dartia/notes.dart', cursor: 0),
        ],
        activeIndex: 1,
      ),
    );
    await pumpEditor(tester, service, sessionStore: store);
    expect(activeName(tester), 'notes.dart');

    await tapMenu(tester, 'Rename…');
    await tester.enterText(dialogField(), 'ideas.dart');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();

    expect(find.text('"ideas.dart" is already open.'), findsOneWidget);
    expect(activeName(tester), 'notes.dart');
    expect(service.renames, isEmpty);
  });

  // ---- 0.4.0: files where the user keeps them ----

  testWidgets('a document opened anywhere is edited in place, not copied', (
    tester,
  ) async {
    final service = _FakeFileService();
    final saf =
        _FakeSafService(documents: {'content://docs/notes': 'void main() {}\n'})
          ..nextOpen = const SafDocument(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            content: 'void main() {}\n',
          );
    await pumpEditor(tester, service, safService: saf);

    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.name, 'notes.dart');
    expect(file.uri, 'content://docs/notes');
    expect(file.path, isNull, reason: 'no copy inside the app');
    expect(service.saves, isEmpty, reason: 'opening must not write a copy');
    expect(file.isDirty.value, isFalse);
  });

  testWidgets('saving a document asks first, then writes over it', (
    tester,
  ) async {
    final service = _FakeFileService();
    final saf =
        _FakeSafService(documents: {'content://docs/notes': 'void main() {}\n'})
          ..nextOpen = const SafDocument(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            content: 'void main() {}\n',
          );
    await pumpEditor(tester, service, safService: saf);
    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'void main() { print(7); }');
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Write over the original?'), findsOneWidget);
    expect(
      saf.writes,
      isEmpty,
      reason: 'nothing is written before the question is answered',
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(saf.writes, hasLength(1));
    expect(saf.writes.single.uri, 'content://docs/notes');
    expect(saf.writes.single.content, 'void main() { print(7); }');
    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(bar.files[bar.activeIndex].isDirty.value, isFalse);
    expect(service.drafts, isEmpty, reason: 'the draft is dropped once saved');
  });

  testWidgets('cancelling that question writes nothing', (tester) async {
    final service = _FakeFileService();
    final saf =
        _FakeSafService(documents: {'content://docs/notes': 'void main() {}\n'})
          ..nextOpen = const SafDocument(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            content: 'void main() {}\n',
          );
    await pumpEditor(tester, service, safService: saf);
    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'void main() { print(8); }');
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(saf.writes, isEmpty);
    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(
      bar.files[bar.activeIndex].isDirty.value,
      isTrue,
      reason: 'the edit is still unsaved, so the tab still says so',
    );
  });

  testWidgets('the session remembers the document, not a copy', (tester) async {
    final service = _FakeFileService();
    final store = _FakeSessionStore();
    final saf =
        _FakeSafService(documents: {'content://docs/notes': 'void main() {}\n'})
          ..nextOpen = const SafDocument(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            content: 'void main() {}\n',
          );
    await pumpEditor(tester, service, sessionStore: store, safService: saf);
    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();

    final saved = store.saved;
    expect(saved, isNotNull);
    final tab = saved!.tabs.firstWhere((t) => t.uri != null);
    expect(tab.uri, 'content://docs/notes');
    expect(tab.name, 'notes.dart');
    expect(tab.path, isNull);
  });

  testWidgets('a document comes back from its URI after a restart', (
    tester,
  ) async {
    final service = _FakeFileService();
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            cursor: 4,
          ),
        ],
        activeIndex: 0,
      ),
    );
    final saf = _FakeSafService(
      documents: {'content://docs/notes': 'void main() { print(1); }\n'},
    );
    await pumpEditor(tester, service, sessionStore: store, safService: saf);

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.name, 'notes.dart');
    expect(file.uri, 'content://docs/notes');
    expect(file.content, 'void main() { print(1); }\n');
    expect(file.isDirty.value, isFalse);
  });

  testWidgets('unsaved text comes back with the document after a restart', (
    tester,
  ) async {
    final service = _FakeFileService()
      ..drafts['content://docs/notes'] = 'void main() { print(9); }';
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            cursor: 0,
          ),
        ],
        activeIndex: 0,
      ),
    );
    final saf = _FakeSafService(
      documents: {'content://docs/notes': 'void main() {}\n'},
    );
    await pumpEditor(tester, service, sessionStore: store, safService: saf);

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.content, 'void main() { print(9); }');
    expect(
      file.isDirty.value,
      isTrue,
      reason: 'the text on screen is not what the document holds',
    );
    expect(file.uri, 'content://docs/notes');
  });

  testWidgets('a document whose permission was revoked keeps its text', (
    tester,
  ) async {
    final service = _FakeFileService()
      ..drafts['content://docs/notes'] = 'void main() { print(5); }';
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            cursor: 0,
          ),
        ],
        activeIndex: 0,
      ),
    );
    final saf = _FakeSafService(granted: false);
    await pumpEditor(tester, service, sessionStore: store, safService: saf);

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.content, 'void main() { print(5); }');
    expect(
      file.uri,
      isNull,
      reason:
          'the text becomes an app-owned file when the document is out of '
          'reach',
    );
    expect(file.isDirty.value, isTrue);
  });

  testWidgets('the same document does not open twice', (tester) async {
    final service = _FakeFileService();
    final saf =
        _FakeSafService(documents: {'content://docs/notes': 'void main() {}\n'})
          ..nextOpen = const SafDocument(
            uri: 'content://docs/notes',
            name: 'notes.dart',
            content: 'void main() {}\n',
          );
    await pumpEditor(tester, service, safService: saf);
    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();
    final before = tester
        .widget<FileTabBar>(find.byType(FileTabBar))
        .files
        .length;

    await tapMenu(tester, 'Open a file anywhere…');
    await tester.pumpAndSettle();

    expect(
      tester.widget<FileTabBar>(find.byType(FileTabBar)).files.length,
      before,
    );
    expect(saf.openCount, 2);
  });

  testWidgets('Import a copy still brings a file into the app', (tester) async {
    final service = _FakeFileService(
      openResult: OpenedFile(
        name: 'picked.dart',
        path: '/app/documents/dartia/picked.dart',
        content: 'void main() {}\n',
      ),
    );
    await pumpEditor(tester, service);

    await tapMenu(tester, 'Import a copy…');
    await tester.pumpAndSettle();

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    final file = bar.files[bar.activeIndex];
    expect(file.name, 'picked.dart');
    expect(file.path, '/app/documents/dartia/picked.dart');
    expect(file.uri, isNull);
  });

  testWidgets('Reload reads the file back from disk', (tester) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/main.dart': 'void main() { print(2); }'},
    );
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [SessionTab(path: '/app/documents/dartia/main.dart', cursor: 0)],
        activeIndex: 0,
      ),
    );
    await pumpEditor(tester, service, sessionStore: store);
    expect(find.text('void main() { print(2); }'), findsOneWidget);

    service.stored['/app/documents/dartia/main.dart'] =
        'void main() { print(3); }';
    await tapMenu(tester, 'Reload');

    expect(find.text('void main() { print(3); }'), findsOneWidget);
  });

  testWidgets('the toolbar undo and redo reach the tab history', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'x');
    final history = _RecordingUndoHistory()
      ..value = const UndoHistoryValue(canUndo: true, canRedo: true);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorToolbar(
            controller: controller,
            undoHistory: history,
            onUndo: history.undo,
            onRedo: history.redo,
            onFind: () {},
            onCaretLeft: () {},
            onCaretRight: () {},
            onSave: () {},
            onRun: () {},
            onCloseTab: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Undo'));
    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();

    expect(history.undos, 1);
    expect(history.redos, 1);
  });

  testWidgets('the toolbar disables undo and redo with no history', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'x');
    final history = _RecordingUndoHistory();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorToolbar(
            controller: controller,
            undoHistory: history,
            onUndo: history.undo,
            onRedo: history.redo,
            onFind: () {},
            onCaretLeft: () {},
            onCaretRight: () {},
            onSave: () {},
            onRun: () {},
            onCloseTab: () {},
          ),
        ),
      ),
    );

    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('Undo').onPressed, isNull);
    expect(button('Redo').onPressed, isNull);
  });

  testWidgets('the caret buttons move one character at a time', (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'void main() {}');
    await tester.pump();

    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    final before = controller.selection.baseOffset;

    await tester.tap(find.byTooltip('Caret left'));
    await tester.pumpAndSettle();
    expect(controller.selection.baseOffset, before - 1);

    await tester.tap(find.byTooltip('Caret right'));
    await tester.pumpAndSettle();
    expect(controller.selection.baseOffset, before);
  });

  testWidgets('the symbol keys put their character at the caret', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'void main() ');
    await tester.pump();

    await tester.tap(find.text('{'));
    await tester.pumpAndSettle();

    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(controller.text, 'void main() {');
    expect(controller.selection.baseOffset, controller.text.length);
  });

  testWidgets('the line and column follow the caret', (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'a\nbb\nccc');
    await tester.pumpAndSettle();

    expect(find.text('Ln 3:4'), findsOneWidget);
  });

  testWidgets('find in file counts the matches and selects the next one', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), 'print(1);\nprint(2);\n');
    await tester.pump();

    await tester.tap(find.byTooltip('Find in file'));
    await tester.pumpAndSettle();

    await tester.enterText(searchBox(), 'print');
    await tester.pumpAndSettle();

    expect(find.text('1/2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next match'));
    await tester.pumpAndSettle();

    expect(find.text('2/2'), findsOneWidget);
    final controller = tester
        .widget<TextField>(find.byType(TextField).first)
        .controller!;
    expect(
      controller.selection.baseOffset,
      10,
      reason: 'the second print starts on the second line',
    );
  });

  testWidgets('folding hides a block, and unfolding brings it back', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    const code = 'void main() {\n  print(1);\n  print(2);\n}\n';
    await tester.enterText(find.byType(TextField), code);
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField).first);
    field.controller!.selection = const TextSelection.collapsed(offset: 20);
    await tester.pump();

    await tapMenu(tester, 'Fold block');
    await tester.pumpAndSettle();

    expect(field.controller!.text, contains('⋯ 2 lines ⋯'));
    expect(field.controller!.text, isNot(contains('print(1)')));
    expect(find.text('Folded · tap to unfold'), findsOneWidget);

    await tester.tap(find.text('Folded · tap to unfold'));
    await tester.pumpAndSettle();

    expect(field.controller!.text, code);
    expect(find.text('Folded · tap to unfold'), findsNothing);
  });

  testWidgets('folding is not an edit, and saving writes the whole file', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/main.dart': 'void main() {}\n'},
    );
    await pumpEditor(tester, service);
    await tapMenu(tester, 'Open');
    await tester.tap(find.text('main.dart'));
    await tester.pumpAndSettle();

    const code = 'void main() {\n  print(1);\n  print(2);\n}\n';
    await tester.enterText(find.byType(TextField), code);
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField).first);
    field.controller!.selection = const TextSelection.collapsed(offset: 20);
    await tester.pump();
    await tapMenu(tester, 'Fold block');
    await tester.pumpAndSettle();

    expect(
      find.text('main.dart •'),
      findsOneWidget,
      reason: 'the edit is still unsaved',
    );

    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();

    expect(service.saves, hasLength(1));
    expect(
      service.saves.single.content,
      code,
      reason: 'the folded marker must never reach the file',
    );
  });

  testWidgets('a snippet from the symbol bar lands at the caret', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    await tapMenu(tester, 'Snippets…');
    await tester.pumpAndSettle();
    final snippet = dartSnippets.first;
    await tester.tap(find.text(snippet.label).last);
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(
      field.controller!.text,
      contains(expandSnippet(snippet.body).text.split('\n').first),
    );
    expect(
      field.controller!.selection.isCollapsed,
      isFalse,
      reason: 'the first placeholder is selected so it can be typed over',
    );
  });

  testWidgets('replace swaps the match the editor is on', (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(
      find.byType(TextField),
      'print(1);\nprint(2);\nprint(3);\n',
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Find in file'));
    await tester.pumpAndSettle();
    await tester.enterText(searchBox(), 'print');
    await tester.pumpAndSettle();
    await tester.enterText(replaceBox(), 'write');
    await tester.pump();

    await tester.tap(find.byTooltip('Replace'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(
      field.controller!.text,
      'write(1);\nprint(2);\nprint(3);\n',
      reason: 'only the match the editor was on changes',
    );
  });

  testWidgets('replace all swaps every match and says how many', (
    tester,
  ) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(
      find.byType(TextField),
      'print(1);\nprint(2);\nprint(3);\n',
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Find in file'));
    await tester.pumpAndSettle();
    await tester.enterText(searchBox(), 'print');
    await tester.pumpAndSettle();
    await tester.enterText(replaceBox(), 'write');
    await tester.pump();

    await tester.tap(find.byTooltip('Replace all'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, 'write(1);\nwrite(2);\nwrite(3);\n');
    expect(find.text('Replaced 3 matches'), findsOneWidget);
  });

  testWidgets('restores the open tabs and the caret from the last session', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/notes.dart': 'void main() {}\n// kept'},
    );
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(path: '/app/documents/dartia/notes.dart', cursor: 14),
        ],
        activeIndex: 0,
      ),
    );

    await pumpEditor(tester, service, sessionStore: store);

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(
      bar.files,
      hasLength(1),
      reason: 'the welcome tab is replaced by the restored session',
    );
    expect(bar.files.single.name, 'notes.dart');
    expect(bar.files.single.path, '/app/documents/dartia/notes.dart');
    expect(bar.files.single.controller.text, 'void main() {}\n// kept');
    expect(
      bar.files.single.controller.selection.baseOffset,
      14,
      reason: 'the caret goes back where it was left',
    );
  });

  testWidgets('a session whose file is gone falls back to the welcome tab', (
    tester,
  ) async {
    final service = _FakeFileService();
    final store = _FakeSessionStore(
      session: const Session(
        tabs: [
          SessionTab(path: '/app/documents/dartia/deleted.dart', cursor: 3),
        ],
        activeIndex: 0,
      ),
    );

    await pumpEditor(tester, service, sessionStore: store);

    final bar = tester.widget<FileTabBar>(find.byType(FileTabBar));
    expect(bar.files.single.name, 'main.dart');
  });

  testWidgets('the session is written after an edit settles', (tester) async {
    final service = _FakeFileService();
    final store = _FakeSessionStore();
    await pumpEditor(tester, service, sessionStore: store);

    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();

    expect(store.saved, isNotNull);
    expect(store.saved!.tabs.single.path, endsWith('/dartia/main.dart'));
  });

  testWidgets('the keyboard is set up for code, not for prose', (tester) async {
    await pumpEditor(tester, _FakeFileService());

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(
      field.smartQuotesType,
      SmartQuotesType.disabled,
      reason: 'a smart quote breaks every Dart string it lands in',
    );
    expect(field.smartDashesType, SmartDashesType.disabled);
    expect(field.textCapitalization, TextCapitalization.none);
  });

  testWidgets('Share writes the edit first and hands the file on', (
    tester,
  ) async {
    final service = _FakeFileService();
    final exporter = _FakeExportService();
    await pumpEditor(tester, service, exportService: exporter);

    await tester.enterText(find.byType(TextField), 'void main() { print(2); }');
    await tester.pump();
    await tapMenu(tester, 'Share');

    expect(
      service.saves,
      hasLength(1),
      reason: 'what is shared is what is on screen, not the last saved text',
    );
    expect(service.saves.single.content, 'void main() { print(2); }');
    expect(exporter.shared, hasLength(1));
    expect(exporter.shared.single.path, endsWith('/dartia/main.dart'));
    expect(exporter.shared.single.name, 'main.dart');
  });

  testWidgets('the files screen opens a stored file as a tab', (tester) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/old_work.dart': 'void main() {}\n'},
    );
    await pumpEditor(tester, service);

    await tapMenu(tester, 'Open');
    expect(find.text('old_work.dart'), findsOneWidget);

    await tester.tap(find.text('old_work.dart'));
    await tester.pumpAndSettle();

    expect(activeName(tester), 'old_work.dart');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('Run shows what the program printed', (tester) async {
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"hello from dartia\\n","error":"","status":"success",'
          '"exit_code":0,"truncated":false,"time":"0.35","memory":"220000"}',
    );
    await pumpEditor(tester, _FakeFileService(), dartRunner: runner);

    await tester.tap(find.byTooltip('Run'));
    await tester.pumpAndSettle();

    expect(find.text('hello from dartia\n'), findsOneWidget);
    expect(find.textContaining('exit 0'), findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
  });

  testWidgets('Run shows a compile error and its exit code', (tester) async {
    final runner = cannedRunner(
      statusCode: 200,
      body:
          '{"output":"","error":"code.dart:1:5: Error: expected ;",'
          '"status":"error","exit_code":254,"truncated":false,'
          '"time":"0.4","memory":"220000"}',
    );
    await pumpEditor(tester, _FakeFileService(), dartRunner: runner);

    await tester.tap(find.byTooltip('Run'));
    await tester.pumpAndSettle();

    expect(
      find.text('Compile error'),
      findsNWidgets(2),
      reason: 'the status chip and the section heading both say it',
    );
    expect(find.text('main.dart:1:5: Error: expected ;'), findsOneWidget);
    expect(find.textContaining('exit 254'), findsOneWidget);
  });

  testWidgets('Run says the hourly limit is used up instead of hanging', (
    tester,
  ) async {
    final runner = cannedRunner(statusCode: 429, body: '');
    await pumpEditor(tester, _FakeFileService(), dartRunner: runner);

    await tester.tap(find.byTooltip('Run'));
    await tester.pumpAndSettle();

    expect(find.textContaining('٢٠ تشغيل في الساعة'), findsOneWidget);
    expect(find.textContaining('20 per hour'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Run sends the buffer, not the last saved text', (tester) async {
    String? sent;
    final runner = DartRunner(
      sender: (code, stdin) async {
        sent = code;
        return const RunHttpResponse(
          statusCode: 200,
          body: '{"status":"success","exit_code":0}',
        );
      },
    );
    await pumpEditor(tester, _FakeFileService(), dartRunner: runner);

    await tester.enterText(find.byType(TextField), 'void main() { print(7); }');
    await tester.pump();
    await tester.tap(find.byTooltip('Run'));
    await tester.pumpAndSettle();

    expect(sent, 'void main() { print(7); }');
  });

  testWidgets('word wrap can be turned on and stays off by default', (
    tester,
  ) async {
    final settings = _FakeSettingsStore();
    await pumpEditor(tester, _FakeFileService(), settingsStore: settings);

    expect(
      tester.widget<CodeEditorField>(find.byType(CodeEditorField)).wordWrap,
      isFalse,
    );

    await tapMenu(tester, 'Word wrap: off');

    expect(
      tester.widget<CodeEditorField>(find.byType(CodeEditorField)).wordWrap,
      isTrue,
    );
    expect(
      settings.settings.wordWrap,
      isTrue,
      reason: 'the choice is remembered for next time',
    );
  });

  testWidgets('the mini toolbar hides the bottom bars', (tester) async {
    final settings = _FakeSettingsStore();
    await pumpEditor(tester, _FakeFileService(), settingsStore: settings);

    expect(find.byType(EditorToolbar), findsOneWidget);
    expect(find.byType(SymbolBar), findsOneWidget);

    await tapMenu(tester, 'Mini toolbar: off');

    expect(find.byType(EditorToolbar), findsNothing);
    expect(find.byType(SymbolBar), findsNothing);
    expect(settings.settings.miniToolbar, isTrue);
  });

  testWidgets('read only stops the buffer from being edited', (tester) async {
    await pumpEditor(tester, _FakeFileService());

    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);

    await tapMenu(tester, 'Read only: off');

    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
  });

  testWidgets('format reindents the buffer', (tester) async {
    await pumpEditor(tester, _FakeFileService());
    await tester.enterText(
      find.byType(TextField),
      'void main() {\nprint(1);\n}\n',
    );
    await tester.pump();

    await tapMenu(tester, 'Format');

    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(controller.text, 'void main() {\n  print(1);\n}\n');
  });

  testWidgets('the code style can be switched and is remembered', (
    tester,
  ) async {
    final settings = _FakeSettingsStore();
    await pumpEditor(tester, _FakeFileService(), settingsStore: settings);

    await tapMenu(tester, 'Code style');
    expect(find.text('Light'), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    final controller = field.controller! as DartCodeController;
    expect(controller.theme.name, 'Light');
    expect(settings.settings.styleName, 'Light');
  });

  testWidgets(
    'a run with a relay address sends the whole project and says it is starting',
    (tester) async {
      final sent = <String>[];
      final runner = RelayRunner(
        baseUrl: 'https://relay.test',
        pollInterval: const Duration(milliseconds: 1),
        sender: (method, url, body) async {
          sent.add('$method ${url.path}');
          if (url.path == '/run') {
            return const RelayHttpResponse(
              statusCode: 202,
              body: '{"status":"running","jobId":"job-1"}',
            );
          }
          return const RelayHttpResponse(
            statusCode: 200,
            body:
                '{"status":"done","result":{"output":"joined: a/b\\n",'
                '"error":"","exitCode":0,"runner":"github-actions"}}',
          );
        },
      );

      await pumpEditor(
        tester,
        _FakeFileService(),
        settingsStore: _FixedSettings(
          const EditorSettings(relayUrl: 'https://relay.test'),
        ),
        relayRunner: runner,
      );

      await tester.tap(find.byTooltip('Run'));
      await tester.pump();
      expect(
        find.textContaining('Starting a runner for the whole project'),
        findsOneWidget,
        reason: 'the sheet says a machine is being started, not that a file is '
            'being sent',
      );

      await tester.pumpAndSettle();
      expect(sent.first, 'POST /run');
      expect(sent.last, startsWith('GET /result/'));
      expect(find.textContaining('joined: a/b'), findsOneWidget);
    },
  );
}
