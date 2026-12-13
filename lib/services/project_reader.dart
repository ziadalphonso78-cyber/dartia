import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// How much of a project one run will carry.
///
/// A run sends its files to a service with a time and a size limit, and a
/// folder can hold more than that. The limits are on the files the imports
/// actually reach, never on the folder: nothing is read until an import names
/// it.
class ProjectLimits {
  const ProjectLimits({
    this.maxFileBytes = 1024 * 1024,
    this.maxFiles = 40,
    this.maxTotalBytes = 2 * 1024 * 1024,
  });

  /// The largest single file, 1 MB.
  final int maxFileBytes;

  /// The most files a project may reach.
  final int maxFiles;

  /// The most text a project may add up to, 2 MB.
  final int maxTotalBytes;
}

/// Stops reading because the project is past [ProjectLimits].
///
/// It is a stop, not a missing file: the run has to say why instead of
/// pretending the file is not there.
class ProjectReadStop implements Exception {
  const ProjectReadStop(this.message, {this.path = '', this.fatal = true});

  final String message;

  /// The file the stop is about, when it is about one file rather than the
  /// project as a whole.
  final String path;

  /// True when reading has to stop for the whole project, because it is past a
  /// limit; false when only this one file cannot be read and the rest of the
  /// project still can.
  final bool fatal;

  @override
  String toString() => message;
}

/// Reads a project from a folder on the device, by real path.
///
/// This is the path taken when the app holds "All files access": the import is
/// resolved to a file next to the one being edited and read with `dart:io`,
/// with no SAF query in between. The size limits are [LimitedReader]'s job, so
/// this stays one thing: read the file.
class FileProjectReader {
  FileProjectReader({required this.root});

  /// The folder the project's paths are relative to.
  final String root;

  /// The text of the file at [path], or null when there is no such file.
  Future<String?> read(String path) async {
    final file = File(p.join(root, path));
    final List<int> bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw ProjectReadStop(
        '$path is not UTF-8 text, so it cannot be compiled.',
        path: path,
        fatal: false,
      );
    }
  }
}

/// Keeps a project inside [limits], wherever its bytes come from.
///
/// The entry file counts from the start, because the caller already has it in
/// memory. A project past a limit stops with a sentence the sheet can show;
/// it is a stop, not a missing file.
class LimitedReader {
  LimitedReader({
    required this.read,
    this.limits = const ProjectLimits(),
    String entryContent = '',
  }) {
    _bytes = utf8.encode(entryContent).length;
    _files = 1;
  }

  final Future<String?> Function(String path) read;
  final ProjectLimits limits;

  int _bytes = 0;
  int _files = 0;

  Future<String?> call(String path) async {
    if (_files >= limits.maxFiles) {
      throw ProjectReadStop(
        'This project reaches more than ${limits.maxFiles} files, and a run '
        'carries at most ${limits.maxFiles}.',
        path: path,
      );
    }
    final text = await read(path);
    if (text == null) return null;
    final size = utf8.encode(text).length;
    if (size > limits.maxFileBytes) {
      throw ProjectReadStop(
        '$path is ${_mb(size)}, and a run reads at most '
        '${_mb(limits.maxFileBytes)} of a single file.',
        path: path,
        fatal: false,
      );
    }
    if (_bytes + size > limits.maxTotalBytes) {
      throw ProjectReadStop(
        'This project is over ${_mb(limits.maxTotalBytes)} of code, and a run '
        'carries at most that much.',
        path: path,
      );
    }
    _bytes += size;
    _files += 1;
    return text;
  }

  static String _mb(int bytes) {
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).round()} KB';
  }
}

/// Reads a project through a folder the user granted with the Storage Access
/// Framework, by document id inside that folder.
///
/// The same [LimitedReader] caps apply to what it returns; only the way the
/// bytes are reached is different, because a granted folder has no real path.
class TreeProjectReader {
  TreeProjectReader({
    required this.rootDocumentId,
    required this.readDocument,
  });

  /// The document id of the folder the user granted.
  final String rootDocumentId;

  /// Reads one document inside the granted folder by its document id.
  final Future<String?> Function(String documentId) readDocument;

  Future<String?> read(String path) async {
    try {
      return await readDocument('$rootDocumentId/$path');
    } on Object {
      return null;
    }
  }
}
