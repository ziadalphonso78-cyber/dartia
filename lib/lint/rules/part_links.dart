import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';
import '../module_graph.dart';

/// A `part` that points nowhere, and a file that says `part of` without any
/// library including it.
///
/// A part that names a missing file is an error: Dart refuses a library whose
/// part is not there, and a run cannot include code it cannot read. A file that
/// says `part of` while no file in the project includes it is a warning: the
/// project still compiles, but that file's code never runs, which is almost
/// never what the user meant.
class PartLinksRule extends LintRule {
  const PartLinksRule();

  @override
  String get id => 'part-links';

  @override
  String get description =>
      'A part that points at a missing file, or a part of that nothing includes.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final graph = project.graph;
    final findings = <LintFinding>[];

    for (final edge in graph.of(file.name)) {
      if (!edge.isPart) continue;
      if (edge.gap == null) continue;
      final reason = edge.gap == ModuleGap.outsideProject
          ? 'it points outside the project folder'
          : 'the project has no file named "${edge.target}"';
      findings.add(
        LintFinding(
          fileName: file.name,
          line: edge.line,
          column: 1,
          ruleId: id,
          message:
              'Part of "${edge.uri}": $reason, so the part cannot be included '
              'in a run. Path: ${graph.pathFor(edge)}.',
          severity: LintSeverity.error,
          blocksRun: true,
        ),
      );
    }

    if (graph.partOf.containsKey(file.name) &&
        !graph.declaredParts.contains(file.name)) {
      final named = graph.partOf[file.name] ?? '';
      findings.add(
        LintFinding(
          fileName: file.name,
          line: 0,
          column: 1,
          ruleId: id,
          message:
              'This file says ${named.isEmpty ? 'part of a library' : 'part of "$named"'}'
              ', but no file in this project has a part directive for it, so '
              'its code is never included in a run.',
          severity: LintSeverity.warning,
        ),
      );
    }
    return findings;
  }
}
