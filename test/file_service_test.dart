import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory appDocuments;
  late Directory pickerCache;
  late FileService service;

  setUp(() async {
    appDocuments = await Directory.systemTemp.createTemp('dartia_documents');
    pickerCache = await Directory.systemTemp.createTemp('dartia_picker_cache');
    service = FileService(documentsDirectory: () async => appDocuments);
  });

  tearDown(() async {
    if (appDocuments.existsSync()) await appDocuments.delete(recursive: true);
    if (pickerCache.existsSync()) await pickerCache.delete(recursive: true);
  });

  /// The file `file_picker` hands back: a copy in the app cache, not the
  /// document the user picked.
  Future<File> cacheCopy(String name, String content) async {
    final file = File(p.join(pickerCache.path, name));
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return file;
  }

  test('opening copies the picked file into app storage', () async {
    final picked = await cacheCopy('notes.dart', 'void main() {}\n');

    final opened = await service.importFile(picked);

    expect(opened.name, 'notes.dart');
    expect(opened.content, 'void main() {}\n');
    expect(opened.path, isNot(picked.path));
    expect(p.isWithin(appDocuments.path, opened.path), isTrue,
        reason: 'the editor must own the file it edits');
    expect(File(opened.path).readAsStringSync(), 'void main() {}\n');
  });

  test('the save round-trip writes the edit to the app-owned file', () async {
    final picked = await cacheCopy('notes.dart', 'void main() {}\n');
    final opened = await service.importFile(picked);

    final savedPath = await service.save(
      content: 'void main() { print(1); }\n',
      path: opened.path,
      suggestedName: opened.name,
    );

    expect(savedPath, opened.path);
    expect(File(savedPath).readAsStringSync(), 'void main() { print(1); }\n');
  });

  test('a saved edit survives the picker cache being cleared', () async {
    final picked = await cacheCopy('notes.dart', 'void main() {}\n');
    final opened = await service.importFile(picked);
    await service.save(
      content: 'edited\n',
      path: opened.path,
      suggestedName: opened.name,
    );

    // Android clears the cache directory, and iOS empties its temp directory.
    await pickerCache.delete(recursive: true);

    expect(File(opened.path).readAsStringSync(), 'edited\n');
  });

  test('two files with the same name get separate app-owned paths', () async {
    final first = await cacheCopy('notes.dart', 'first\n');
    final second = File(p.join(pickerCache.path, 'other', 'notes.dart'));
    await second.parent.create(recursive: true);
    await second.writeAsString('second\n');

    final firstOpened = await service.importFile(first);
    final secondOpened = await service.importFile(second);

    expect(firstOpened.path, isNot(secondOpened.path));
    await service.save(
      content: 'first edited\n',
      path: firstOpened.path,
      suggestedName: firstOpened.name,
    );
    expect(File(secondOpened.path).readAsStringSync(), 'second\n');
  });

  test('a file that has never been saved gets a path the app owns', () async {
    final path = await service.save(
      content: 'void main() {}',
      suggestedName: 'untitled1.dart',
    );

    expect(p.isWithin(appDocuments.path, path), isTrue);
    expect(p.basename(path), 'untitled1.dart');
    expect(File(path).readAsStringSync(), 'void main() {}');
  });

  test('saving the same unsaved name twice does not overwrite the first', () async {
    final first = await service.save(content: 'one', suggestedName: 'untitled1.dart');
    final second = await service.save(content: 'two', suggestedName: 'untitled1.dart');

    expect(first, isNot(second));
    expect(File(first).readAsStringSync(), 'one');
    expect(File(second).readAsStringSync(), 'two');
  });
}
