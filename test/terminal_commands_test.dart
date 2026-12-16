import 'dart:convert';
import 'dart:io';

import 'package:dart_code_editor/services/relay_runner.dart';
import 'package:dart_code_editor/services/terminal_commands.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('a typed line is the app’s business or the shell’s', () {
    test('clear is answered by the app', () {
      expect(parseTerminalCommand('clear'), isA<ClearScreen>());
      expect(parseTerminalCommand('  clear  '), isA<ClearScreen>());
      expect(parseTerminalCommand('clear -x'), isNull);
    });

    test('dart with a file goes to the relay', () {
      final run = parseTerminalCommand('dart run main.dart');
      expect(run, isA<RelayDartRun>());
      expect((run! as RelayDartRun).path, 'main.dart');

      final bare = parseTerminalCommand('dart bin/tool.dart');
      expect((bare! as RelayDartRun).path, 'bin/tool.dart');
    });

    test('everything else belongs to the shell', () {
      expect(parseTerminalCommand('ls -la'), isNull);
      expect(parseTerminalCommand('dart'), isNull);
      expect(parseTerminalCommand('dart --version'), isNull);
      expect(parseTerminalCommand('echo dart run main.dart'), isNull);
      expect(parseTerminalCommand(''), isNull);
    });
  });

  group('the project a file belongs to', () {
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('dartia-cmd-');
      File(p.join(folder.path, 'main.dart')).writeAsStringSync(
        "import 'package:path/path.dart';\nimport 'helper.dart';\n"
        '// import "package:not_real/thing.dart";\n'
        'void main() { print(join("a", "b")); }\n',
      );
      File(p.join(folder.path, 'helper.dart')).writeAsStringSync('int answer = 42;\n');
      File(p.join(folder.path, 'notes.txt')).writeAsStringSync('not dart\n');
    });

    tearDown(() => folder.deleteSync(recursive: true));

    test('is the file and the files beside it', () {
      final files = readProjectFiles(folder.path, 'main.dart').files;
      expect(files.keys, containsAll(<String>['main.dart', 'helper.dart']));
      expect(files.keys, isNot(contains('notes.txt')));
    });

    test('names the packages it imports, and only the real ones', () {
      final files = readProjectFiles(folder.path, 'main.dart').files;
      expect(packagesImportedBy(files), <String>{'path'});
    });

    test('a file that is not there is not a project', () async {
      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'missing.dart',
        relayUrl: 'https://relay.example',
      );
      expect(result.exitCode, 254);
      expect(result.text, contains('no such file'));
    });

    test('without a relay it says so instead of failing quietly', () async {
      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'main.dart',
        relayUrl: '',
      );
      expect(result.exitCode, 254);
      expect(result.text, contains('no relay is set'));
    });
  });

  group('a folder of three files, one of them importing another', () {
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('dartia-scenario-');
      File(p.join(folder.path, 'main.dart')).writeAsStringSync(
        "import 'math.dart';\n"
        "import 'module.dart';\n"
        'void main() { print(add(2, 3)); print(name); }\n',
      );
      File(p.join(folder.path, 'math.dart')).writeAsStringSync(
        'int add(int a, int b) => a + b;\n',
      );
      File(p.join(folder.path, 'module.dart')).writeAsStringSync(
        'const name = "module";\n',
      );
    });

    tearDown(() => folder.deleteSync(recursive: true));

    test('the project carries the contents of all three, entry main.dart', () {
      final files = readProjectFiles(folder.path, 'main.dart').files;
      expect(files.keys.toSet(), <String>{'main.dart', 'math.dart', 'module.dart'});
      expect(files['main.dart'], contains("import 'math.dart';"));
      expect(files['main.dart'], contains("import 'module.dart';"));
      expect(files['math.dart'], contains('int add'));
      expect(files['module.dart'], contains('const name'));
      // The relay is asked for the entry by the name it has in the map.
      expect(files.containsKey('main.dart'), isTrue);
    });

    test('the relay is sent that project, and its answer is what prints', () async {
      Map<String, Object?>? sent;
      final runner = RelayRunner(
        baseUrl: 'https://relay.example',
        sender: (method, url, body) async {
          if (url.path.endsWith('/run')) {
            sent = jsonDecode(body) as Map<String, Object?>;
            return const RelayHttpResponse(
              statusCode: 202,
              body: '{"status":"running","jobId":"job-1","cached":false}',
            );
          }
          return const RelayHttpResponse(
            statusCode: 200,
            body: '{"status":"done","result":{"output":"5\\n","error":"",'
                '"exitCode":0,"truncated":false,"runner":"relay"}}',
          );
        },
      );

      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'main.dart',
        relayUrl: 'https://relay.example',
        runner: runner,
      );

      expect(result.exitCode, 0);
      expect(result.text, contains('5'));
      expect(sent, isNotNull);
      expect(sent!['entry'], 'main.dart');
      final files = (sent!['files']! as List).cast<Map<String, Object?>>();
      expect(files.map((file) => file['path']).toSet(),
          <String>{'main.dart', 'math.dart', 'module.dart'});
      expect(files.firstWhere((f) => f['path'] == 'math.dart')['content'],
          contains('int add'));
    });

    test('a file that is not in the folder is named before the relay is asked',
        () async {
      var asked = false;
      final runner = RelayRunner(
        baseUrl: 'https://relay.example',
        sender: (method, url, body) async {
          asked = true;
          return const RelayHttpResponse(statusCode: 500, body: '{}');
        },
      );
      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'missing.dart',
        relayUrl: 'https://relay.example',
        runner: runner,
      );
      expect(result.exitCode, 254);
      expect(result.text, contains('no such file: missing.dart'));
      expect(asked, isFalse);
    });
  });

  group('a folder full of things that are not this project', () {
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('dartia-mixed-');
      File(p.join(folder.path, 'main.dart')).writeAsStringSync(
        "import 'math.dart';\nimport 'module.dart';\n"
        'void main() { print(add(2, 3)); print(name); }\n',
      );
      File(p.join(folder.path, 'math.dart')).writeAsStringSync(
        'int add(int a, int b) => a + b;\n',
      );
      File(p.join(folder.path, 'module.dart')).writeAsStringSync(
        "const name = 'module';\n",
      );
      File(p.join(folder.path, 'notes.txt')).writeAsStringSync('shopping list\n');
      File(p.join(folder.path, 'photo.png')).writeAsBytesSync(<int>[0x89, 0x50, 0x4e, 0x47]);
      File(p.join(folder.path, 'scratch.dart')).writeAsStringSync('void main() {}\n');
      File(p.join(folder.path, 'old_project.dart')).writeAsStringSync(
        "import 'dart:math';\nvoid main() { print(Random().nextInt(2)); }\n",
      );
      Directory(p.join(folder.path, 'sub')).createSync();
      File(p.join(folder.path, 'sub', 'other.dart')).writeAsStringSync('int x = 1;\n');
    });

    tearDown(() => folder.deleteSync(recursive: true));

    test('only the entry file and what it imports are read', () {
      final read = readProjectFiles(folder.path, 'main.dart');
      expect(read.problem, isNull);
      expect(read.files.keys.toSet(),
          <String>{'main.dart', 'math.dart', 'module.dart'});
    });

    test('an import of an import is part of the project', () {
      File(p.join(folder.path, 'math.dart')).writeAsStringSync(
        "import 'extra.dart';\nint add(int a, int b) => a + b + bonus;\n",
      );
      File(p.join(folder.path, 'extra.dart')).writeAsStringSync('const bonus = 0;\n');
      final read = readProjectFiles(folder.path, 'main.dart');
      expect(read.problem, isNull);
      expect(read.files.keys.toSet(),
          <String>{'main.dart', 'math.dart', 'module.dart', 'extra.dart'});
    });

    test('the relay is sent those three files and nothing else', () async {
      Map<String, Object?>? sent;
      final runner = RelayRunner(
        baseUrl: 'https://relay.example',
        sender: (method, url, body) async {
          if (url.path.endsWith('/run')) {
            sent = jsonDecode(body) as Map<String, Object?>;
            return const RelayHttpResponse(
              statusCode: 202,
              body: '{"status":"running","jobId":"job-1","cached":false}',
            );
          }
          return const RelayHttpResponse(
            statusCode: 200,
            body: '{"status":"done","result":{"output":"5\\nmodule\\n",'
                '"error":"","exitCode":0,"truncated":false,"runner":"relay"}}',
          );
        },
      );
      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'main.dart',
        relayUrl: 'https://relay.example',
        runner: runner,
      );
      expect(result.exitCode, 0);
      expect(sent!['entry'], 'main.dart');
      final files = (sent!['files']! as List).cast<Map<String, Object?>>();
      expect(files.map((file) => file['path']).toSet(),
          <String>{'main.dart', 'math.dart', 'module.dart'});
      expect(files.firstWhere((f) => f['path'] == 'main.dart')['content'],
          contains("import 'math.dart';"));
    });

    test('an import that is not there is named before the relay is asked', () async {
      File(p.join(folder.path, 'main.dart')).writeAsStringSync(
        "import 'math.dart';\nimport 'gone.dart';\nvoid main() {}\n",
      );
      var asked = false;
      final runner = RelayRunner(
        baseUrl: 'https://relay.example',
        sender: (method, url, body) async {
          asked = true;
          return const RelayHttpResponse(statusCode: 500, body: '{}');
        },
      );
      final result = await runDartOnRelay(
        directory: folder.path,
        entryPath: 'main.dart',
        relayUrl: 'https://relay.example',
        runner: runner,
      );
      expect(result.exitCode, 254);
      expect(result.text, contains('no such file: gone.dart'));
      expect(asked, isFalse);
    });

    test('a file the app may not read is said plainly', () async {
      final locked = File(p.join(folder.path, 'math.dart'));
      Process.runSync('chmod', <String>['000', locked.path]);
      final read = readProjectFiles(folder.path, 'main.dart');
      Process.runSync('chmod', <String>['644', locked.path]);
      expect(read.problem, contains('cannot read math.dart'));
    });

    test('a file too big for the relay is named, not sent', () {
      File(p.join(folder.path, 'module.dart'))
          .writeAsStringSync('// ${'x' * 2048}\nconst name = "module";\n');
      final read = readProjectFiles(folder.path, 'main.dart', maxBytes: 1024);
      expect(read.problem, contains('bigger than'));
    });
  });
}
