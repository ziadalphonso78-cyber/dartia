// Renders the real screens at phone size and writes PNGs, so a change can be
// looked at instead of imagined.
//
// It is not part of `flutter test`: it lives outside test/ on purpose, because
// it writes files and the font it loads is the one on this machine. Run it with
//
//     flutter test tool/screenshots/screenshot_test.dart
//
// and look in build/screenshots/.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_code_editor/screens/editor_screen.dart';
import 'package:dart_code_editor/screens/files_screen.dart';
import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:dart_code_editor/services/session_store.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

const _outputDirectory = 'build/screenshots';
final GlobalKey _shotKey = GlobalKey();

/// The test harness has no fonts of its own: without these, every glyph is a
/// box. Roboto comes with the SDK, the monospace face with the machine.
Future<void> loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final roboto = File(
      p.join(flutterRoot, 'bin/cache/artifacts/material_fonts/Roboto-Regular.ttf'),
    );
    if (roboto.existsSync()) {
      final loader = FontLoader('Roboto')
        ..addFont(Future.value(roboto.readAsBytesSync().buffer.asByteData()));
      await loader.load();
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
  final boundary = _shotKey.currentContext!.findRenderObject()!
      as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 3);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(p.join(_outputDirectory, name));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  // ignore: avoid_print
  print('wrote ${file.path} (${bytes.lengthInBytes} bytes)');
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
      ),
      home: child,
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  testWidgets('files screen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final documents = await Directory.systemTemp.createTemp('dartia_shots');
    addTearDown(() async {
      if (documents.existsSync()) await documents.delete(recursive: true);
    });
    final service = FileService(documentsDirectory: () async => documents);
    await service.save(
      content: 'void main() {\n  print("Hello, Dart!");\n}\n',
      suggestedName: 'main.dart',
    );
    await service.save(
      content: 'class Counter {\n  int value = 0;\n  void bump() => value++;\n}\n',
      suggestedName: 'counter.dart',
    );
    await service.save(
      content: '// notes\nfinal scores = [98, 72, 65];\n',
      suggestedName: 'notes.dart',
    );

    await tester.pumpWidget(phoneFrame(FilesScreen(fileService: service)));
    await tester.pumpAndSettle();

    await capture(tester, '01-files-screen.png');
  });

  testWidgets('a tab comes back after a restart', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final documents = await Directory.systemTemp.createTemp('dartia_shots');
    addTearDown(() async {
      if (documents.existsSync()) await documents.delete(recursive: true);
    });
    final service = FileService(documentsDirectory: () async => documents);
    final store = SessionStore(documentsDirectory: () async => documents);

    // First launch: open a file, type into it, then go to the background the
    // way the system does when the user leaves the app.
    final opened = await service.save(
      content: 'void main() {\n  final names = ["Ziad", "Dartia"];\n}\n',
      suggestedName: 'main.dart',
    );
    final firstLaunch = await tester.runAsync(() async {
      final saved = await service.openStored(opened);
      await service.save(
        content:
            'void main() {\n  final names = ["Ziad", "Dartia"];\n  for (final name in names) {\n    print("hello \$name");\n  }\n}\n',
        path: opened,
        suggestedName: 'main.dart',
      );
      await store.save(Session(
        tabs: [SessionTab(path: saved.path, cursor: 46)],
        activeIndex: 0,
      ));
      return saved;
    });
    expect(firstLaunch, isNotNull);

    // Second launch: a brand new widget tree, same storage.
    await tester.pumpWidget(phoneFrame(EditorScreen(
      fileService: service,
      sessionStore: store,
    )));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, contains('for (final name in names)'),
        reason: 'the restored tab shows the saved file');
    expect(field.controller!.selection.baseOffset, 46,
        reason: 'the caret is back where it was left');

    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    await capture(tester, '02-restored-tab.png');
  });

  testWidgets('run output', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final documents = await Directory.systemTemp.createTemp('dartia_shots');
    addTearDown(() async {
      if (documents.existsSync()) await documents.delete(recursive: true);
    });
    final service = FileService(documentsDirectory: () async => documents);
    final store = SessionStore(documentsDirectory: () async => documents);

    // The response below is a real one, recorded from the service on
    // 13 Dec 2026 for exactly this program.
    final runner = DartRunner(
      sender: (code, stdin) async => const RunHttpResponse(
        statusCode: 200,
        body: '{"output":"hello from dartia\\n[1, 4, 9]\\n(1, record)\\n",'
            '"error":"","status":"success","exit_code":0,"signal":null,'
            '"truncated":false,"time":"0.3721","memory":"228672",'
            '"total":"0.3902","time_limit":5,"memory_limit":512}',
      ),
    );

    await tester.pumpWidget(phoneFrame(EditorScreen(
      fileService: service,
      sessionStore: store,
      dartRunner: runner,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Run'));
    await tester.pumpAndSettle();

    await capture(tester, '03-run-output.png');
  });
}
