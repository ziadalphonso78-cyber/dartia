import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// The line that ends a block, with no `;` after it.
///
/// The check is deliberately narrow: it only speaks when the next line of code
/// closes the block, because that is the case where the missing semicolon is
/// certain. A guess about a line in the middle of an expression would be worse
/// than saying nothing.
class MissingSemicolonRule extends LintRule {
  const MissingSemicolonRule();

  @override
  String get id => 'missing-semicolon';

  @override
  String get description => 'A statement that ends a block with no ";" after it.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    final lines = file.maskedLines;
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      if (_endsWithSomething(trimmed)) continue;
      if (!_looksLikeStatement(trimmed)) continue;
      final next = _nextCodeLine(lines, i);
      if (next == null || !next.startsWith('}')) continue;
      findings.add(
        LintFinding(
          fileName: file.name,
          line: i + 1,
          column: lines[i].trimRight().length,
          ruleId: id,
          message:
              'This line has no ";" at the end, and the block closes right '
              'after it.',
          severity: LintSeverity.error,
        ),
      );
    }
    return findings;
  }

  static const List<String> _endings = <String>[
    ';',
    '{',
    '}',
    ',',
    '(',
    '[',
    ':',
    '=>',
    '\\',
    '.',
    '+',
    '-',
    '*',
    '/',
    '%',
    '&',
    '|',
    '?',
    '=',
    '<',
    '>',
    '!',
  ];

  bool _endsWithSomething(String trimmed) {
    for (final ending in _endings) {
      if (trimmed.endsWith(ending)) return true;
    }
    return false;
  }

  static final RegExp _statementStart = RegExp(
    r'^(?:print|return|throw|final|var|const|late|await|setState|break|'
    r'continue|assert|yield|rethrow)\b',
  );
  static final RegExp _assignment = RegExp(
    r'^[A-Za-z_$][\w$.\[\]]*\s*(?:[+\-*/%]?=)(?!=)',
  );
  static final RegExp _call = RegExp(r'^[A-Za-z_$][\w$.]*\s*\(');

  bool _looksLikeStatement(String trimmed) {
    return _statementStart.hasMatch(trimmed) ||
        _assignment.hasMatch(trimmed) ||
        _call.hasMatch(trimmed);
  }

  String? _nextCodeLine(List<String> lines, int from) {
    for (var i = from + 1; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      return trimmed;
    }
    return null;
  }
}
