import '../../services/dart_source_scan.dart';
import '../../services/project_source.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// An import of a file this project does not have.
///
/// Without this the user finds out at run time, from a compiler that says the
/// name it could not find rather than the import that was wrong.
class UnresolvedImportRule extends LintRule {
  const UnresolvedImportRule();

  @override
  String get id => 'unresolved-import';

  @override
  String get description => 'An import that names a file the project does not have.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final directive in file.directives) {
      if (directive.kind == DartDirectiveKind.partOf) continue;
      if (directive.kind == DartDirectiveKind.library) continue;
      if (!directive.isLocal) continue;
      final name = projectFileNameFor(directive.uri);
      final String message;
      if (name.isEmpty) {
        message =
            '"${directive.uri}" names a path with a folder in it. Dartia keeps '
            'its files in one folder, so an import can only name a file next '
            'to it.';
      } else if (!project.files.containsKey(name)) {
        message =
            'There is no file named $name in this project, so nothing can come '
            'from it.';
      } else {
        continue;
      }
      findings.add(
        LintFinding(
          fileName: file.name,
          line: directive.line + 1,
          column: 1,
          ruleId: id,
          message: message,
          severity: LintSeverity.error,
        ),
      );
    }
    return findings;
  }
}
