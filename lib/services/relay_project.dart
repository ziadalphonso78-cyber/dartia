import 'dart:convert';

import 'dart_source_scan.dart';
import 'project_source.dart';
import 'relay_runner.dart';

/// The `pubspec.yaml` a project runs with when it does not carry one.
///
/// A project of plain Dart files needs no packages, and a run needs a pubspec to
/// exist at all, so this is the smallest one that is still a real package.
const String defaultPubspec = 'name: dartia_project\n'
    'environment:\n'
    '  sdk: ^3.0.0\n';

/// The pubspec a project runs with when it carries none of its own: the
/// smallest one that still names the packages its files import.
///
/// A relay resolves packages on the runner, so a `package:` import only works
/// if the pubspec asks for it. Sending [defaultPubspec] for a project that
/// imports one left `pub get` with nothing to fetch, and the compile then
/// failed with *Couldn't resolve the package 'path'*.
String pubspecNamingImports(Set<String> packages) {
  if (packages.isEmpty) return defaultPubspec;
  final sorted = packages.toList()..sort();
  final buffer = StringBuffer(defaultPubspec)..writeln('dependencies:');
  for (final name in sorted) {
    buffer.writeln('  $name: any');
  }
  return buffer.toString();
}

/// The name of the file a project keeps its dependencies in.
const String pubspecName = 'pubspec.yaml';

/// The packages a project's files import, in the order they first appear.
///
/// Read from the directives, so a `package:` name inside a comment or a string
/// is not counted.
Set<String> importedPackages(ProjectSource project) {
  final found = <String>{};
  for (final file in project.files.values) {
    for (final directive in dartDirectives(file.content)) {
      final uri = directive.uri;
      if (!uri.startsWith('package:')) continue;
      final rest = uri.substring('package:'.length);
      final slash = rest.indexOf('/');
      if (slash <= 0) continue;
      found.add(rest.substring(0, slash));
    }
  }
  return found;
}

/// [project] as the relay takes it, with the pubspec it runs with.
///
/// A project that carries its own `pubspec.yaml` keeps it, dependencies and all;
/// one that does not gets [defaultPubspec], so a project of plain files runs the
/// same way it always did.
RelayProject relayProjectOf(ProjectSource project, {String? entryPath}) {
  final files = <String, String>{
    for (final file in project.files.values) file.path: file.content,
  };
  final declared = files[pubspecName];
  return RelayProject(
    entry: entryPath ?? project.entryName,
    // A project that carries a pubspec keeps it, dependencies and all. One
    // that does not gets a pubspec naming what its files import, so the
    // runner has something to resolve.
    pubspec: declared == null || declared.trim().isEmpty
        ? pubspecNamingImports(importedPackages(project))
        : declared,
    files: files,
  );
}

/// Why a project cannot be sent as it is, or '' when it can.
///
/// The relay takes a project of a known size, so what it would refuse is
/// refused here first, with the same words the sheet shows for a run.
String relayProjectProblem(RelayProject project) {
  const maxFiles = 40;
  const maxFileBytes = 1024 * 1024;
  const maxTotalBytes = 2 * 1024 * 1024;
  const maxPubspecBytes = 8 * 1024;
  if (utf8.encode(project.pubspec).length > maxPubspecBytes) {
    return 'The $pubspecName is over ${maxPubspecBytes ~/ 1024} KB, and a run '
        'carries at most that.';
  }
  if (project.files.isEmpty) return 'This project has no files to send.';
  if (project.files.length > maxFiles) {
    return 'This project reaches more than $maxFiles files, and a run carries '
        'at most $maxFiles.';
  }
  if (!project.files.containsKey(project.entry)) {
    return 'The file a run starts from, ${project.entry}, is not part of the '
        'project.';
  }
  var total = 0;
  for (final entry in project.files.entries) {
    final size = utf8.encode(entry.value).length;
    if (size > maxFileBytes) {
      return '${entry.key} is ${_size(size)}, and a run reads at most '
          '${_size(maxFileBytes)} of a single file.';
    }
    total += size;
  }
  if (total > maxTotalBytes) {
    return 'This project is over ${_size(maxTotalBytes)} of code, and a run '
        'carries at most that much.';
  }
  return '';
}

String _size(int bytes) {
  final mb = bytes / (1024 * 1024);
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
  return '${(bytes / 1024).round()} KB';
}
