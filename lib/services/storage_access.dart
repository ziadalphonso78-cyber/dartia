import 'package:path/path.dart' as p;

import 'project_reader.dart';
import 'saf_service.dart';

/// How a project's files are reached.
enum ProjectAccessKind {
  /// The app's own folder: the files the editor keeps for the user.
  appFolder,

  /// By real path, with "All files access" granted.
  allFiles,

  /// Through a folder the user granted with the Storage Access Framework.
  tree,

  /// Only the file that is open: no folder is reachable, so its imports are
  /// not either.
  documentOnly,
}

/// The reader for one project, and how it was reached.
class ProjectReaderChoice {
  const ProjectReaderChoice({
    required this.kind,
    required this.entryPath,
    required this.read,
    this.root,
    this.tree,
  });

  final ProjectAccessKind kind;

  /// The entry file's path inside the project.
  final String entryPath;

  /// Reads a project path, or answers null when the project has no such file.
  final Future<String?> Function(String path) read;

  /// The folder the paths are relative to, for [ProjectAccessKind.allFiles].
  final String? root;

  /// The granted folder, for [ProjectAccessKind.tree].
  final SafTree? tree;

  bool get canFollowImports => kind != ProjectAccessKind.documentOnly;
}

/// Works out how to read the files around a document the user opened.
///
/// The order is deliberate. "All files access" is the fastest and the only one
/// that needs no picker, so it is asked first; a granted folder covers a whole
/// project without that permission; and a document on its own is the honest
/// answer when neither is available.
class StorageAccess {
  StorageAccess({SafService? saf}) : _saf = saf ?? SafService();

  final SafService _saf;

  /// Whether this build may read the storage by path right now.
  Future<bool> hasAllFilesAccess() => _saf.allFilesAccess();

  /// Opens the settings screen that grants it. Only from a tap.
  Future<bool> openAllFilesSettings() => _saf.openAllFilesSettings();

  /// The granted folder that holds [uri], or null.
  Future<SafTree?> treeFor(String uri) => _saf.treeFor(uri);

  /// Asks the user for a folder.
  Future<SafTree?> openTree({String? nearUri}) =>
      _saf.openTree(nearUri: nearUri);

  /// The entries of the granted folder, for a file picker.
  Future<List<SafEntry>> children(SafTree tree, {String? documentId}) =>
      _saf.children(treeUri: tree.uri, documentId: documentId);

  /// The reader for a document the user opened from outside the app.
  ///
  /// Returns a reader that only sees the document itself when neither "All
  /// files access" nor a granted folder is available; the caller decides
  /// whether to ask for one.
  Future<ProjectReaderChoice> forDocument({
    required String uri,
    required String entryName,
  }) async {
    if (await _saf.allFilesAccess()) {
      final path = await _saf.realPath(uri);
      if (path != null && path.isNotEmpty) {
        final reader = FileProjectReader(root: p.dirname(path));
        return ProjectReaderChoice(
          kind: ProjectAccessKind.allFiles,
          entryPath: p.basename(path),
          root: p.dirname(path),
          read: reader.read,
        );
      }
    }

    final tree = await _saf.treeFor(uri);
    if (tree != null) {
      final info = await _saf.documentInfo(uri);
      final documentId = info?.documentId;
      if (documentId != null) {
        final relative = _relativeTo(tree.documentId, documentId);
        if (relative != null) {
          final reader = TreeProjectReader(
            rootDocumentId: tree.documentId,
            readDocument: (id) =>
                _saf.readTreeFile(treeUri: tree.uri, documentId: id),
          );
          return ProjectReaderChoice(
            kind: ProjectAccessKind.tree,
            entryPath: relative,
            tree: tree,
            read: reader.read,
          );
        }
      }
    }

    return ProjectReaderChoice(
      kind: ProjectAccessKind.documentOnly,
      entryPath: entryName,
      read: (path) async => null,
    );
  }

  /// The entry at [path] inside [tree], walking down one folder at a time.
  ///
  /// A file read through a granted folder has no real path, so the only way to
  /// write it back is by its document URI, and this is where that comes from.
  Future<SafEntry?> entryFor(SafTree tree, String path) async {
    var documentId = tree.documentId;
    SafEntry? found;
    for (final segment in path.split('/')) {
      if (segment.isEmpty) continue;
      final entries = await children(tree, documentId: documentId);
      final matches = entries.where((entry) => entry.name == segment);
      if (matches.isEmpty) return null;
      found = matches.first;
      documentId = found.documentId;
    }
    return found;
  }

  /// [documentId] without the granted folder's id in front of it, or null when
  /// the document is not inside that folder.
  static String? _relativeTo(String rootDocumentId, String documentId) {
    if (documentId == rootDocumentId) return null;
    final prefix = '$rootDocumentId/';
    if (!documentId.startsWith(prefix)) return null;
    final relative = documentId.substring(prefix.length);
    return relative.isEmpty ? null : relative;
  }
}
