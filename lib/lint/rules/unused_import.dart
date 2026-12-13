import '../../services/dart_source_scan.dart';
import '../../services/project_source.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';

/// An import of a file none of whose names this file uses.
class UnusedImportRule extends LintRule {
  const UnusedImportRule();

  @override
  String get id => 'unused-import';

  @override
  String get description => 'An import of a file this file never uses.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final findings = <LintFinding>[];
    for (final directive in file.directives) {
      if (directive.kind != DartDirectiveKind.import) continue;
      if (!directive.isLocal) continue;
      final name = resolveImportPath(file.name, directive.uri);
      if (name.isEmpty) continue;
      final target = project.file(name);
      if (target == null) continue;
      final shared = target.declarations.keys
          .where((declared) => !declared.startsWith('_'))
          .toList();
      if (shared.isEmpty) continue;
      final used = shared.any(
        (declared) => RegExp(
          '\\b${RegExp.escape(declared)}\\b',
        ).hasMatch(file.masked),
      );
      if (used) continue;
      findings.add(
        LintFinding(
          fileName: file.name,
          line: directive.line + 1,
          column: 1,
          ruleId: id,
          message: 'Nothing from $name is used in this file.',
          severity: LintSeverity.info,
        ),
      );
    }
    return findings;
  }
}
