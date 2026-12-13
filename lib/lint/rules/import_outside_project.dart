import '../../services/dart_source_scan.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';
import '../module_graph.dart';

/// An import, export or part that points at something that is not a file inside
/// the project folder.
///
/// The folder the entry file lives in is the whole project, so a path that
/// climbs above it, is absolute, or is not a `.dart` file names nothing a run
/// can read. A run is not sent, because the file it needs cannot be included.
class ImportOutsideProjectRule extends LintRule {
  const ImportOutsideProjectRule();

  @override
  String get id => 'import-outside-project';

  @override
  String get description =>
      'A directive whose path is not a file inside the project folder.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final edge in project.graph.of(file.name)) {
      if (edge.gap != ModuleGap.outsideProject) continue;
      final what = switch (edge.kind) {
        DartDirectiveKind.import => 'Import',
        DartDirectiveKind.export => 'Export',
        DartDirectiveKind.part => 'Part',
        _ => 'Directive',
      };
      findings.add(
        LintFinding(
          fileName: file.name,
          line: edge.line,
          column: 1,
          ruleId: id,
          message:
              '$what of "${edge.uri}" points outside the project: it climbs '
              'above the project folder, is an absolute path, or is not a '
              '.dart file. A run carries the files inside the folder and '
              'cannot read this one.',
          severity: LintSeverity.error,
          blocksRun: true,
        ),
      );
    }
    return findings;
  }
}
