import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_runner.dart';
import 'relay_project.dart';
import 'relay_runner.dart';

/// A line typed into the terminal that the app answers itself, instead of
/// handing it to the shell.
sealed class TerminalCommand {
  const TerminalCommand();
}

/// `clear`: the screen is emptied, scrollback included.
///
/// The shell's own `clear` only scrolls the old lines out of sight, and a
/// terminal that keeps them is a terminal you can still scroll back into a
/// screen you asked to be gone.
final class ClearScreen extends TerminalCommand {
  const ClearScreen();
}

/// `dart <file>` or `dart run <file>`: the run goes to the relay.
final class RelayDartRun extends TerminalCommand {
  const RelayDartRun(this.path);

  /// The file as it was typed, relative to the folder the shell is in.
  final String path;
}

/// The command a typed line is, or null when the shell should have it.
TerminalCommand? parseTerminalCommand(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed == 'clear') return const ClearScreen();
  final run = RegExp(r'^dart\s+run\s+(\S+)$').firstMatch(trimmed);
  if (run != null) return RelayDartRun(run.group(1)!);
  final bare = RegExp(r'^dart\s+(\S+\.dart)$').firstMatch(trimmed);
  if (bare != null) return RelayDartRun(bare.group(1)!);
  return null;
}

/// The packages a project's files import by name.
///
/// Read from the directives, so a `package:` name inside a comment or a string
/// is not counted.
Set<String> packagesImportedBy(Map<String, String> files) {
  final found = <String>{};
  final directive = RegExp(
    r'''^[ \t]*import[ \t]+['"]package:([A-Za-z0-9_]+)/''',
    multiLine: true,
  );
  for (final text in files.values) {
    for (final match in directive.allMatches(text)) {
      found.add(match.group(1)!);
    }
  }
  return found;
}

/// The files of the project [entryPath] belongs to.
///
/// A phone project is a folder of `.dart` files, so the project is the entry
/// file and the files next to it. The list is capped: the relay refuses a
/// project past its limits, and a folder that happens to hold a thousand files
/// is not what a person means when they type `dart main.dart`.
Map<String, String> readProjectFiles(
  String directory,
  String entryPath, {
  int maxFiles = 40,
  int maxBytes = 200 * 1024,
}) {
  final entry = File(p.isAbsolute(entryPath) ? entryPath : p.join(directory, entryPath));
  final files = <String, String>{};
  final root = entry.parent;
  if (!root.existsSync()) return files;
  final candidates = <File>[
    entry,
    ...root
        .listSync(followLinks: false)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart') && file.path != entry.path),
  ];
  for (final file in candidates) {
    if (files.length >= maxFiles) break;
    try {
      if (file.lengthSync() > maxBytes) continue;
      files[p.basename(file.path)] = file.readAsStringSync();
    } on Object {
      continue;
    }
  }
  return files;
}

/// What a command run on the relay should print.
class TerminalRun {
  const TerminalRun({required this.text, required this.exitCode});

  final String text;
  final int exitCode;
}

/// Sends one file's project to the relay and comes back with what to print.
///
/// The phone has no Dart SDK, so `dart` here means the relay the editor is
/// already pointed at: the same place the Run button uses, with the same
/// package handling.
Future<TerminalRun> runDartOnRelay({
  required String directory,
  required String entryPath,
  required String relayUrl,
  RelayRunner? runner,
}) async {
  final files = readProjectFiles(directory, entryPath);
  final name = p.basename(entryPath);
  if (files.isEmpty || !files.containsKey(name)) {
    return TerminalRun(
      text: 'dart: no such file: $entryPath',
      exitCode: 254,
    );
  }
  if (relayUrl.trim().isEmpty) {
    return const TerminalRun(
      text: 'dart: no relay is set. File → Runner address… in the editor names one.',
      exitCode: 254,
    );
  }
  final project = RelayProject(
    entry: name,
    pubspec: pubspecNamingImports(packagesImportedBy(files)),
    files: files,
  );
  final outcome = await (runner ?? RelayRunner(baseUrl: relayUrl.trim())).run(project);
  switch (outcome) {
    case RunFinished(:final result):
      final buffer = StringBuffer();
      if (result.output.isNotEmpty) buffer.write(result.output);
      if (result.error.isNotEmpty) {
        if (buffer.isNotEmpty && !buffer.toString().endsWith('\n')) buffer.writeln();
        buffer.write(result.error);
      }
      final text = buffer.toString();
      return TerminalRun(
        text: text.isEmpty ? '(no output)' : text,
        exitCode: result.exitCode ?? 0,
      );
    case RunRateLimited():
      return const TerminalRun(
        text: 'dart: the relay is busy right now; try again in a moment.',
        exitCode: 1,
      );
    case RunFailed(:final message):
      return TerminalRun(text: 'dart: the relay could not run it: $message', exitCode: 1);
  }
}
