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
    expect(
      p.isWithin(appDocuments.path, opened.path),
      isTrue,
      reason: 'the editor must own the file it edits',
    );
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

  test(
    'saving the same unsaved name twice does not overwrite the first',
    () async {
      final first = await service.save(
        content: 'one',
        suggestedName: 'untitled1.dart',
      );
      final second = await service.save(
        content: 'two',
        suggestedName: 'untitled1.dart',
      );

      expect(first, isNot(second));
      expect(File(first).readAsStringSync(), 'one');
      expect(File(second).readAsStringSync(), 'two');
    },
  );

  test(
    'picking the same file again opens the app copy, not a second one',
    () async {
      final picked = await cacheCopy('main.dart', 'void main() {}\n');
      final first = await service.importFile(picked);
      expect(first.reused, isFalse);

      // The user edits the app's copy. That edit is the work.
      await File(first.path).writeAsString('void main() { print(1); }\n');

      final second = await service.importFile(picked);

      expect(second.path, first.path);
      expect(second.reused, isTrue);
      expect(
        second.content,
        'void main() { print(1); }\n',
        reason: 'the copy holding the edits is the one that opens',
      );
      final dir = Directory(
        p.join(appDocuments.path, FileService.editorDirectoryName),
      );
      final mainCopies = dir
          .listSync()
          .map((entity) => p.basename(entity.path))
          .where((name) => name.startsWith('main'))
          .toList();
      expect(mainCopies, [
        'main.dart',
      ], reason: 'a second pick must not leave a "main (2).dart" behind');
    },
  );

  test(
    'a different file that shares the name still gets its own copy',
    () async {
      final first = await cacheCopy('notes.dart', 'void main() {}\n');
      final imported = await service.importFile(first);

      final otherCache = await Directory.systemTemp.createTemp('dartia_other');
      addTearDown(() async {
        if (otherCache.existsSync()) await otherCache.delete(recursive: true);
      });
      final other = File(p.join(otherCache.path, 'notes.dart'));
      await other.writeAsString('void main() { print(2); }\n');

      final second = await service.importFile(other);

      expect(second.path, isNot(imported.path));
      expect(p.basename(second.path), 'notes (2).dart');
      expect(second.content, 'void main() { print(2); }\n');
    },
  );

  test(
    'listing shows the newest file first and hides the bookkeeping',
    () async {
      final older = await cacheCopy('older.dart', 'void main() {}\n');
      final newer = await cacheCopy('newer.dart', 'void main() {}\n');
      await service.importFile(older);
      final newerCopy = await service.importFile(newer);
      await File(newerCopy.path)
          .setLastModified(DateTime.now().add(const Duration(minutes: 1)));

      final files = await service.listFiles();

      expect(files.map((file) => file.name), ['newer.dart', 'older.dart']);
      expect(
        files.every((file) => !file.name.startsWith('.')),
        isTrue,
        reason: 'the import index is not one of the user files',
      );
      expect(files.first.size, greaterThan(0));
    },
  );

  test('deleting a file removes it and forgets its import record', () async {
    final picked = await cacheCopy('gone.dart', 'void main() {}\n');
    final imported = await service.importFile(picked);

    await service.delete(imported.path);

    expect(await File(imported.path).exists(), isFalse);
    expect(
      (await service.listFiles()).map((file) => file.name),
      isNot(contains('gone.dart')),
    );

    final again = await service.importFile(picked);
    expect(
      again.reused,
      isFalse,
      reason: 'a deleted file has no copy left to reuse',
    );
  });
}
