import '../../services/dart_source_scan.dart';
import '../lint_finding.dart';
import '../lint_project.dart';
import '../lint_rule.dart';
import '../module_graph.dart';

/// A name used as a prefix, as in `m.greet()`, in a file that imports nothing
/// as `m`.
///
/// The project uses `m` as a module prefix somewhere, so this is very likely
/// the same module not imported here, and Dart would say the name is undefined.
/// It is reported as a warning rather than an error because this is a reading
/// of the text and not a parse: a local variable can share the name, and the
/// compiler reports the real problem on a run anyway.
class PrefixWithoutModuleRule extends LintRule {
  const PrefixWithoutModuleRule();

  @override
  String get id => 'prefix-without-module';

  @override
  String get description =>
      'A name used as a module prefix that this file does not import.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    final graph = project.graph;
    final own = <String>{
      for (final edge in graph.of(file.name))
        if (edge.prefix != null && edge.kind == DartDirectiveKind.import)
          edge.prefix!,
    };
    final findings = <LintFinding>[];
    for (final name in prefixCandidates(file)) {
      if (own.contains(name)) continue;
      final elsewhere = graph.prefixes[name];
      if (elsewhere == null) continue;
      if (declaresName(file, name)) continue;
      final lines = prefixUseLines(file, name);
      if (lines.isEmpty) continue;
      final from = elsewhere.where((other) => other != file.name).toList();
      findings.add(
        LintFinding(
          fileName: file.name,
          line: lines.first,
          column: 1,
          ruleId: id,
          message:
              '"$name" is used as a prefix on line ${lines.join(', ')}, but '
              'this file imports nothing as $name, so $name.<name> names '
              'nothing here.'
              '${from.isEmpty ? '' : ' ${from.join(', ')} imports with "as $name".'}',
          severity: LintSeverity.warning,
        ),
      );
    }
    return findings;
  }
}
