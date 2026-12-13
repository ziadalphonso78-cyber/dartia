import 'dart_source_scan.dart';
import 'project_reader.dart';

/// One file of a project: the entry file, or a file it reaches.
class ProjectFile {
  const ProjectFile({required this.path, required this.content, this.uri});

  /// The file's path inside the project, e.g. `main.dart` or `lib/util.dart`.
  ///
  /// A path, not a name: a project can hold `a/util.dart` and `b/util.dart`,
  /// and those are two different files.
  final String path;

  /// The text that will be compiled. For an open tab this is the buffer, not
  /// the last saved copy, so what runs is what the user sees.
  final String content;

  /// The document URI when the file lives outside the app, in a folder the
  /// user granted.
  final String? uri;
}

/// What a run sends: the entry file plus every file it reaches through a
/// relative import.
///
/// A project is what the entry file can reach, not every file in the folder. A
/// tab the entry never imports must not change what a run does, and a file the
/// user never opened must still be there when something imports it.
class ProjectSource {
  const ProjectSource({
    required this.entryName,
    required this.files,
    this.missing = const <String>[],
    this.unreadable = const <String, String>{},
  });

  /// The entry file's path inside the project.
  final String entryName;

  /// The files, entry first, then in the order they were reached.
  final Map<String, ProjectFile> files;

  /// Paths that an import named and the project does not have.
  final List<String> missing;

  /// The files an import named that could not be read, mapped to why: a project
  /// past its size limits, a file that is not text, or a device that refused
  /// it. They are not in [files] and they are not in [missing] either, because
  /// "not there" and "there but unreadable" need different words.
  final Map<String, String> unreadable;

  /// Why files could not be read, one sentence each.
  List<String> get problems => unreadable.values.toList(growable: false);

  bool get isSingleFile => files.length == 1;
  int get fileCount => files.length;
}

/// Reads a file the project needs, or answers null when there is no such file.
typedef ProjectFileReader = Future<String?> Function(String path);

/// [path] with the noise taken out: no leading `./`, no doubled slashes.
String normalizeProjectPath(String path) {
  final segments = <String>[];
  for (final segment in path.trim().replaceAll(r'\', '/').split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    segments.add(segment);
  }
  return segments.join('/');
}

/// The folder part of [path], or '' when the file sits at the project root.
String directoryOfProjectPath(String path) {
  final normalized = normalizeProjectPath(path);
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? '' : normalized.substring(0, slash);
}

/// The project path an import points at, resolved against the file that wrote
/// it, or '' when it does not name a file inside the project.
///
/// `lib/util.dart` and `../lib/util.dart` are both resolved to the same path;
/// an import that climbs above the project root, an absolute path, a
/// `dart:`/`package:` library and anything that is not a `.dart` file are not
/// part of the project.
String resolveImportPath(String fromPath, String uri) {
  final trimmed = uri.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('dart:') || trimmed.startsWith('package:')) return '';
  final cleaned = trimmed.replaceAll(r'\', '/');
  if (cleaned.startsWith('/')) return '';
  if (!cleaned.endsWith('.dart')) return '';

  final segments = <String>[];
  final directory = directoryOfProjectPath(fromPath);
  if (directory.isNotEmpty) segments.addAll(directory.split('/'));
  for (final segment in cleaned.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.isEmpty) return '';
      segments.removeLast();
      continue;
    }
    segments.add(segment);
  }
  if (segments.isEmpty) return '';
  return segments.join('/');
}

/// Collects the entry file and everything it reaches through relative imports.
///
/// Only imports and exports are followed: a `part` is inlined where its
/// directive sits, which is the bundler's job, and a part cannot import
/// anything anyway.
Future<ProjectSource> loadProject({
  required String entryName,
  required String entryContent,
  required ProjectFileReader readFile,
  String? entryUri,
}) async {
  final entry = normalizeProjectPath(entryName);
  final files = <String, ProjectFile>{};
  final missing = <String>[];
  final unreadable = <String, String>{};
  final queue = <ProjectFile>[
    ProjectFile(
      path: entry.isEmpty ? entryName : entry,
      content: entryContent,
      uri: entryUri,
    ),
  ];
  while (queue.isNotEmpty) {
    final file = queue.removeAt(0);
    if (files.containsKey(file.path)) continue;
    files[file.path] = file;
    for (final directive in dartDirectives(file.content)) {
      if (!directive.isLocal) continue;
      if (directive.kind == DartDirectiveKind.partOf) continue;
      final path = resolveImportPath(file.path, directive.uri);
      // An import the project cannot name is reported by the bundler, which
      // knows which of the reasons it was.
      if (path.isEmpty) continue;
      if (files.containsKey(path)) continue;
      String? content;
      try {
        content = await readFile(path);
      } on ProjectReadStop catch (stop) {
        // A file that cannot be read is recorded with its path and the reason,
        // so it is never mistaken for a file that does not exist. A stop that
        // is about the whole project (past a limit) ends the walk; one that is
        // about this file alone lets the rest of the project be read.
        unreadable[stop.path.isEmpty ? path : stop.path] = stop.message;
        if (stop.fatal) queue.clear();
        continue;
      } on Object {
        content = null;
      }
      if (content == null) {
        if (!missing.contains(path)) missing.add(path);
        continue;
      }
      queue.add(ProjectFile(path: path, content: content));
    }
  }
  return ProjectSource(
    entryName: files.keys.first,
    files: files,
    missing: missing,
    unreadable: unreadable,
  );
}
