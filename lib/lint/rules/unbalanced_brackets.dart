import '../../services/dart_source_scan.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

const String _openers = '{[(';
const String _closers = '}])';

/// A bracket with no partner, which the compiler will refuse.
class UnbalancedBracketsRule extends LintRule {
  const UnbalancedBracketsRule();

  @override
  String get id => 'unbalanced-brackets';

  @override
  String get description => 'A bracket with no partner.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    final stack = <int>[];
    for (final offset in codeBracketOffsets(file.content)) {
      final ch = file.content[offset];
      if (_openers.contains(ch)) {
        stack.add(offset);
        continue;
      }
      if (stack.isEmpty) {
        findings.add(
          _finding(
            file,
            offset,
            'There is a "$ch" here with no bracket opening before it.',
          ),
        );
        continue;
      }
      final open = stack.removeLast();
      final openCh = file.content[open];
      final expected = _closers[_openers.indexOf(openCh)];
      if (ch != expected) {
        findings.add(
          _finding(
            file,
            offset,
            'The "$openCh" on line ${lineOfOffset(file.content, open) + 1} is '
            'closed with "$ch"; it needs "$expected".',
          ),
        );
      }
    }
    for (final open in stack) {
      findings.add(
        _finding(file, open, '"${file.content[open]}" is never closed.'),
      );
    }
    return findings;
  }

  LintFinding _finding(LintFile file, int offset, String message) {
    return LintFinding(
      fileName: file.name,
      line: lineOfOffset(file.content, offset) + 1,
      column: columnOfOffset(file.content, offset) + 1,
      ruleId: id,
      message: message,
      severity: LintSeverity.error,
    );
  }
}
