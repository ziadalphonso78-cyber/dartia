import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// Files that import each other in a loop, such as a -> b -> a.
///
/// Dart allows this, and a run merges the files into one library where a loop
/// has no effect, so it does not stop a run. It is reported because a loop like
/// this is hard to read and easy to break by accident.
class CircularImportRule extends LintRule {
  const CircularImportRule();

  @override
  String get id => 'circular-import';

  @override
  String get description => 'Files that import each other in a loop.';

  @override
  bool get projectWide => true;

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final cycle in project.graph.cycles) {
      findings.add(
        LintFinding(
          fileName: cycle.chain.first,
          line: 0,
          column: 1,
          ruleId: id,
          message:
              'These files import each other in a loop: ${cycle.text}. Dart '
              'allows it and a run still works, but a loop makes the code hard '
              'to follow; break it when you can.',
          severity: LintSeverity.warning,
        ),
      );
    }
    return findings;
  }
}
