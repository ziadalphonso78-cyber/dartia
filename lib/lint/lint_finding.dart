/// How much a finding matters.
enum LintSeverity { error, warning, info }

/// One thing a rule found, in one place in one file or about the project as a
/// whole.
class LintFinding {
  const LintFinding({
    required this.fileName,
    required this.line,
    required this.column,
    required this.ruleId,
    required this.message,
    required this.severity,
    this.blocksRun = false,
  });

  /// The file the finding is about, by its path inside the project.
  final String fileName;

  /// One-based line, or 0 when the finding is about the file or the project as
  /// a whole and there is no single line to point at.
  final int line;

  /// One-based column.
  final int column;

  /// The id of the rule that found it, so a finding can be traced back.
  final String ruleId;

  /// What is wrong, in words the user can act on. A finding that comes from the
  /// way one file reaches another says the whole path, e.g.
  /// `main.dart -> lib/app.dart -> module.dart`.
  final String message;

  final LintSeverity severity;

  /// True when a run cannot be sent until this is fixed.
  final bool blocksRun;

  /// True when there is no single line to point at.
  bool get isProjectLevel => line <= 0;

  String get where => line > 0 ? '$fileName:$line' : fileName;
}
