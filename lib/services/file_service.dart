import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A file the app owns, as shown on the files screen.
class StoredFile {
  const StoredFile({
    required this.name,
    required this.path,
    required this.modified,
    required this.size,
  });

  final String name;
  final String path;
  final DateTime modified;
  final int size;
}

/// A file opened in the editor.
class OpenedFile {
  OpenedFile({
    required this.name,
    required this.path,
    required this.content,
    this.reused = false,
  });

  final String name;
  final String path;
  final String content;

  /// True when this is the app's existing copy of a file that was picked
  /// again, not a copy that was just imported.
  final bool reused;
}

/// Reads and writes the editor's own copies of Dart files.
///
/// `file_picker` never hands back the document the user picked: on Android it
/// copies the file into the app cache, and on iOS it moves it into
/// `NSTemporaryDirectory()`. Neither location survives the system clearing
/// storage, and on iOS the app does not own the original at all. So the editor
/// keeps its files in the app's documents directory: [importFile] copies the
/// picked file there when it is opened, and every save writes to that copy,
/// which is a path the app owns and can always write.
///
/// Because that copy is where the work lives, [importFile] does not make a
/// second copy when the user picks the same file again: it recognises the
/// source it imported before and opens the copy that holds their edits.
class FileService {
  FileService({Future<Directory> Function()? documentsDirectory})
    : _documentsDirectory =
          documentsDirectory ?? getApplicationDocumentsDirectory;

  /// Subdirectory of the app documents directory that holds edited files.
  static const String editorDirectoryName = 'dartia';

  /// Bookkeeping file mapping an imported name to the copy it became.
  static const String indexFileName = '.imports.json';

  final Future<Directory> Function() _documentsDirectory;

  /// The folder the app keeps its own files in.
  ///
  /// The project reader walks a file's imports from here, which is why it is
  /// public: the editor does not own the layout, this class does.
  Future<Directory> editorDirectory() => _editorDirectory();

  Future<Directory> _editorDirectory() async {
    final base = await _documentsDirectory();
    final dir = Directory(p.join(base.path, editorDirectoryName));
    await dir.create(recursive: true);
    return dir;
  }

  /// Every file in the editor directory, newest first.
  ///
  /// Bookkeeping files (the import index, the saved session) are dotfiles and
  /// are left out, so nothing internal shows up on the files screen.
  Future<List<StoredFile>> listFiles() async {
    final dir = await _editorDirectory();
    final files = <StoredFile>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      final stat = await entity.stat();
      files.add(
        StoredFile(
          name: name,
          path: entity.path,
          modified: stat.modified,
          size: stat.size,
        ),
      );
    }
    files.sort((a, b) => b.modified.compareTo(a.modified));
    return files;
  }

  /// Reads a file the app owns.
  Future<String> readFile(String path) => File(path).readAsString();

  /// Opens a file the app already owns, by path.
  Future<OpenedFile> openStored(String path) async {
    final file = File(path);
    final content = await file.readAsString();
    return OpenedFile(
      name: p.basename(file.path),
      path: file.path,
      content: content,
      reused: true,
    );
  }

  /// Lets the user pick a `.dart`/`.txt` file and opens the app's own copy of
  /// it. Returns null if the user cancels.
  Future<OpenedFile?> pickAndOpen() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['dart', 'txt'],
    );
    final pickedPath = result?.files.single.path;
    if (pickedPath == null) return null;
    return importFile(File(pickedPath));
  }

  /// Copies [source] into the app's editor directory and returns that copy,
  /// which is the file the editor reads and writes from then on.
  ///
  /// [source] is the throwaway copy `file_picker` made, so it is only read
  /// here and never written to.
  ///
  /// Picking the same file a second time returns the copy already in the app
  /// instead of importing another one. The import index records the content
  /// each name was imported with, so a genuinely different file that happens
  /// to share a name still gets its own copy.
  Future<OpenedFile> importFile(File source) async {
    final content = await source.readAsString();
    final name = p.basename(source.path);
    final dir = await _editorDirectory();
    final index = await _readIndex(dir);
    final hash = _contentHash(content);

    final record = index[name];
    if (record != null && record['hash'] == hash) {
      final recordedPath = record['path'];
      if (recordedPath is String) {
        final existing = File(recordedPath);
        if (await existing.exists()) {
          return OpenedFile(
            name: name,
            path: existing.path,
            content: await existing.readAsString(),
            reused: true,
          );
        }
      }
    }

    final targetPath = await _uniquePath(dir, name);
    await File(targetPath).writeAsString(content, flush: true);
    index[name] = <String, Object?>{'hash': hash, 'path': targetPath};
    await _writeIndex(dir, index);
    return OpenedFile(name: name, path: targetPath, content: content);
  }

  /// Where the unsaved edits to a document outside the app are kept.
  ///
  /// A document the user opened from their own folder cannot be written on
  /// every pause: saving is their decision, and the file is not the app's. But
  /// leaving the edits only in memory would lose them when Android kills the
  /// process. So the buffer is copied here, next to the app's own files, and
  /// the tab comes back with its unsaved text while the document itself is
  /// untouched.
  static const String draftsDirectoryName = '.drafts';

  Future<File> _draftFile(String uri) async {
    final dir = Directory(
      p.join((await _editorDirectory()).path, draftsDirectoryName),
    );
    await dir.create(recursive: true);
    return File(p.join(dir.path, '${_contentHash(uri)}.draft'));
  }

  Future<void> writeDraft(String uri, String content) async {
    final file = await _draftFile(uri);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(content, flush: true);
    await temp.rename(file.path);
  }

  Future<String?> readDraft(String uri) async {
    final file = await _draftFile(uri);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteDraft(String uri) async {
    final file = await _draftFile(uri);
    if (await file.exists()) await file.delete();
  }

  /// Writes [content] to a throwaway copy under the editor directory's
  /// `.share` folder, for handing a document the app does not own to another
  /// app. The dot-folder keeps it off the files screen.
  Future<String> writeShareCopy({
    required String name,
    required String content,
  }) async {
    final dir = Directory(p.join((await _editorDirectory()).path, '.share'));
    await dir.create(recursive: true);
    final target = File(p.join(dir.path, name));
    await target.writeAsString(content, flush: true);
    return target.path;
  }

  /// Whether a file the app owns already uses this name.
  Future<bool> nameTaken(String name) async {
    final dir = await _editorDirectory();
    return File(p.join(dir.path, name)).exists();
  }

  /// Renames a file the app owns and returns its new path.
  ///
  /// It refuses a name that is already taken rather than inventing a " (2)"
  /// suffix: a rename the user typed should either happen or say why not.
  Future<String> rename({required String path, required String newName}) async {
    final file = File(path);
    final target = p.join(p.dirname(path), newName);
    if (target == path) return path;
    if (await File(target).exists()) {
      throw FileSystemException('A file named $newName already exists', target);
    }
    await file.rename(target);
    final dir = await _editorDirectory();
    final index = await _readIndex(dir);
    for (final entry in index.entries) {
      if (entry.value['path'] == path) {
        entry.value['path'] = target;
      }
    }
    await _writeIndex(dir, index);
    return target;
  }

  /// Writes [content] to [path] and returns the path it wrote to.
  ///
  /// When [path] is null (a file that has never been saved) a new file named
  /// [suggestedName] is created in the app's editor directory.
  Future<String> save({
    required String content,
    String? path,
    required String suggestedName,
  }) async {
    final targetPath =
        path ?? await _uniquePath(await _editorDirectory(), suggestedName);
    final file = File(targetPath);
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
    return targetPath;
  }

  /// Removes a file the app owns, and the import record that points at it, so
  /// picking that source again imports a fresh copy.
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
    final dir = await _editorDirectory();
    final index = await _readIndex(dir);
    final stale = [
      for (final entry in index.entries)
        if (entry.value['path'] == path) entry.key,
    ];
    if (stale.isEmpty) return;
    for (final name in stale) {
      index.remove(name);
    }
    await _writeIndex(dir, index);
  }

  /// [dir]/[fileName], with a " (2)", " (3)"… suffix if that name is taken,
  /// so opening two different files with the same name never makes them share
  /// a path.
  Future<String> _uniquePath(Directory dir, String fileName) async {
    var candidate = p.join(dir.path, fileName);
    final stem = p.basenameWithoutExtension(fileName);
    final extension = p.extension(fileName);
    var counter = 2;
    while (await File(candidate).exists()) {
      candidate = p.join(dir.path, '$stem ($counter)$extension');
      counter++;
    }
    return candidate;
  }

  Future<File> _indexFile(Directory dir) async {
    final file = File(p.join(dir.path, indexFileName));
    if (!await file.exists()) {
      await file.writeAsString('{}', flush: true);
    }
    return file;
  }

  Future<Map<String, Map<String, Object?>>> _readIndex(Directory dir) async {
    try {
      final file = await _indexFile(dir);
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return <String, Map<String, Object?>>{};
      return <String, Map<String, Object?>>{
        for (final entry in raw.entries)
          if (entry.value is Map)
            entry.key.toString(): <String, Object?>{
              for (final field in (entry.value as Map).entries)
                field.key.toString(): field.value,
            },
      };
    } catch (_) {
      // A damaged index only costs a duplicate copy on the next import; it is
      // never worth failing an open over.
      return <String, Map<String, Object?>>{};
    }
  }

  Future<void> _writeIndex(
    Directory dir,
    Map<String, Map<String, Object?>> index,
  ) async {
    final file = File(p.join(dir.path, indexFileName));
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(index), flush: true);
    await temp.rename(file.path);
  }

  /// FNV-1a, 32 bit: stable across runs and platforms, which is all the import
  /// index needs to tell "the same source again" from "another file with the
  /// same name".
  static int _contentHash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }
}
