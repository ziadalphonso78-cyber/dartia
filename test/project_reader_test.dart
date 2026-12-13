import 'dart:io';

import 'package:dart_code_editor/services/project_bundler.dart';
import 'package:dart_code_editor/services/project_reader.dart';
import 'package:dart_code_editor/services/project_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('dartia_project');
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  Future<void> write(String path, String content) async {
    final file = File(p.join(root.path, path));
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Future<void> writeBytes(String path, List<int> bytes) async {
    final file = File(p.join(root.path, path));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
  }

  group('FileProjectReader', () {
    test('reads a file by its path inside the folder', () async {
      await write('lib/util.dart', 'const util = 1;\n');
      final reader = FileProjectReader(root: root.path);
      expect(await reader.read('lib/util.dart'), 'const util = 1;\n');
    });

    test('answers null for a file that is not there', () async {
      final reader = FileProjectReader(root: root.path);
      expect(await reader.read('nothing.dart'), isNull);
    });

    test('stops on a file bigger than the per-file limit', () async {
      await write('big.dart', 'x' * 4096);
      final files = FileProjectReader(root: root.path);
      final reader = LimitedReader(
        read: files.read,
        limits: const ProjectLimits(maxFileBytes: 1024),
      );
      expect(
        () => reader.call('big.dart'),
        throwsA(
          isA<ProjectReadStop>().having(
            (stop) => stop.message,
            'message',
            contains('big.dart'),
          ),
        ),
      );
    });

    test('stops when the project has more files than it carries', () async {
      await write('a.dart', 'a\n');
      final files = FileProjectReader(root: root.path);
      final reader = LimitedReader(
        read: files.read,
        limits: const ProjectLimits(maxFiles: 2),
        entryContent: 'entry\n',
      );
      expect(await reader.call('a.dart'), 'a\n');
      expect(
        () => reader.call('a.dart'),
        throwsA(isA<ProjectReadStop>()),
        reason: 'the entry and one file already fill the two slots',
      );
    });

    test('stops when the whole project is over the total limit', () async {
      await write('a.dart', 'x' * 800);
      final files = FileProjectReader(root: root.path);
      final reader = LimitedReader(
        read: files.read,
        limits: const ProjectLimits(maxTotalBytes: 1000),
        entryContent: 'y' * 400,
      );
      expect(() => reader.call('a.dart'), throwsA(isA<ProjectReadStop>()));
    });

    test('stops on a file that is not UTF-8 text', () async {
      await writeBytes('binary.dart', <int>[0xff, 0xfe, 0x00, 0x01]);
      final reader = FileProjectReader(root: root.path);
      expect(() => reader.read('binary.dart'), throwsA(isA<ProjectReadStop>()));
    });
  });

  group('a project read from a folder', () {
    test('follows imports through sub-folders', () async {
      await write('bin/main.dart', "import '../lib/util.dart';\n\nvoid main() {}\n");
      await write('lib/util.dart', "import 'src/deep.dart';\n\nString util() => deep;\n");
      await write('lib/src/deep.dart', "const deep = 'x';\n");

      final reader = FileProjectReader(root: root.path);
      final entry = await File(p.join(root.path, 'bin/main.dart')).readAsString();
      final project = await loadProject(
        entryName: 'bin/main.dart',
        entryContent: entry,
        readFile: reader.read,
      );

      expect(project.files.keys, <String>[
        'bin/main.dart',
        'lib/util.dart',
        'lib/src/deep.dart',
      ]);
      expect(project.missing, isEmpty);
      expect(project.problems, isEmpty);

      final bundle = bundleProject(project);
      expect(bundle.isBlocked, isFalse);
      expect(bundle.fileCount, 3);
      expect(bundle.code.contains("const deep = 'x';"), isTrue);
    });

    test('an import of a file that is not there is a problem, not a guess',
        () async {
      await write('main.dart', "import 'module.dart';\n\nvoid main() {}\n");
      final reader = FileProjectReader(root: root.path);
      final project = await loadProject(
        entryName: 'main.dart',
        entryContent: "import 'module.dart';\n\nvoid main() {}\n",
        readFile: reader.read,
      );
      expect(project.missing, <String>['module.dart']);

      final bundle = bundleProject(project);
      expect(bundle.isBlocked, isTrue);
      expect(
        bundle.problems.any(
          (problem) => problem.kind == BundleProblemKind.missingFile,
        ),
        isTrue,
      );
    });

    test('a project past its limits blocks the run with the reason', () async {
      await write('main.dart', "import 'big.dart';\n\nvoid main() {}\n");
      await write('big.dart', 'x' * 5000);
      final files = FileProjectReader(root: root.path);
      final reader = LimitedReader(
        read: files.read,
        limits: const ProjectLimits(maxFileBytes: 1000),
      );
      final project = await loadProject(
        entryName: 'main.dart',
        entryContent: "import 'big.dart';\n\nvoid main() {}\n",
        readFile: reader.call,
      );
      expect(project.problems, hasLength(1));

      final bundle = bundleProject(project);
      expect(bundle.isBlocked, isTrue);
      expect(
        bundle.problems.firstWhere(
          (problem) => problem.kind == BundleProblemKind.readProblem,
        ).message,
        contains('big.dart'),
      );
    });
  });

  group('TreeProjectReader', () {
    test('reads by document id under the granted folder', () async {
      final documents = <String, String>{
        'primary:proj/lib/util.dart': 'const util = 1;\n',
      };
      final reader = TreeProjectReader(
        rootDocumentId: 'primary:proj',
        readDocument: (id) async => documents[id],
      );
      expect(await reader.read('lib/util.dart'), 'const util = 1;\n');
      expect(await reader.read('lib/gone.dart'), isNull);
    });

    test('stops on a document bigger than the per-file limit', () async {
      final tree = TreeProjectReader(
        rootDocumentId: 'primary:proj',
        readDocument: (id) async => 'x' * 4096,
      );
      final reader = LimitedReader(
        read: tree.read,
        limits: const ProjectLimits(maxFileBytes: 1024),
      );
      expect(() => reader.call('big.dart'), throwsA(isA<ProjectReadStop>()));
    });
  });

  group('project paths', () {
    test('normalize and resolve', () {
      expect(normalizeProjectPath('./lib//util.dart'), 'lib/util.dart');
      expect(directoryOfProjectPath('lib/src/deep.dart'), 'lib/src');
      expect(directoryOfProjectPath('main.dart'), '');
      expect(resolveImportPath('bin/main.dart', '../lib/util.dart'),
          'lib/util.dart');
      expect(resolveImportPath('main.dart', '../out.dart'), '');
      expect(resolveImportPath('main.dart', 'dart:io'), '');
    });
  });
}
