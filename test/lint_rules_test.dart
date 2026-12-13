import 'package:dart_code_editor/lint/lint_engine.dart';
import 'package:dart_code_editor/lint/lint_finding.dart';
import 'package:dart_code_editor/lint/lint_project.dart';
import 'package:dart_code_editor/lint/lint_rule.dart';
import 'package:dart_code_editor/lint/rules.dart';
import 'package:dart_code_editor/lint/rules/duplicate_top_level_name.dart';
import 'package:dart_code_editor/lint/rules/missing_semicolon.dart';
import 'package:dart_code_editor/lint/rules/unbalanced_brackets.dart';
import 'package:dart_code_editor/lint/rules/missing_module.dart';
import 'package:dart_code_editor/lint/rules/unused_import.dart';
import 'package:dart_code_editor/lint/rules/unused_variable.dart';
import 'package:flutter_test/flutter_test.dart';

LintProject projectOf(Map<String, String> files, {required String entry}) {
  return LintProject(
    entryName: entry,
    files: <String, LintFile>{
      for (final file in files.entries)
        file.key: LintFile(name: file.key, content: file.value),
    },
  );
}

List<LintFinding> findingsFrom(
  LintRule rule,
  Map<String, String> files, {
  String entry = 'main.dart',
}) {
  return rule.check(
    LintFile(name: entry, content: files[entry]!),
    projectOf(files, entry: entry),
  );
}

void main() {
  group('unbalanced-brackets', () {
    const rule = UnbalancedBracketsRule();

    test('says nothing about balanced code, even with braces in a string', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "void main() {\n  print('}');\n}\n",
      });
      expect(findings, isEmpty);
    });

    test('finds a brace that is never closed', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "void main() {\n  print('x');\n",
      });
      expect(findings.length, 1);
      expect(findings.single.line, 1);
      expect(findings.single.message.contains('never closed'), isTrue);
      expect(findings.single.severity, LintSeverity.error);
    });
  });

  group('missing-semicolon', () {
    const rule = MissingSemicolonRule();

    test('finds the last statement of a block with no semicolon', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "void main() {\n  print('x')\n}\n",
      });
      expect(findings.length, 1);
      expect(findings.single.line, 2);
      expect(findings.single.ruleId, 'missing-semicolon');
    });

    test('says nothing when the semicolon is there', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "void main() {\n  print('x');\n}\n",
      });
      expect(findings, isEmpty);
    });

    test('says nothing about a control-flow header', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart':
            "void main() {\n  if (true) {\n    print('x');\n  }\n}\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('unused-variable', () {
    const rule = UnusedVariableRule();

    test('finds a local that is never read', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': 'void main() {\n  final count = 1;\n}\n',
      });
      expect(findings.length, 1);
      expect(findings.single.message.contains('count'), isTrue);
      expect(findings.single.line, 2);
      expect(findings.single.severity, LintSeverity.warning);
    });

    test('says nothing when the local is used', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': 'void main() {\n  final count = 1;\n  print(count);\n}\n',
      });
      expect(findings, isEmpty);
    });
  });

  group('missing-module', () {
    const rule = MissingModuleRule();

    test('finds an import of a file that is not in the project', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
      });
      expect(findings.length, 1);
      expect(findings.single.line, 1);
      expect(findings.single.message.contains('module.dart'), isTrue);
      expect(findings.single.blocksRun, isTrue);
      expect(findings.single.message.contains('main.dart -> module.dart'), isTrue);
    });

    test('says nothing when the file is there', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        'module.dart': "String greet() => 'x';\n",
      });
      expect(findings, isEmpty);
    });

    test('says nothing about a dart: import', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'dart:async';\n\nvoid main() {}\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('unused-import', () {
    const rule = UnusedImportRule();

    test('finds an import whose names the file never uses', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        'module.dart': "String greet() => 'x';\n",
      });
      expect(findings.length, 1);
      expect(findings.single.severity, LintSeverity.info);
    });

    test('says nothing when a name from the file is used', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {\n"
            '  print(greet());\n}\n',
        'module.dart': "String greet() => 'x';\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('duplicate-top-level-name', () {
    const rule = DuplicateTopLevelNameRule();

    test('finds a name declared in two files', () {
      final files = <String, String>{
        'main.dart': "import 'module.dart';\n\nString helper() => 'a';\n"
            '\nvoid main() {}\n',
        'module.dart': "String helper() => 'b';\n",
      };
      final findings = rule.check(
        LintFile(name: 'main.dart', content: files['main.dart']!),
        projectOf(files, entry: 'main.dart'),
      );
      expect(findings.length, 1);
      expect(findings.single.message.contains('helper'), isTrue);
      expect(findings.single.message.contains('module.dart'), isTrue);
      expect(findings.single.severity, LintSeverity.error);
    });
  });

  group('the engine', () {
    test('runs every registered rule over every file', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {\n"
              "  print('x')\n}\n",
          'module.dart': "String greet() => 'x';\n",
        }, entry: 'main.dart'),
      );
      expect(report.ruleCount, lintRules.length);
      expect(report.fileCount, 2);
      expect(report.errorCount, greaterThan(0));
      expect(report.isEmpty, isFalse);
      expect(report.forFile('main.dart'), isNotEmpty);
    });

    test('puts the worst finding first', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {\n"
              "  final unused = 1;\n  print('x')\n}\n",
          'module.dart': "String greet() => 'x';\n",
        }, entry: 'main.dart'),
      );
      expect(report.findings.first.severity, LintSeverity.error);
    });

    test('a rule that throws is reported, and the others still run', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "void main() {\n  print('x')\n}\n",
        }, entry: 'main.dart'),
        rules: const <LintRule>[_ExplodingRule(), MissingSemicolonRule()],
      );
      expect(
        report.findings.any((finding) => finding.ruleId == 'exploding'),
        isTrue,
      );
      expect(
        report.findings.any((finding) => finding.ruleId == 'missing-semicolon'),
        isTrue,
      );
    });
  });
}

/// A rule that cannot read the file, to prove one bad check does not stop the
/// rest.
class _ExplodingRule extends LintRule {
  const _ExplodingRule();

  @override
  String get id => 'exploding';

  @override
  String get description => 'Always throws.';

  @override
  List<LintFinding> check(LintFile file, LintProject project) {
    throw StateError('boom');
  }
}
