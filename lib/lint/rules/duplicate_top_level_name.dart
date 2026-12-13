import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// The same top-level name in two files of one project.
///
/// A run merges the files into one library, where a name can only be declared
/// once, so this is an error even though each file is fine on its own.
class DuplicateTopLevelNameRule extends LintRule {
  const DuplicateTopLevelNameRule();

  @override
  String get id => 'duplicate-top-level-name';

  @override
  String get description => 'A name declared in more than one file of the project.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final declaration in file.declarations.entries) {
      final also = project
          .others(file.name)
          .where((other) => other.declarations.containsKey(declaration.key))
          .map((other) => other.name)
          .toList();
      if (also.isEmpty) continue;
      findings.add(
        LintFinding(
          fileName: file.name,
          line: declaration.value + 1,
          column: 1,
          ruleId: id,
          message:
              '"${declaration.key}" is also declared in ${also.join(', ')}. A '
              'run merges the files into one library, where a name can only be '
              'declared once; rename one of them.',
          severity: LintSeverity.error,
          blocksRun: true,
        ),
      );
    }
    return findings;
  }
}
