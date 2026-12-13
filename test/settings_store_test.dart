import 'dart:io';

import 'package:dart_code_editor/services/editor_settings.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory documents;
  late SettingsStore store;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('dartia_settings');
    store = SettingsStore(documentsDirectory: () async => documents);
  });

  tearDown(() async {
    if (documents.existsSync()) await documents.delete(recursive: true);
  });

  test('no file means the defaults', () async {
    final settings = await store.load();

    expect(settings.styleName, 'Dark');
    expect(settings.wordWrap, isFalse);
    expect(settings.miniToolbar, isFalse);
  });

  test('settings round-trip', () async {
    await store.save(
      const EditorSettings(
        styleName: 'Paper',
        wordWrap: true,
        miniToolbar: true,
      ),
    );

    final loaded = await store.load();

    expect(loaded.styleName, 'Paper');
    expect(loaded.wordWrap, isTrue);
    expect(loaded.miniToolbar, isTrue);
  });

  test('a damaged settings file falls back to the defaults', () async {
    final dir = Directory(p.join(documents.path, 'dartia'))
      ..createSync(recursive: true);
    await File(p.join(dir.path, '.settings.json')).writeAsString('{oops');

    expect((await store.load()).styleName, 'Dark');
  });

  test('writing leaves no temporary file behind', () async {
    await store.save(const EditorSettings(styleName: 'Midnight'));

    final dir = Directory(p.join(documents.path, 'dartia'));
    expect(dir.listSync().map((entity) => p.basename(entity.path)), [
      '.settings.json',
    ]);
  });

  test('the settings file is not listed as one of the user files', () async {
    final service = FileService(documentsDirectory: () async => documents);
    await service.save(content: 'void main() {}\n', suggestedName: 'a.dart');
    await store.save(const EditorSettings(styleName: 'Midnight'));

    expect((await service.listFiles()).map((file) => file.name), ['a.dart']);
  });
}
