import '../services/dart_source_scan.dart';
import 'module_graph.dart';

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
  LintProject({
    required this.entryName,
    required this.files,
    this.unreadable = const <String, String>{},
  });

  final String entryName;

  final Map<String, LintFile> files;

  /// Files an import named that could not be read, mapped to why. They are not
  /// in [files], so without this they would look like files that do not exist.
  final Map<String, String> unreadable;

  /// How the files reach each other, built once and shared by every rule that
  /// needs it.
  late final ModuleGraph graph = buildModuleGraph(
    entryName: entryName,
    files: files.values,
    unreadable: unreadable,
  );

  Iterable<LintFile> get all => files.values;

  LintFile? file(String name) => files[name];

  /// The file a project-wide rule is given.
  LintFile get entry => files[entryName] ?? files.values.first;

  /// The files other than [name], which is what a cross-file rule compares
  /// against.
  Iterable<LintFile> others(String name) =>
      files.values.where((file) => file.name != name);
}
