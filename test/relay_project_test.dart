import 'package:dart_code_editor/services/project_source.dart';
import 'package:dart_code_editor/services/relay_project.dart';
import 'package:flutter_test/flutter_test.dart';

ProjectSource sourceOf(Map<String, String> files, {String entry = 'main.dart'}) {
  return ProjectSource(
    entryName: entry,
    files: <String, ProjectFile>{
      for (final file in files.entries)
        file.key: ProjectFile(path: file.key, content: file.value),
    },
  );
}

void main() {
  group('the project a relay run sends', () {
    test('a project of plain files gets the smallest pubspec there is', () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{
          'main.dart': "import 'module.dart';\n\nvoid main() {}\n",
          'module.dart': "String greet() => 'x';\n",
        }),
      );
      expect(relay.entry, 'main.dart');
      expect(relay.pubspec, defaultPubspec);
      expect(relay.files.keys, containsAll(<String>['main.dart', 'module.dart']));
    });

    test('a project that carries a pubspec keeps it, dependencies and all', () {
      const declared = 'name: demo\n'
          'environment:\n'
          '  sdk: ^3.0.0\n'
          'dependencies:\n'
          '  path: ^1.9.0\n';
      final relay = relayProjectOf(
        sourceOf(<String, String>{
          'main.dart': "void main() {}\n",
          pubspecName: declared,
        }),
      );
      expect(relay.pubspec, declared);
    });

    test('the packages a project imports are read from its directives', () {
      final packages = importedPackages(
        sourceOf(<String, String>{
          'main.dart':
              "import 'package:path/path.dart' as p;\n"
              "import 'package:collection/collection.dart';\n"
              "// import 'package:commented/out.dart';\n"
              "import 'dart:math';\n"
              "void main() {}\n",
        }),
      );
      expect(packages, <String>{'path', 'collection'});
    });
  });

  group('what the relay would refuse is refused first', () {
    test('a project that is fine has nothing to say', () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{'main.dart': 'void main() {}\n'}),
      );
      expect(relayProjectProblem(relay), isEmpty);
    });

    test('an entry that is not in the project is named', () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{'other.dart': 'void main() {}\n'}),
      );
      expect(relayProjectProblem(relay), contains('main.dart'));
    });

    test('a project with no pubspec names every package it imports', () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{
          'main.dart':
              "import 'package:path/path.dart' as p;\n"
              "import 'package:collection/collection.dart';\n"
              "import 'module.dart';\n"
              '\n'
              'void main() {}\n',
          'module.dart': "String greet() => 'x';\n",
        }),
      );
      expect(
        relay.pubspec,
        'name: dartia_project\n'
        'environment:\n'
        '  sdk: ^3.0.0\n'
        'dependencies:\n'
        '  collection: any\n'
        '  path: any\n',
        reason: 'a relay resolves packages on the runner, so the pubspec has to '
            'ask for them; sending one with no dependencies made the compile '
            "fail with Couldn't resolve the package",
      );
    });

    test('a project that imports no package still gets the smallest pubspec',
        () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{
          'main.dart': "import 'dart:math';\n\nvoid main() {}\n",
        }),
      );
      expect(relay.pubspec, defaultPubspec);
    });

    test('a pubspec past the limit is refused with its size', () {
      final relay = relayProjectOf(
        sourceOf(<String, String>{
          'main.dart': 'void main() {}\n',
          pubspecName: 'name: demo\n# ${'x' * 9000}\n',
        }),
      );
      expect(relayProjectProblem(relay), contains('8 KB'));
    });
  });
}
