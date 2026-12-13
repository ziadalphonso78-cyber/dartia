import 'dart_source_scan.dart';

/// One file of a project: the entry file, or a file it reaches.
class ProjectFile {
  const ProjectFile({required this.name, required this.content, this.path});

  /// The name imports use, e.g. `module.dart`.
  final String name;

  /// The text that will be compiled. For an open tab this is the buffer, not
  /// the last saved copy, so what runs is what the user sees.
  final String content;

  /// Where the app keeps this file, when it is one of the app's own copies.
  final String? path;
}

/// What a run sends: the entry file plus every file it reaches through a
/// relative import.
///
/// A project is what the entry file can reach, not every file in the folder. A
/// tab the entry never imports must not change what a run does, and a file the
/// user forgot to open must still be there when something imports it.
class ProjectSource {
  const ProjectSource({required this.entryName, required this.files});

  final String entryName;

  /// The files, entry first, then in the order they were reached.
  final Map<String, ProjectFile> files;

  bool get isSingleFile => files.length == 1;
  int get fileCount => files.length;
}

/// Reads a file the project needs, or answers null when there is no such file.
typedef ProjectFileReader = Future<String?> Function(String name);

/// The file name an import points at, or '' when it does not name a file in
/// the project's own folder.
///
/// Dartia keeps its files flat in one folder, so an import can only name a
/// file next to it. `dart:` and `package:` name libraries that come from
/// somewhere else, and a path with a folder in it is not something the app can
/// resolve yet.
String projectFileNameFor(String uri) {
  final trimmed = uri.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('dart:') || trimmed.startsWith('package:')) return '';
  final normalized = trimmed.replaceAll('\\', '/');
  if (normalized.contains('/')) return '';
  if (!normalized.endsWith('.dart')) return '';
  return normalized;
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
}) async {
  final entry = projectFileNameFor(entryName);
  final files = <String, ProjectFile>{};
  final queue = <ProjectFile>[
    ProjectFile(
      name: entry.isEmpty ? entryName : entry,
      content: entryContent,
    ),
  ];
  while (queue.isNotEmpty) {
    final file = queue.removeAt(0);
    if (files.containsKey(file.name)) continue;
    files[file.name] = file;
    for (final directive in dartDirectives(file.content)) {
      if (!directive.isLocal) continue;
      if (directive.kind == DartDirectiveKind.partOf) continue;
      final name = projectFileNameFor(directive.uri);
      if (name.isEmpty || files.containsKey(name)) continue;
      String? content;
      try {
        content = await readFile(name);
      } on Object {
        content = null;
      }
      if (content == null) continue;
      queue.add(ProjectFile(name: name, content: content));
    }
  }
  return ProjectSource(entryName: files.keys.first, files: files);
}
