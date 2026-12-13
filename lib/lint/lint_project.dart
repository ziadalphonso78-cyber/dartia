import '../services/dart_source_scan.dart';

/// One file as the rules see it: the text, the text with comments and strings
/// blanked out, and what was read out of it once.
///
/// The scan is done once per file and shared by every rule, so a project with
/// ten files and ten rules is still one scan per file.
class LintFile {
  LintFile({required this.name, required this.content})
    : masked = maskDartSource(content);

  /// The name imports use, e.g. `module.dart`.
  final String name;

  final String content;

  /// [content] with comments and strings blanked out, at the same offsets.
  final String masked;

  late final List<String> lines = content.split('\n');

  late final List<String> maskedLines = masked.split('\n');

  late final List<DartDirective> directives = dartDirectives(content);

  /// The names declared at the top level, mapped to the line they are on.
  late final Map<String, int> declarations = topLevelDeclarations(content);

  /// True when this file is a part of another one, so it is not a library of
  /// its own.
  bool get isPart =>
      directives.any((directive) => directive.kind == DartDirectiveKind.partOf);
}

/// The files a run would send, as one project.
class LintProject {
  const LintProject({required this.entryName, required this.files});

  final String entryName;

  final Map<String, LintFile> files;

  Iterable<LintFile> get all => files.values;

  LintFile? file(String name) => files[name];

  /// The files other than [name], which is what a cross-file rule compares
  /// against.
  Iterable<LintFile> others(String name) =>
      files.values.where((file) => file.name != name);
}
