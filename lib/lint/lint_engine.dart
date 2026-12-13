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
    this.entryName = '',
  });

  /// Worst first.
  final List<LintFinding> findings;

  final int fileCount;
  final int ruleCount;

  /// The file a run starts from, so a report can say what is in it.
  final String entryName;

  bool get isEmpty => findings.isEmpty;

  int get errorCount => _count(LintSeverity.error);

  int get warningCount => _count(LintSeverity.warning);

  int get infoCount => _count(LintSeverity.info);

  int get total => findings.length;

  /// The findings that stop a run from being sent.
  List<LintFinding> get blocking =>
      findings.where((finding) => finding.blocksRun).toList();

  /// True when a run cannot be sent until something is fixed.
  bool get blocksRun => findings.any((finding) => finding.blocksRun);

  /// Findings about the project rather than about one line of one file, such as
  /// a loop of imports or a file that could not be read.
  List<LintFinding> get projectLevel =>
      findings.where((finding) => finding.isProjectLevel).toList();

  int _count(LintSeverity severity) =>
      findings.where((finding) => finding.severity == severity).length;

  /// The findings for one file, in line order.
  List<LintFinding> forFile(String name) =>
      findings.where((finding) => finding.fileName == name).toList();

  /// The findings on a line of a file, which is what the editor marks in the
  /// code itself.
  List<LintFinding> onLinesOf(String name) =>
      forFile(name).where((finding) => !finding.isProjectLevel).toList();

  int countIn(String name) => onLinesOf(name).length;

  /// The findings grouped by the file they point at, files in the order their
  /// first finding appears. Findings with no line are left out: they belong to
  /// [projectLevel].
  Map<String, List<LintFinding>> get byFile {
    final grouped = <String, List<LintFinding>>{};
    for (final finding in findings) {
      if (finding.isProjectLevel) continue;
      grouped.putIfAbsent(finding.fileName, () => <LintFinding>[]).add(finding);
    }
    return grouped;
  }
}

/// Runs every rule over every file in [project].
///
/// A rule that throws on a file is reported as a finding instead of stopping
/// the run: one broken check must not take the other checks with it.
LintReport lintProject(LintProject project, {List<LintRule> rules = lintRules}) {
  final findings = <LintFinding>[];
  for (final rule in rules) {
    if (rule.projectWide) {
      try {
        findings.addAll(rule.check(project.entry, project));
      } on Object catch (error) {
        findings.add(_stopped(rule, project.entryName, error));
      }
      continue;
    }
    for (final file in project.all) {
      try {
        findings.addAll(rule.check(file, project));
      } on Object catch (error) {
        findings.add(_stopped(rule, file.name, error));
      }
    }
  }
  findings.sort(_worstFirst);
  return LintReport(
    findings: findings,
    fileCount: project.files.length,
    ruleCount: rules.length,
    entryName: project.entryName,
  );
}

LintFinding _stopped(LintRule rule, String fileName, Object error) {
  return LintFinding(
    fileName: fileName,
    line: 1,
    column: 1,
    ruleId: rule.id,
    message: 'The ${rule.id} check stopped on this file: $error',
    severity: LintSeverity.info,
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
