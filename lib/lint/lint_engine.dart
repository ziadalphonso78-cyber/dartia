import 'lint_finding.dart';
import 'lint_project.dart';
import 'lint_rule.dart';
import 'rules.dart';

/// What the rules found in a project.
class LintReport {
  const LintReport({
    required this.findings,
    required this.fileCount,
    required this.ruleCount,
  });

  /// Worst first.
  final List<LintFinding> findings;

  final int fileCount;
  final int ruleCount;

  bool get isEmpty => findings.isEmpty;

  int get errorCount => _count(LintSeverity.error);

  int get warningCount => _count(LintSeverity.warning);

  int get infoCount => _count(LintSeverity.info);

  int get total => findings.length;

  int _count(LintSeverity severity) =>
      findings.where((finding) => finding.severity == severity).length;

  /// The findings for one file, in line order.
  List<LintFinding> forFile(String name) =>
      findings.where((finding) => finding.fileName == name).toList();
}

/// Runs every rule over every file in [project].
///
/// A rule that throws on a file is reported as a finding instead of stopping
/// the run: one broken check must not take the other checks with it.
LintReport lintProject(LintProject project, {List<LintRule> rules = lintRules}) {
  final findings = <LintFinding>[];
  for (final rule in rules) {
    for (final file in project.all) {
      try {
        findings.addAll(rule.check(file, project));
      } on Object catch (error) {
        findings.add(
          LintFinding(
            fileName: file.name,
            line: 1,
            column: 1,
            ruleId: rule.id,
            message: 'The ${rule.id} check stopped on this file: $error',
            severity: LintSeverity.info,
          ),
        );
      }
    }
  }
  findings.sort(_worstFirst);
  return LintReport(
    findings: findings,
    fileCount: project.files.length,
    ruleCount: rules.length,
  );
}

int _worstFirst(LintFinding a, LintFinding b) {
  final bySeverity = a.severity.index.compareTo(b.severity.index);
  if (bySeverity != 0) return bySeverity;
  final byFile = a.fileName.compareTo(b.fileName);
  if (byFile != 0) return byFile;
  final byLine = a.line.compareTo(b.line);
  if (byLine != 0) return byLine;
  return a.column.compareTo(b.column);
}
