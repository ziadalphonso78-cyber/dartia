// Renders the real screens at phone size and writes PNGs, so a change can be
// looked at instead of imagined.
//
// It is not part of `flutter test`: it lives outside test/ on purpose, because
// it writes files and the fonts it loads are the ones on this machine. Run it
// with
//
//     flutter test tool/screenshots/screenshot_test.dart
//
// and look in build/screenshots/.
//
// Real disk IO and rendering to an image both need tester.runAsync: the test
// zone fakes time, so a real file read or a real raster would never finish.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_code_editor/screens/editor_screen.dart';
import 'package:dart_code_editor/screens/files_screen.dart';
import 'package:dart_code_editor/screens/terminal_screen.dart';
import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/editor_settings.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:dart_code_editor/services/saf_service.dart';
import 'package:dart_code_editor/services/session_store.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// The test zone fakes time, so a file read started by a widget's initState
/// never completes. These read the same real files synchronously instead, so
/// the screens render the real contents on the real widgets.
class SyncFileService extends FileService {
  SyncFileService(this.documents)
    : super(documentsDirectory: () async => documents);

  final Directory documents;

  Directory get _dir =>
      Directory(p.join(documents.path, FileService.editorDirectoryName));

  @override
  Future<List<StoredFile>> listFiles() async {
    final files = <StoredFile>[];
    if (_dir.existsSync()) {
      for (final entity in _dir.listSync()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        final stat = entity.statSync();
        files.add(
          StoredFile(
            name: name,
            path: entity.path,
            modified: stat.modified,
            size: stat.size,
          ),
        );
      }
    }
    files.sort((a, b) => b.modified.compareTo(a.modified));
    return files;
  }

  @override
  Future<OpenedFile> openStored(String path) async => OpenedFile(
    name: p.basename(path),
    path: path,
    content: File(path).readAsStringSync(),
    reused: true,
  );

  // Drafts are for unsaved edits to documents outside the app; the shots have
  // none, and the real read would wait on the faked clock.
  @override
  Future<String?> readDraft(String uri) async => null;

  @override
  Future<void> writeDraft(String uri, String content) async {}

  @override
  Future<void> deleteDraft(String uri) async {}
}

/// Reads the session file the real [SessionStore] wrote, synchronously.
class SyncSessionStore extends SessionStore {
  SyncSessionStore(this.documents)
    : super(documentsDirectory: () async => documents);

  final Directory documents;

  @override
  Future<Session?> load() async {
    final file = File(p.join(documents.path, editorDirectoryName, fileName));
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map) return null;
    final tabs = <SessionTab>[
      for (final tab in (raw['tabs'] as List))
        if (SessionTab.fromJson(tab) case final SessionTab parsed) parsed,
    ];
    if (tabs.isEmpty) return null;
    final index = raw['activeIndex'];
    return Session(
      tabs: tabs,
      activeIndex: index is int && index < tabs.length ? index : 0,
    );
  }
}

/// Stands in for the system document picker: the shots are about what the app
/// shows around a document it does not own, not about Android's own picker.
class FixedSafService extends SafService {
  FixedSafService(this.documents);

  final Map<String, String> documents;

  @override
  Future<String> read(String uri) async => documents[uri] ?? '';

  @override
  Future<bool> hasPermission(String uri) async => documents.containsKey(uri);

  @override
  Future<void> write(String uri, String content) async {
    documents[uri] = content;
  }

  @override
  Future<void> releasePermission(String uri) async {}
}

/// Hands back a settings state the shot is about, instead of reading the disk.
class FixedSettingsStore extends SettingsStore {
  FixedSettingsStore(this.settings);

  final EditorSettings settings;

  @override
  Future<EditorSettings> load() async => settings;

  @override
  Future<void> save(EditorSettings next) async {}
}

const _outputDirectory = 'build/screenshots';
final GlobalKey _shotKey = GlobalKey();

/// The test harness has no fonts of its own: without these, every glyph is a
/// box. Roboto comes with the SDK, the monospace face with the machine.
Future<void> loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final icons = File(
      p.join(
        flutterRoot,
        'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    );
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(icons.readAsBytesSync().buffer.asByteData()));
      await loader.load();
    }
    final roboto = File(
      p.join(
        flutterRoot,
        'bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      ),
    );
    if (roboto.existsSync()) {
      final loader = FontLoader('Roboto')
        ..addFont(Future.value(roboto.readAsBytesSync().buffer.asByteData()));
      await loader.load();
    }
  }
  for (final path in [
    '/usr/share/fonts/truetype/noto/NotoNaskhArabic-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
  ]) {
    final arabic = File(path);
    if (arabic.existsSync()) {
      final loader = FontLoader('Arabic')
        ..addFont(Future.value(arabic.readAsBytesSync().buffer.asByteData()));
      await loader.load();
      break;
    }
  }
  for (final path in [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/dejavu/DejaVuSansMono.ttf',
  ]) {
    final mono = File(path);
    if (mono.existsSync()) {
      final loader = FontLoader('monospace')
        ..addFont(Future.value(mono.readAsBytesSync().buffer.asByteData()));
      await loader.load();
      break;
    }
  }
}

Future<void> capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(p.join(_outputDirectory, name));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${file.path} (${bytes.lengthInBytes} bytes)');
  });
}

/// Lets real disk IO (the session load, the file listing) actually finish,
/// then pumps the frame that shows its result.
Future<void> settleRealWork(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 250)),
  );
  await tester.pumpAndSettle();
}

Widget phoneFrame(Widget child) {
  return RepaintBoundary(
    key: _shotKey,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0175C2),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        // The machine's Arabic face, so the terminal's notice is readable in
        // the screenshot instead of showing empty boxes.
        fontFamilyFallback: const ['Arabic'],
      ),
      home: child,
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  late Directory documents;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('dartia_shots');
  });

  tearDown(() async {
    if (documents.existsSync()) await documents.delete(recursive: true);
  });

  testWidgets('files screen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = SyncFileService(documents);
    await tester.runAsync(() async {
      await FileService(documentsDirectory: () async => documents).save(
        content: 'void main() {\n  print("Hello, Dart!");\n}\n',
        suggestedName: 'main.dart',
      );
      await FileService(documentsDirectory: () async => documents).save(
        content:
            'class Counter {\n  int value = 0;\n  void bump() => value++;\n}\n',
        suggestedName: 'counter.dart',
      );
      await FileService(documentsDirectory: () async => documents).save(
        content: '// scores\nfinal scores = [98, 72, 65];\n',
        suggestedName: 'notes.dart',
      );
    });

    await tester.pumpWidget(phoneFrame(FilesScreen(fileService: service)));
    await settleRealWork(tester);

    expect(find.text('main.dart'), findsOneWidget);
    await capture(tester, '01-files-screen.png');
  });

  testWidgets('a tab comes back after a restart', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final realService = FileService(documentsDirectory: () async => documents);
    final service = SyncFileService(documents);
    final store = SyncSessionStore(documents);

    const edited =
        'void main() {\n'
        '  final names = ["Ziad", "Dartia"];\n'
        '  for (final name in names) {\n'
        '    print("hello \$name");\n'
        '  }\n'
        '}\n';
    final cursor = edited.indexOf('print') + 5;

    // First launch: the file is opened, edited and saved, then the app is
    // backgrounded the way the system does when the user leaves it.
    await tester.runAsync(() async {
      final path = await realService.save(
        content: 'void main() {\n  final names = ["Ziad", "Dartia"];\n}\n',
        suggestedName: 'main.dart',
      );
      await realService.save(
        content: edited,
        path: path,
        suggestedName: 'main.dart',
      );
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(
          tabs: [SessionTab(path: path, cursor: cursor)],
          activeIndex: 0,
        ),
      );
    });

    // Second launch: a brand new widget tree over the same storage.
    await tester.pumpWidget(
      phoneFrame(EditorScreen(fileService: service, sessionStore: store)),
    );
    await settleRealWork(tester);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(
      field.controller!.text,
      edited,
      reason: 'the restored tab shows the saved file',
    );
    expect(
      field.controller!.selection.baseOffset,
      cursor,
      reason: 'the caret is back where it was left',
    );

    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    await capture(tester, '02-restored-tab.png');
  });

  testWidgets('run output', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = SyncFileService(documents);
    final store = SyncSessionStore(documents);

    // The response below is a real one, recorded from the service on
    // 13 Dec 2026 for exactly this program.
    final runner = DartRunner(
      sender: (code, stdin) async => const RunHttpResponse(
        statusCode: 200,
        body:
            '{"output":"hello from dartia\\n[1, 4, 9]\\n(1, record)\\n",'
            '"error":"","status":"success","exit_code":0,"signal":null,'
            '"truncated":false,"time":"0.3721","memory":"228672",'
            '"total":"0.3902","time_limit":5,"memory_limit":512}',
      ),
    );

    await tester.runAsync(() async {
      final path = await FileService(documentsDirectory: () async => documents)
          .save(
            content:
                'void main() {\n'
                "  print('hello from dartia');\n"
                '  final squares = [1, 2, 3].map((n) => n * n).toList();\n'
                '  print(squares);\n'
                "  print((1, 'record'));\n"
                '}\n',
            suggestedName: 'main.dart',
          );
      // Open it, so the code on screen is the code that was sent.
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(tabs: [SessionTab(path: path, cursor: 0)], activeIndex: 0),
      );
    });

    await tester.pumpWidget(
      phoneFrame(
        EditorScreen(
          fileService: service,
          sessionStore: store,
          dartRunner: runner,
        ),
      ),
    );
    await settleRealWork(tester);

    await tester.tap(find.byTooltip('Run'));
    await settleRealWork(tester);

    expect(
      find.textContaining('hello from dartia'),
      findsWidgets,
      reason: 'once in the code on screen, once in the output',
    );
    await capture(tester, '03-run-output.png');
  });

  testWidgets('file menu', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = SyncFileService(documents);
    final store = SyncSessionStore(documents);
    await tester.runAsync(() async {
      final path = await FileService(documentsDirectory: () async => documents)
          .save(
            content: 'void main() {\n  print("hi");\n}\n',
            suggestedName: 'main.dart',
          );
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(tabs: [SessionTab(path: path, cursor: 0)], activeIndex: 0),
      );
    });

    await tester.pumpWidget(
      phoneFrame(EditorScreen(fileService: service, sessionStore: store)),
    );
    await settleRealWork(tester);

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);

    expect(find.text('Save As…'), findsOneWidget);
    await capture(tester, '04-file-menu.png');
  });

  testWidgets('find in file', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = SyncFileService(documents);
    final store = SyncSessionStore(documents);
    await tester.runAsync(() async {
      final path = await FileService(documentsDirectory: () async => documents)
          .save(
            content:
                'void main() {\n'
                '  final names = ["Ziad", "Dartia"];\n'
                '  for (final name in names) {\n'
                '    print("hello \$name");\n'
                '  }\n'
                '  print("done");\n'
                '}\n',
            suggestedName: 'main.dart',
          );
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(tabs: [SessionTab(path: path, cursor: 0)], activeIndex: 0),
      );
    });

    await tester.pumpWidget(
      phoneFrame(EditorScreen(fileService: service, sessionStore: store)),
    );
    await settleRealWork(tester);

    await tester.tap(find.byTooltip('Find in file'));
    await settleRealWork(tester);
    await tester.enterText(
      find.ancestor(
        of: find.text('Find in file'),
        matching: find.byType(TextField),
      ),
      'print',
    );
    await settleRealWork(tester);

    expect(find.text('1/2'), findsOneWidget);
    await capture(tester, '05-find.png');
  });

  testWidgets('terminal', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final runner = DartRunner(
      sender: (code, stdin) async => const RunHttpResponse(
        statusCode: 200,
        body:
            '{"output":"hello from dartia\\n[1, 4, 9]\\n(1, record)\\n",'
            '"error":"","status":"success","exit_code":0,"signal":null,'
            '"truncated":false,"time":"0.3721","memory":"228672",'
            '"total":"0.3902","time_limit":5,"memory_limit":512}',
      ),
    );

    await tester.pumpWidget(phoneFrame(TerminalScreen(runner: runner)));
    await settleRealWork(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await settleRealWork(tester);

    expect(find.text('Finished'), findsOneWidget);
    await capture(tester, '06-terminal.png');
  });

  // ---- 0.3.1 ----

  /// Opens the editor on one saved file, with the given settings.
  Future<void> openEditor(
    WidgetTester tester,
    Directory documents,
    String code, {
    EditorSettings settings = const EditorSettings(),
    String name = 'main.dart',
  }) async {
    await tester.runAsync(() async {
      final path = await FileService(documentsDirectory: () async => documents)
          .save(content: code, suggestedName: name);
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(tabs: [SessionTab(path: path, cursor: 0)], activeIndex: 0),
      );
    });
    await tester.pumpWidget(
      phoneFrame(
        EditorScreen(
          fileService: SyncFileService(documents),
          sessionStore: SyncSessionStore(documents),
          settingsStore: FixedSettingsStore(settings),
        ),
      ),
    );
    await settleRealWork(tester);
  }

  testWidgets('file menu with the 0.3.1 entries', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(tester, documents, 'void main() {\n  print("hi");\n}\n');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);

    // The whole menu fits one phone screen at 40dp a row, new entries and all.
    expect(find.text('Word wrap: off'), findsOneWidget);
    expect(find.text('Mini toolbar: off'), findsOneWidget);
    expect(find.text('Read only: off'), findsOneWidget);
    expect(find.text('Code style'), findsOneWidget);
    expect(find.text('Format'), findsOneWidget);
    expect(find.text('Rename…'), findsOneWidget);
    await capture(tester, '07-file-menu-031.png');
  });

  testWidgets('file menu with the 0.4.0 entries', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(tester, documents, 'void main() {\n  print("hi");\n}\n');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);

    expect(find.text('New in a folder…'), findsOneWidget);
    expect(find.text('Open a file anywhere…'), findsOneWidget);
    expect(find.text('Import a copy…'), findsOneWidget);
    await capture(tester, '16-menu-040.png');
  });

  testWidgets('light code style', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '  final names = ["Ziad", "Dartia"];\n'
      '  for (final name in names) {\n'
      '    print("hello \$name");\n'
      '  }\n'
      '}\n',
      settings: const EditorSettings(styleName: 'Light'),
    );

    expect(find.text('Code style: Light'), findsNothing);
    await capture(tester, '09-light-style.png');
  });

  testWidgets('word wrap on', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '  final message = "a long line that does not fit the width of a phone screen at all, so it has to wrap somewhere";\n'
      '  print(message);\n'
      '}\n',
      settings: const EditorSettings(wordWrap: true),
    );

    await capture(tester, '10-word-wrap.png');
  });

  testWidgets('format before and after', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '      final items = [1, 2, 3];\n'
      '   for (final n in items) {\n'
      '        print(n);   \n'
      '   }\n'
      '}\n',
    );

    await capture(tester, '11-format-before.png');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);
    await tester.tap(find.text('Format'));
    await settleRealWork(tester);

    await capture(tester, '12-format-after.png');
  });

  testWidgets('mini toolbar', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '  final names = ["Ziad", "Dartia"];\n'
      '  for (final name in names) {\n'
      '    print("hello \$name");\n'
      '  }\n'
      '}\n',
      settings: const EditorSettings(miniToolbar: true),
    );

    expect(find.byTooltip('Run'), findsNothing);
    await capture(tester, '14-mini-toolbar.png');
  });

  testWidgets('read only tab', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(tester, documents, 'void main() {\n  print("hi");\n}\n');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);
    await tester.tap(find.text('Read only: off'));
    await settleRealWork(tester);

    // The tab bar itself says the tab is locked, so the shot is taken with the
    // menu closed: the lock is the thing to look at.
    expect(find.byIcon(Icons.lock), findsOneWidget);
    expect(find.text('main.dart is read only now'), findsOneWidget);
    await capture(tester, '15-read-only.png');
  });

  /// Opens the editor on a document the user keeps outside the app: the tab
  /// comes back from its URI, the way it does after a restart.
  Future<FixedSafService> openExternalEditor(
    WidgetTester tester,
    Directory documents, {
    String name = 'notes.dart',
    String code = 'void main() {\n  print("hi");\n}\n',
    String uri = 'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fnotes.dart',
  }) async {
    final saf = FixedSafService({uri: code});
    await tester.runAsync(() async {
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(
          tabs: [SessionTab(uri: uri, name: name, cursor: 0)],
          activeIndex: 0,
        ),
      );
    });
    await tester.pumpWidget(
      phoneFrame(
        EditorScreen(
          fileService: SyncFileService(documents),
          sessionStore: SyncSessionStore(documents),
          settingsStore: FixedSettingsStore(const EditorSettings()),
          safService: saf,
        ),
      ),
    );
    await settleRealWork(tester);
    return saf;
  }

  testWidgets('a document outside the app', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openExternalEditor(tester, documents);
    await tester.enterText(
      find.byType(TextField),
      'void main() {\n  print("hi");\n}\n// edited',
    );
    await settleRealWork(tester);

    expect(find.text('notes.dart •'), findsOneWidget);
    await capture(tester, '17-document-outside-the-app.png');
  });

  testWidgets('saving a document asks first', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openExternalEditor(tester, documents);
    await tester.enterText(
      find.byType(TextField),
      'void main() {\n  print("hi");\n}\n// edited',
    );
    await settleRealWork(tester);

    await tester.tap(find.byTooltip('Save'));
    await settleRealWork(tester);

    expect(find.text('Write over the original?'), findsOneWidget);
    await capture(tester, '18-save-question.png');
  });

  // ---- 0.5.0 ----

  testWidgets('the matching bracket is highlighted', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '  final names = ["Ziad", "Dartia"];\n'
      '  for (final name in names) {\n'
      '    print("hello \$name");\n'
      '  }\n'
      '}\n',
    );

    // Caret right after the opening brace of the for loop: that brace and its
    // partner get a background.
    final field = tester.widget<TextField>(find.byType(TextField));
    final text = field.controller!.text;
    field.controller!.selection = TextSelection.collapsed(
      offset: text.indexOf('for (') + 'for (final name in names) {'.length,
    );
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    await settleRealWork(tester);

    await capture(tester, '19-matching-bracket.png');
  });

  testWidgets('find and replace', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n  print(1);\n  print(2);\n  print(3);\n}\n',
    );

    await tester.tap(find.byTooltip('Find in file'));
    await settleRealWork(tester);
    await tester.enterText(
      find.ancestor(
        of: find.text('Find in file'),
        matching: find.byType(TextField),
      ),
      'print',
    );
    await settleRealWork(tester);
    await tester.enterText(
      find.ancestor(
        of: find.text('Replace with'),
        matching: find.byType(TextField),
      ),
      'write',
    );
    await settleRealWork(tester);

    expect(find.text('1/3'), findsOneWidget);
    await capture(tester, '20-find-replace.png');
  });

  testWidgets('a folded block', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(
      tester,
      documents,
      'void main() {\n'
      '  final names = ["Ziad", "Dartia"];\n'
      '  for (final name in names) {\n'
      '    print("hello \$name");\n'
      '    print(name.length);\n'
      '  }\n'
      '}\n',
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.selection = TextSelection.collapsed(
      offset: field.controller!.text.indexOf('print("hello'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);
    await tester.tap(find.text('Fold block'));
    await settleRealWork(tester);

    expect(find.text('Folded · tap to unfold'), findsOneWidget);
    await capture(tester, '21-folded.png');
  });

  testWidgets('the snippet list', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(tester, documents, 'void main() {\n  \n}\n');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);
    await tester.tap(find.text('Snippets…'));
    await settleRealWork(tester);

    expect(find.text('for in'), findsOneWidget);
    await capture(tester, '22-snippets.png');
  });

  testWidgets('rename dialog', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openEditor(tester, documents, 'void main() {\n  print("hi");\n}\n');

    await tester.tap(find.byTooltip('File'));
    await settleRealWork(tester);
    await tester.tap(find.text('Rename…'));
    await settleRealWork(tester);

    expect(find.text('Rename'), findsWidgets);
    await capture(tester, '13-rename-dialog.png');
  });

  /// A project of two files, opened the way a user has it: both tabs, main.dart
  /// active, module.dart next to it on disk.
  Future<void> openProject(
    WidgetTester tester,
    Directory documents, {
    required String mainCode,
    required String moduleCode,
    DartRunner? runner,
    EditorSettings settings = const EditorSettings(),
  }) async {
    await tester.runAsync(() async {
      final service = FileService(documentsDirectory: () async => documents);
      final mainPath = await service.save(
        content: mainCode,
        suggestedName: 'main.dart',
      );
      final modulePath = await service.save(
        content: moduleCode,
        suggestedName: 'module.dart',
      );
      await SessionStore(documentsDirectory: () async => documents).save(
        Session(
          tabs: [
            SessionTab(path: mainPath, cursor: 0),
            SessionTab(path: modulePath, cursor: 0),
          ],
          activeIndex: 0,
        ),
      );
    });
    await tester.pumpWidget(
      phoneFrame(
        EditorScreen(
          fileService: SyncFileService(documents),
          sessionStore: SyncSessionStore(documents),
          settingsStore: FixedSettingsStore(settings),
          dartRunner: runner,
        ),
      ),
    );
    await settleRealWork(tester);
  }

  testWidgets('a run of a project of two files', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // The answer below is the real one the service gave for this exact program
    // on 13 Dec 2026, recorded through tool/bundle_probe.dart.
    final runner = DartRunner(
      sender: (code, stdin) async => const RunHttpResponse(
        statusCode: 200,
        body:
            '{"output":"Hello, Hello, World!\\n42\\n","error":"",'
            '"status":"success","exit_code":0,"signal":null,'
            '"truncated":false,"time":"0.4605","memory":"229668",'
            '"total":"0.48","time_limit":5,"memory_limit":512}',
      ),
    );

    await openProject(
      tester,
      documents,
      mainCode:
          "import 'module.dart' as m;\n"
          '\n'
          'void main() {\n'
          "  print(m.greet('Hello, World!'));\n"
          '  print(m.twice(21));\n'
          '}\n',
      moduleCode:
          'String greet(String name) {\n'
          "  return 'Hello, \$name';\n"
          '}\n'
          '\n'
          'int twice(int value) => value * 2;\n',
      runner: runner,
      // Wrapped, so the whole of both statements is readable in the shot.
      settings: const EditorSettings(wordWrap: true),
    );

    await tester.tap(find.byTooltip('Run'));
    await settleRealWork(tester);

    expect(find.text('Hello, Hello, World!\n42\n'), findsOneWidget);
    expect(
      find.textContaining('2 files'),
      findsWidgets,
      reason: 'the sheet says how many files went',
    );
    await capture(tester, '23-project-run.png');
  });

  testWidgets('the problems panel', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openProject(
      tester,
      documents,
      mainCode:
          "import 'module.dart';\n"
          '\n'
          "String helper() => 'from main';\n"
          '\n'
          'void main() {\n'
          '  final unused = 1;\n'
          "  print(greet('Ziad'))\n"
          '}\n',
      moduleCode:
          'String greet(String name) {\n'
          "  return 'Hello, \$name';\n"
          '}\n'
          '\n'
          "String helper() => 'from module';\n",
    );

    await tester.tap(find.byTooltip('Problems'));
    await settleRealWork(tester);

    expect(find.text('Problems'), findsWidgets);
    expect(find.textContaining('in 2 files'), findsOneWidget);
    expect(find.textContaining('helper'), findsWidgets);
    await capture(tester, '24-problems-panel.png');
  });

  testWidgets('a run that is refused before it is sent', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var sent = false;
    final runner = DartRunner(
      sender: (code, stdin) async {
        sent = true;
        return const RunHttpResponse(
          statusCode: 200,
          body: '{"status":"success","exit_code":0}',
        );
      },
    );

    await openProject(
      tester,
      documents,
      mainCode:
          "import 'module.dart' as m;\n"
          '\n'
          'void main() {\n'
          '  print(m.missing());\n'
          '}\n',
      moduleCode:
          'String greet(String name) {\n'
          "  return 'Hello, \$name';\n"
          '}\n',
      runner: runner,
    );

    await tester.tap(find.byTooltip('Run'));
    await settleRealWork(tester);

    expect(
      find.textContaining('could not be put into one file'),
      findsOneWidget,
    );
    expect(
      find.textContaining('"missing" is not declared in module.dart'),
      findsOneWidget,
    );
    expect(sent, isFalse, reason: 'nothing was sent to the service');
    await capture(tester, '25-run-blocked.png');
  });
}
