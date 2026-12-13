import 'package:dart_code_editor/services/project_bundler.dart';
import 'package:dart_code_editor/services/project_source.dart';
import 'package:flutter_test/flutter_test.dart';

ProjectSource projectOf(Map<String, String> files, {required String entry}) {
  return ProjectSource(
    entryName: entry,
    files: <String, ProjectFile>{
      for (final file in files.entries)
        file.key: ProjectFile(path: file.key, content: file.value),
    },
  );
}

String blocking(BundleResult result) => result.problems
    .where((problem) => problem.blocksRun)
    .map((problem) => '${problem.where}: ${problem.message}')
    .join('\n');

void main() {
  group('one file out of a project', () {
    test('a file that imports another one is merged, dependencies first', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart';

void main() {
  print(greet('Hello, World!'));
}
''',
          'module.dart': r'''String greet(String name) {
  return 'Hello, $name';
}
''',
        }, entry: 'main.dart'),
      );

      expect(blocking(result), isEmpty);
      expect(result.files, <String>['module.dart', 'main.dart']);
      expect(result.code.contains("import 'module.dart'"), isFalse);
      expect(result.code.contains('String greet'), isTrue);
      expect(result.code.contains('void main'), isTrue);
      expect(result.isBlocked, isFalse);
    });

    test('a single file is sent byte for byte as it is', () {
      const source = "void main() {\n  print('one file');\n}\n";
      final result = bundleProject(
        projectOf(<String, String>{'main.dart': source}, entry: 'main.dart'),
      );
      expect(blocking(result), isEmpty);
      expect(result.fileCount, 1);
      expect(result.code, source);
      expect(result.code.contains('Bundled by Dartia'), isFalse);
    });

    test('a dart: import is hoisted once, however many files use it', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'dart:async';
import 'module.dart';

void main() {
  greet();
}
''',
          'module.dart': r'''import 'dart:async';

String greet() => 'hi';
''',
        }, entry: 'main.dart'),
      );
      expect(blocking(result), isEmpty);
      expect("import 'dart:async';".allMatches(result.code).length, 1);
    });
  });

  group('an import with a prefix', () {
    test('m.greet() becomes greet() when the name is only in that file', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart' as m;

void main() {
  print(m.greet('Hello, World!'));
}
''',
          'module.dart': r'''String greet(String name) {
  return 'Hello, $name';
}
''',
        }, entry: 'main.dart'),
      );

      expect(blocking(result), isEmpty);
      expect(result.isBlocked, isFalse);
      expect(result.code.contains('m.greet'), isFalse);
      expect(result.code.contains("greet('Hello, World!')"), isTrue);
      expect(result.code.contains("as m"), isFalse);
    });

    test('a prefixed name that the target does not declare is reported', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart' as m;

void main() {
  print(m.missing());
}
''',
          'module.dart': r'''String greet(String name) => 'Hello, $name';
''',
        }, entry: 'main.dart'),
      );

      expect(result.isBlocked, isTrue);
      final problem = result.problems.firstWhere(
        (problem) => problem.kind == BundleProblemKind.unresolvedPrefix,
      );
      expect(problem.fileName, 'main.dart');
      expect(problem.line, 4);
      expect(problem.message.contains('missing'), isTrue);
      expect(problem.message.contains('module.dart'), isTrue);
      // The use is left alone rather than rewritten to a name that is not there.
      expect(result.code.contains('m.missing'), isTrue);
    });

    test('a prefixed name declared in two files is reported, not guessed', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'a.dart' as x;
import 'b.dart';

void main() {
  print(x.helper());
}
''',
          'a.dart': r'''String helper() => 'from a';
''',
          'b.dart': r'''String helper() => 'from b';
''',
        }, entry: 'main.dart'),
      );

      expect(result.isBlocked, isTrue);
      final problem = result.problems.firstWhere(
        (problem) => problem.kind == BundleProblemKind.ambiguousPrefix,
      );
      expect(problem.fileName, 'main.dart');
      expect(problem.message.contains('a.dart'), isTrue);
      expect(problem.message.contains('b.dart'), isTrue);
    });

    test('a prefixed name the file declares itself is reported', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart' as m;

String greet(String name) => 'local';

void main() {
  print(m.greet('x'));
}
''',
          'module.dart': r'''String greet(String name) => 'Hello, $name';
''',
        }, entry: 'main.dart'),
      );

      expect(result.isBlocked, isTrue);
      expect(
        result.problems.any(
          (problem) => problem.kind == BundleProblemKind.ambiguousPrefix,
        ),
        isTrue,
      );
    });
  });

  group('parts', () {
    test('a part is inlined where its directive sits', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''part 'part.dart';

void main() {
  print(helper());
}
''',
          'part.dart': r'''part of 'main.dart';

String helper() => 'from the part';
''',
        }, entry: 'main.dart'),
      );

      expect(blocking(result), isEmpty);
      expect(result.code.contains("part of 'main.dart'"), isFalse);
      expect(result.code.contains("String helper() => 'from the part'"), isTrue);
      expect(result.files, containsAll(<String>['main.dart', 'part.dart']));
    });
  });

  group('what stops a run', () {
    test('an import of a file the project does not have', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        }, entry: 'main.dart'),
      );
      expect(result.isBlocked, isTrue);
      final problem = result.problems.firstWhere(
        (problem) => problem.kind == BundleProblemKind.missingFile,
      );
      expect(problem.fileName, 'main.dart');
      expect(problem.line, 1);
      expect(problem.message.contains('module.dart'), isTrue);
    });

    test('a package import, because the service has no packages', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': "import 'package:http/http.dart' as http;\n\n"
              'void main() {}\n',
        }, entry: 'main.dart'),
      );
      expect(result.isBlocked, isTrue);
      expect(
        result.problems.any(
          (problem) => problem.kind == BundleProblemKind.packageImport,
        ),
        isTrue,
      );
      // The import is kept in the sent text, so the compiler names it too.
      expect(result.code.contains("import 'package:http/http.dart'"), isTrue);
      // A prefix on a package import is not rewritten: the import stays.
      expect(
        result.problems.any(
          (problem) => problem.kind == BundleProblemKind.unresolvedPrefix,
        ),
        isFalse,
      );
    });

    test('the same top-level name in two files', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart';

String helper() => 'from main';

void main() {
  print(helper());
}
''',
          'module.dart': r'''String helper() => 'from module';
''',
        }, entry: 'main.dart'),
      );
      expect(result.isBlocked, isTrue);
      final problem = result.problems.firstWhere(
        (problem) => problem.kind == BundleProblemKind.collision,
      );
      expect(problem.message.contains('helper'), isTrue);
      expect(problem.message.contains('module.dart'), isTrue);
    });

    test('a project with no main', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': 'class A {}\n',
        }, entry: 'main.dart'),
      );
      expect(result.isBlocked, isTrue);
      expect(
        result.problems.any((problem) => problem.kind == BundleProblemKind.noMain),
        isTrue,
      );
    });
  });

  group('line numbers', () {
    test('a line of the sent code knows the file and line it came from', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart';

void main() {
  print(greet('x'));
}
''',
          'module.dart': r'''String greet(String name) {
  return 'Hello, $name';
}
''',
        }, entry: 'main.dart'),
      );

      final lines = result.code.split('\n');
      final index = lines.indexWhere(
        (line) => line.contains('String greet'),
      );
      expect(index, greaterThan(0));
      final origin = result.sourceOfLine(index + 1);
      expect(origin, isNotNull);
      expect(origin!.fileName, 'module.dart');
      expect(origin.line, 1);
    });

    test('a compiler error is rewritten to the file the line came from', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': r'''import 'module.dart';

void main() {
  print(greet('x'));
}
''',
          'module.dart': r'''String greet(String name) {
  return 'Hello, $name';
}
''',
        }, entry: 'main.dart'),
      );

      final lines = result.code.split('\n');
      final index = lines.indexWhere((line) => line.contains('String greet'));
      final mapped = result.mapCompilerError(
        'code.dart:${index + 1}:3: Error: something is wrong',
      );
      expect(mapped, 'module.dart:1:3: Error: something is wrong');
    });

    test('a line the bundler wrote itself is left as it was', () {
      final result = bundleProject(
        projectOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
          'module.dart': "String greet() => 'x';\n",
        }, entry: 'main.dart'),
      );
      // Line 1 of the sent text is the bundler's own comment, which belongs to
      // no file, so it is reported as it came.
      final mapped = result.mapCompilerError('code.dart:1:1: Error: x');
      expect(mapped, 'code.dart:1:1: Error: x');
    });
  });

  group('loadProject', () {
    test('a project is the entry and what it reaches, nothing else', () async {
      final files = <String, String>{
        'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
        'module.dart': "import 'helper.dart';\n\nString greet() => 'x';\n",
        'helper.dart': "String helper() => 'y';\n",
        'unused.dart': 'void other() {}\n',
      };
      final project = await loadProject(
        entryName: 'main.dart',
        entryContent: files['main.dart']!,
        readFile: (name) async => files[name],
      );
      expect(project.files.keys, <String>[
        'main.dart',
        'module.dart',
        'helper.dart',
      ]);
      expect(project.files.containsKey('unused.dart'), isFalse);
    });

    test('an import of a file that is not there is simply absent', () async {
      final project = await loadProject(
        entryName: 'main.dart',
        entryContent: "import 'gone.dart';\n\nvoid main() {}\n",
        readFile: (name) async => null,
      );
      expect(project.files.length, 1);
    });

    test('a sub-folder path is resolved against the file that wrote it', () {
      expect(resolveImportPath('main.dart', 'lib/util.dart'), 'lib/util.dart');
      expect(resolveImportPath('lib/main.dart', 'util.dart'), 'lib/util.dart');
      expect(resolveImportPath('lib/main.dart', '../shared/util.dart'),
          'shared/util.dart');
      expect(resolveImportPath('lib/src/main.dart', '../util.dart'),
          'lib/util.dart');
      expect(resolveImportPath('main.dart', './util.dart'), 'util.dart');
      // Nothing that is not a file in the project.
      expect(resolveImportPath('main.dart', 'dart:io'), '');
      expect(resolveImportPath('main.dart', 'package:http/http.dart'), '');
      expect(resolveImportPath('main.dart', '../outside.dart'), '');
      expect(resolveImportPath('main.dart', '/etc/x.dart'), '');
      expect(resolveImportPath('main.dart', 'notes.txt'), '');
    });

    test('a project with folders is followed through them', () async {
      final files = <String, String>{
        'bin/main.dart': "import '../lib/util.dart';\n\nvoid main() {}\n",
        'lib/util.dart': "import 'src/deep.dart';\n\nString util() => deep;\n",
        'lib/src/deep.dart': "const deep = 'x';\n",
        'lib/unused.dart': 'void nothing() {}\n',
      };
      final project = await loadProject(
        entryName: 'bin/main.dart',
        entryContent: files['bin/main.dart']!,
        readFile: (path) async => files[path],
      );
      expect(project.files.keys, <String>[
        'bin/main.dart',
        'lib/util.dart',
        'lib/src/deep.dart',
      ]);
      expect(project.missing, isEmpty);
    });

    test('an import the project does not have is recorded as missing', () async {
      final project = await loadProject(
        entryName: 'main.dart',
        entryContent: "import 'module.dart';\n\nvoid main() {}\n",
        readFile: (path) async => null,
      );
      expect(project.files.length, 1);
      expect(project.missing, <String>['module.dart']);
    });
  });
}
