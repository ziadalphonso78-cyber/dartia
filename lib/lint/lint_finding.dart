/// How much a finding matters.
enum LintSeverity { error, warning, info }

/// One thing a rule found in one place in one file.
class LintFinding {
  const LintFinding({
    required this.fileName,
    required this.line,
    required this.column,
    required this.ruleId,
    required this.message,
    required this.severity,
  });

  final String fileName;

  /// One-based line.
  final int line;

  /// One-based column.
  final int column;

  /// The id of the rule that found it, so a finding can be traced back.
  final String ruleId;

  /// What is wrong, in words the user can act on.
  final String message;

  final LintSeverity severity;

  String get where => '$fileName:$line';
}
