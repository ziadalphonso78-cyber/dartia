import 'lint_finding.dart';
import 'lint_project.dart';

/// One check.
///
/// A rule reads a file and the project it belongs to and returns what it found.
/// It does not write anything, does not touch Flutter and does not reach the
/// network, so a rule is a plain function of its input: it can be tested on its
/// own, and a rule that throws cannot take the editor down with it.
///
/// Adding a rule is one new file in `lint/rules/` and one line in `rules.dart`.
/// Nothing else has to change.
abstract class LintRule {
  const LintRule();

  /// Stable id, shown next to each finding.
  String get id;

  /// One line saying what this rule looks for.
  String get description;

  /// True when the rule answers a question about the project as a whole, such
  /// as which files import each other in a loop. It then runs once instead of
  /// once per file, and [check] is given the entry file.
  bool get projectWide => false;

  /// Every finding this rule has for [file], which may look at [project] to
  /// compare against the other files.
  List<LintFinding> check(LintFile file, LintProject project);
}
