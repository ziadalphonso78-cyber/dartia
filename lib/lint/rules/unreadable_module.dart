import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// A file an import named that could not be read.
///
/// The file is not missing: it is there and something stopped the app from
/// reading it, such as bytes that are not UTF-8, a size past what a run
/// carries, or a device that refused it. A run cannot include a file it could
/// not read, so this is an error, and the message says which of the reasons it
/// was.
class UnreadableModuleRule extends LintRule {
  const UnreadableModuleRule();

  @override
  String get id => 'unreadable-module';

  @override
  String get description => 'A file a run needs that could not be read.';

  @override
  bool get projectWide => true;

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final entry in project.unreadable.entries) {
      final importers = project.graph.importersOf(entry.key);
      findings.add(
        LintFinding(
          fileName: entry.key,
          line: 0,
          column: 1,
          ruleId: id,
          message:
              '${entry.key} could not be read, so a run cannot include it: '
              '${entry.value}'
              '${importers.isEmpty ? '' : ' It is imported from ${importers.join(', ')}.'}',
          severity: LintSeverity.error,
          blocksRun: true,
        ),
      );
    }
    return findings;
  }
}
