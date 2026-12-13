import 'package:dart_code_editor/lint/compiler_errors.dart';
import 'package:dart_code_editor/lint/lint_engine.dart';
import 'package:dart_code_editor/lint/lint_finding.dart';
import 'package:dart_code_editor/lint/lint_project.dart';
import 'package:dart_code_editor/lint/rules/circular_import.dart';
import 'package:dart_code_editor/lint/rules/import_outside_project.dart';
import 'package:dart_code_editor/lint/rules/missing_module.dart';
import 'package:dart_code_editor/lint/rules/part_links.dart';
import 'package:dart_code_editor/lint/rules/prefix_without_module.dart';
import 'package:flutter_test/flutter_test.dart';

LintProject projectOf(
  Map<String, String> files, {
  String entry = 'main.dart',
  Map<String, String> unreadable = const <String, String>{},
}) {
  return LintProject(
    entryName: entry,
    files: <String, LintFile>{
      for (final file in files.entries)
        file.key: LintFile(name: file.key, content: file.value),
    },
    unreadable: unreadable,
  );
}

List<LintFinding> findingsFrom(
  dynamic rule,
  Map<String, String> files, {
  String entry = 'main.dart',
  Map<String, String> unreadable = const <String, String>{},
}) {
  final project = projectOf(files, entry: entry, unreadable: unreadable);
  return rule.check(project.file(entry)!, project) as List<LintFinding>;
}

List<LintFinding> forRule(LintReport report, String ruleId) =>
    report.findings.where((finding) => finding.ruleId == ruleId).toList();

void main() {
  group('missing-module', () {
    const rule = MissingModuleRule();

    test('an import of a file the project does not have is an error', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
      });
      expect(findings, hasLength(1));
      expect(findings.single.severity, LintSeverity.error);
      expect(findings.single.blocksRun, isTrue);
      expect(findings.single.line, 1);
      expect(findings.single.message, contains('main.dart -> module.dart'));
    });

    test('says the whole path when the import is two files deep', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'lib/app.dart';\n\nvoid main() {}\n",
        'lib/app.dart': "import 'module.dart';\n",
      }, entry: 'main.dart');
      final deep = findingsFrom(rule, <String, String>{
        'main.dart': "import 'lib/app.dart';\n\nvoid main() {}\n",
        'lib/app.dart': "import 'module.dart';\n",
      }, entry: 'lib/app.dart');
      expect(findings, isEmpty);
      expect(deep.single.message, contains('lib/app.dart -> lib/module.dart'));
    });

    test('an export of a missing file is an error too', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "export 'missing.dart';\n\nvoid main() {}\n",
      });
      expect(findings.single.message, startsWith('Export of'));
      expect(findings.single.blocksRun, isTrue);
    });

    test('a prefix whose import is missing names the lines it is used on', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart':
            "import 'module.dart' as m;\n\nvoid main() {\n  print(m.greet());\n}\n",
      });
      expect(findings.single.message, contains('used on line 4'));
    });

    test('says nothing when the file is there', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        'module.dart': "String greet() => 'x';\n",
      });
      expect(findings, isEmpty);
    });

    test('says nothing about a dart: or package: import', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart':
            "import 'dart:async';\nimport 'package:path/path.dart';\n\nvoid main() {}\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('import-outside-project', () {
    const rule = ImportOutsideProjectRule();

    test('an import that climbs above the project folder is an error', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import '../outside.dart';\n\nvoid main() {}\n",
      });
      expect(findings, hasLength(1));
      expect(findings.single.blocksRun, isTrue);
      expect(findings.single.message, contains('outside the project'));
    });

    test('an import that only looks upwards is fine inside the project', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "import 'lib/app.dart';\n\nvoid main() {}\n",
        'lib/app.dart': "import '../util.dart';\n",
        'util.dart': 'String greet() => "x";\n',
      }, entry: 'lib/app.dart');
      expect(findings, isEmpty);
    });
  });

  group('circular-import', () {
    test('a loop of imports is a warning that does not stop a run', () {
      final project = projectOf(<String, String>{
        'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
        'a.dart': "import 'b.dart';\n",
        'b.dart': "import 'a.dart';\n",
      });
      final findings = const CircularImportRule().check(
        project.entry,
        project,
      );
      expect(findings, hasLength(1));
      expect(findings.single.severity, LintSeverity.warning);
      expect(findings.single.blocksRun, isFalse);
      expect(findings.single.message, contains('a.dart -> b.dart -> a.dart'));
    });

    test('the same loop found from either file is reported once', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': "import 'b.dart';\n",
          'b.dart': "import 'c.dart';\n",
          'c.dart': "import 'a.dart';\n",
        }),
      );
      expect(forRule(report, 'circular-import'), hasLength(1));
    });

    test('imports that do not loop are quiet', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': "import 'b.dart';\n",
          'b.dart': 'String greet() => "x";\n',
        }),
      );
      expect(forRule(report, 'circular-import'), isEmpty);
    });
  });

  group('part-links', () {
    const rule = PartLinksRule();

    test('a part that names a missing file is an error', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "part 'piece.dart';\n\nvoid main() {}\n",
      });
      expect(findings, hasLength(1));
      expect(findings.single.blocksRun, isTrue);
      expect(findings.single.message, contains('piece.dart'));
    });

    test('a part of that nothing includes is a warning', () {
      final findings = findingsFrom(rule, <String, String>{
        'piece.dart': "part of 'main.dart';\n\nString greet() => 'x';\n",
      }, entry: 'piece.dart');
      expect(findings, hasLength(1));
      expect(findings.single.severity, LintSeverity.warning);
      expect(findings.single.blocksRun, isFalse);
      expect(findings.single.isProjectLevel, isTrue);
    });

    test('a part that is included properly is quiet', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "part 'piece.dart';\n\nvoid main() {}\n",
        'piece.dart': "part of 'main.dart';\n\nString greet() => 'x';\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('prefix-without-module', () {
    const rule = PrefixWithoutModuleRule();

    test('a prefix used here and imported in another file is a warning', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart': "void main() {\n  print(m.greet());\n}\n",
        'other.dart': "import 'util.dart' as m;\n",
      });
      expect(findings, hasLength(1));
      expect(findings.single.severity, LintSeverity.warning);
      expect(findings.single.line, 2);
      expect(findings.single.message, contains('other.dart'));
    });

    test('a name the file declares itself is not a prefix', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart':
            "void main() {\n  final m = Helper();\n  print(m.greet());\n}\n",
        'other.dart': "import 'util.dart' as m;\n",
      });
      expect(findings, isEmpty);
    });

    test('a prefix this file imports is quiet', () {
      final findings = findingsFrom(rule, <String, String>{
        'main.dart':
            "import 'util.dart' as m;\n\nvoid main() {\n  print(m.greet());\n}\n",
        'util.dart': "String greet() => 'x';\n",
      });
      expect(findings, isEmpty);
    });
  });

  group('unreadable-module', () {
    test('a file that could not be read is an error with its reason', () {
      final report = lintProject(
        projectOf(
          <String, String>{
            'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
          },
          unreadable: <String, String>{
            'module.dart': 'module.dart is not UTF-8 text.',
          },
        ),
      );
      final findings = forRule(report, 'unreadable-module');
      expect(findings, hasLength(1));
      expect(findings.single.fileName, 'module.dart');
      expect(findings.single.blocksRun, isTrue);
      expect(findings.single.message, contains('not UTF-8'));
      expect(findings.single.message, contains('main.dart'));
      // Not also reported as a file that does not exist.
      expect(forRule(report, 'missing-module'), isEmpty);
    });
  });

  group('a run is stopped only by what Dart would refuse', () {
    test('a loop of imports does not stop a run', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': "import 'b.dart';\n",
          'b.dart': "import 'a.dart';\n",
        }),
      );
      expect(report.blocksRun, isFalse);
      expect(report.blocking, isEmpty);
    });

    test('a missing import stops a run', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        }),
      );
      expect(report.blocksRun, isTrue);
      expect(report.blocking.single.ruleId, 'missing-module');
    });

    test('a name declared in two files stops a run', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': 'String greet() => "x";\n',
          'main2.dart': 'String greet() => "y";\n',
        }),
      );
      final duplicates = forRule(report, 'duplicate-top-level-name');
      expect(duplicates, isNotEmpty);
      expect(duplicates.first.blocksRun, isTrue);
    });
  });

  group('the report groups findings the way the panel shows them', () {
    test('a finding with no line belongs to the project, not to a file', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': "import 'b.dart';\n",
          'b.dart': "import 'a.dart';\n",
        }),
      );
      expect(report.projectLevel, isNotEmpty);
      expect(report.byFile.containsKey('Project'), isFalse);
      expect(
        report.projectLevel.every((finding) => finding.isProjectLevel),
        isTrue,
      );
    });

    test('the count for the open file leaves the project findings out', () {
      final report = lintProject(
        projectOf(<String, String>{
          'main.dart': "import 'a.dart';\n\nvoid main() {}\n",
          'a.dart': "import 'b.dart';\n",
          'b.dart': "import 'a.dart';\n",
        }),
      );
      expect(report.countIn('main.dart'), lessThan(report.total));
    });
  });

  group('compiler findings', () {
    test('an error inside an imported file keeps that file and line', () {
      final findings = compilerFindings(
        'lib/util.dart:12:5: Error: Undefined name \'count\'.\n',
        entryName: 'main.dart',
      );
      expect(findings, hasLength(1));
      expect(findings.single.fileName, 'lib/util.dart');
      expect(findings.single.line, 12);
      expect(findings.single.column, 5);
      expect(findings.single.severity, LintSeverity.error);
      expect(findings.single.ruleId, 'compile-error');
      expect(findings.single.message, "Undefined name 'count'.");
      expect(findings.single.blocksRun, isFalse);
    });

    test('the source line under an error stays with it', () {
      final findings = compilerFindings(
        "main.dart:3:3: Error: Expected ';'.\n  print(x)\n  ^\n",
        entryName: 'main.dart',
      );
      expect(findings, hasLength(1));
      expect(findings.single.message, contains('print(x)'));
    });

    test('a line with no position is about the run, not about a line', () {
      final findings = compilerFindings(
        'Error: Compilation failed.\n',
        entryName: 'main.dart',
      );
      expect(findings.single.isProjectLevel, isTrue);
      expect(findings.single.fileName, 'main.dart');
    });

    test('a warning is kept as a warning', () {
      final findings = compilerFindings(
        'main.dart:1:1: Warning: Unused import.\n',
        entryName: 'main.dart',
      );
      expect(findings.single.severity, LintSeverity.warning);
    });

    test('nothing to parse is nothing to report', () {
      expect(compilerFindings('', entryName: 'main.dart'), isEmpty);
      expect(compilerFindings('   \n\n', entryName: 'main.dart'), isEmpty);
    });
  });
}
