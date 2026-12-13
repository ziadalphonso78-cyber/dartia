import '../../services/dart_source_scan.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';
import '../module_graph.dart';

/// An import or export that names a file the project does not have.
///
/// Dart refuses to compile a library whose URI does not exist, so this is an
/// error and a run is not sent: the compiler would only report the name it
/// could not find, not the import that was wrong.
class MissingModuleRule extends LintRule {
  const MissingModuleRule();

  @override
  String get id => 'missing-module';

  @override
  String get description =>
      'An import or export that names a file the project does not have.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final edge in project.graph.of(file.name)) {
      if (!edge.isImportOrExport) continue;
      if (edge.gap != ModuleGap.notInProject) continue;
      final what = edge.kind == DartDirectiveKind.export
          ? 'Export'
          : 'Import';
      final uses = edge.prefix == null
          ? const <int>[]
          : prefixUseLines(file, edge.prefix!);
      findings.add(
        LintFinding(
          fileName: file.name,
          line: edge.line,
          column: 1,
          ruleId: id,
          message:
              '$what of "${edge.uri}": the project has no file named '
              '"${edge.target}", so nothing can come from it. Path: '
              '${project.graph.pathFor(edge)}.'
              '${uses.isEmpty ? '' : ' ${edge.prefix} is used on line ${uses.join(', ')}.'}',
          severity: LintSeverity.error,
          blocksRun: true,
        ),
      );
    }
    return findings;
  }
}
