import 'dart:io';

import 'package:dart_code_editor/services/file_service.dart';
import 'package:dart_code_editor/services/session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory documents;
  late SessionStore store;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('dartia_session');
    store = SessionStore(documentsDirectory: () async => documents);
  });

  tearDown(() async {
    if (documents.existsSync()) await documents.delete(recursive: true);
  });

  test('a session round-trips with its tabs, carets and active tab', () async {
    await store.save(
      const Session(
        tabs: [
          SessionTab(path: '/app/documents/dartia/a.dart', cursor: 12),
          SessionTab(path: '/app/documents/dartia/b.dart', cursor: 0),
        ],
        activeIndex: 1,
      ),
    );

    final loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.activeIndex, 1);
    expect(loaded.tabs.map((tab) => tab.path), [
      '/app/documents/dartia/a.dart',
      '/app/documents/dartia/b.dart',
    ]);
    expect(loaded.tabs.first.cursor, 12);
  });

  test('no session file means no session', () async {
    expect(await store.load(), isNull);
  });

  test('a damaged session is ignored instead of breaking the launch', () async {
    final dir = Directory(p.join(documents.path, 'dartia'))
      ..createSync(recursive: true);
    await File(p.join(dir.path, '.session.json')).writeAsString('{not json');

    expect(await store.load(), isNull);
  });

  test('a session with no usable tab is treated as no session', () async {
    final dir = Directory(p.join(documents.path, 'dartia'))
      ..createSync(recursive: true);
    await File(p.join(dir.path, '.session.json'))
        .writeAsString('{"version":1,"activeIndex":3,"tabs":[{"cursor":4}]}');

    expect(await store.load(), isNull);
  });

  test('an out-of-range active index falls back to the first tab', () async {
    final dir = Directory(p.join(documents.path, 'dartia'))
      ..createSync(recursive: true);
    await File(p.join(dir.path, '.session.json')).writeAsString(
      '{"version":1,"activeIndex":9,"tabs":[{"path":"/x/a.dart","cursor":1}]}',
    );

    final loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.activeIndex, 0);
  });

  test('writing leaves no temporary file behind', () async {
    await store.save(
      const Session(
        tabs: [SessionTab(path: '/x/a.dart', cursor: 1)],
        activeIndex: 0,
      ),
    );

    final dir = Directory(p.join(documents.path, 'dartia'));
    expect(dir.listSync().map((entity) => p.basename(entity.path)), [
      '.session.json',
    ]);
  });

  test('the session file is not listed as one of the user files', () async {
    final service = FileService(documentsDirectory: () async => documents);
    await service.save(content: 'void main() {}\n', suggestedName: 'a.dart');
    await store.save(
      const Session(
        tabs: [SessionTab(path: '/x/a.dart', cursor: 1)],
        activeIndex: 0,
      ),
    );

    final files = await service.listFiles();

    expect(files.map((file) => file.name), ['a.dart']);
  });
}
