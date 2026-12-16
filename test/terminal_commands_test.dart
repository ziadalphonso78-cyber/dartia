import 'dart:io';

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
      final files = readProjectFiles(folder.path, 'main.dart');
      expect(files.keys, containsAll(<String>['main.dart', 'helper.dart']));
      expect(files.keys, isNot(contains('notes.txt')));
    });

    test('names the packages it imports, and only the real ones', () {
      final files = readProjectFiles(folder.path, 'main.dart');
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
}
