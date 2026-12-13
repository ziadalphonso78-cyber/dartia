import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// A local variable that is given a value and then never read.
class UnusedVariableRule extends LintRule {
  const UnusedVariableRule();

  @override
  String get id => 'unused-variable';

  @override
  String get description => 'A local variable that is declared and never used.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (var i = 0; i < file.maskedLines.length; i++) {
      final line = file.maskedLines[i];
      for (final match in _declaration.allMatches(line)) {
        final name = match.group(1);
        if (name == null || name.isEmpty) continue;
        if (name.startsWith('_')) continue;
        final uses = RegExp(
          '\\b${RegExp.escape(name)}\\b',
        ).allMatches(file.masked).length;
        if (uses > 1) continue;
        findings.add(
          LintFinding(
            fileName: file.name,
            line: i + 1,
            column: match.start + 1,
            ruleId: id,
            message: 'The variable "$name" is given a value here and never '
                'used again.',
            severity: LintSeverity.warning,
          ),
        );
      }
    }
    return findings;
  }

  /// `final name =`, `var name =`, `const name =`, and the typed forms.
  static final RegExp _declaration = RegExp(
    r'\b(?:final|var|const|late)\s+(?:[A-Za-z_$][\w$<>?,]*\s+)?'
    r'([A-Za-z_$][\w$]*)\s*=(?!=)',
  );
}
