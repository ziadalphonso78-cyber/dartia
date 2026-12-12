import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Reads and writes the editor's own copies of Dart files.
///
/// `file_picker` never hands back the document the user picked: on Android it
/// copies the file into the app cache, and on iOS it moves it into
/// `NSTemporaryDirectory()`. Neither location survives the system clearing
/// storage, and on iOS the app does not own the original at all. So the editor
/// keeps its files in the app's documents directory: [importFile] copies the
/// picked file there when it is opened, and every save writes to that copy,
/// which is a path the app owns and can always write.
class FileService {
  FileService({Future<Directory> Function()? documentsDirectory})
      : _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory;

  /// Subdirectory of the app documents directory that holds edited files.
  static const String editorDirectoryName = 'dartia';

  final Future<Directory> Function() _documentsDirectory;

  Future<Directory> _editorDirectory() async {
    final base = await _documentsDirectory();
    final dir = Directory(p.join(base.path, editorDirectoryName));
    await dir.create(recursive: true);
    return dir;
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
  Future<OpenedFile> importFile(File source) async {
    final content = await source.readAsString();
    final name = p.basename(source.path);
    final targetPath =
        await _uniquePath(await _editorDirectory(), name);
    await File(targetPath).writeAsString(content, flush: true);
    return OpenedFile(name: name, path: targetPath, content: content);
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

  /// [dir]/[fileName], with a " (2)", " (3)"… suffix if that name is taken,
  /// so opening two different `notes.dart` files never makes them share a path.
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
}

class OpenedFile {
  OpenedFile({required this.name, required this.path, required this.content});

  final String name;
  final String path;
  final String content;
}
