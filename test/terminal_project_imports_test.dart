import 'dart:convert';
import 'dart:io';

import 'package:dart_code_editor/services/relay_runner.dart';
import 'package:dart_code_editor/services/terminal_commands.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The folder a person keeps their work in holds more than the project they
/// just typed: photos, notes, other projects. Only the entry file and the
/// files it reaches through its own directives go to the relay.
void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('dartia-imports-');
    File(p.join(folder.path, 'main.dart')).writeAsStringSync(
      "import 'math.dart';\n"
      "import 'module.dart';\n"
      'void main() { print(add(2, 3)); print(name); }\n',
    );
    File(p.join(folder.path, 'math.dart')).writeAsStringSync(
      'int add(int a, int b) => a + b;\n',
    );
    File(p.join(folder.path, 'module.dart')).writeAsStringSync(
      "const name = 'module';\n",
    );
    File(p.join(folder.path, 'notes.txt')).writeAsStringSync('shopping list\n');
    File(p.join(folder.path, 'photo.png'))
        .writeAsBytesSync(<int>[0x89, 0x50, 0x4e, 0x47]);
    File(p.join(folder.path, 'scratch.dart')).writeAsStringSync('void main() {}\n');
    File(p.join(folder.path, 'old_project.dart')).writeAsStringSync(
      "import 'dart:math';\nvoid main() { print(Random().nextInt(2)); }\n",
    );
    Directory(p.join(folder.path, 'sub')).createSync();
    File(p.join(folder.path, 'sub', 'other.dart')).writeAsStringSync('int x = 1;\n');
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('the entry file and what it imports are the project, and nothing else',
      () {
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

  test('a package import is not a file in the folder', () {
    File(p.join(folder.path, 'main.dart')).writeAsStringSync(
      "import 'package:path/path.dart';\n"
      "import 'math.dart';\n"
      'void main() { print(join("a", "b")); print(add(1, 2)); }\n',
    );
    final read = readProjectFiles(folder.path, 'main.dart');
    expect(read.problem, isNull);
    expect(read.files.keys.toSet(), <String>{'main.dart', 'math.dart'});
    expect(packagesImportedBy(read.files), <String>{'path'});
  });

  test('the relay is sent those three files, entry main.dart', () async {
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
    expect(result.text, contains('5'));
    expect(sent, isNotNull);
    expect(sent!['entry'], 'main.dart');
    final files = (sent!['files']! as List).cast<Map<String, Object?>>();
    expect(files.map((file) => file['path']).toSet(),
        <String>{'main.dart', 'math.dart', 'module.dart'});
    expect(files.firstWhere((f) => f['path'] == 'main.dart')['content'],
        contains("import 'math.dart';"));
  });

  test('an import that is not there is named before the relay is asked',
      () async {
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

  test('a file the app may not read is said plainly', () {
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
}
