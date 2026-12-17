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

/// The files of the project a command names, or why there are none.
typedef ProjectRead = ({Map<String, String> files, String? problem});

/// The project [entryPath] belongs to: the file itself, and the files it
/// pulls in, and nothing else in the folder.
///
/// A folder like Documents holds photos, notes and other projects too. The
/// relay only needs what the entry file reaches through its own directives, so
/// the list follows the imports instead of the folder listing: the same files
/// a `dart run` would read, and no others.
ProjectRead readProjectFiles(
  String directory,
  String entryPath, {
  int maxFiles = 40,
  int maxBytes = 200 * 1024,
}) {
  final entry = p.normalize(
      p.isAbsolute(entryPath) ? entryPath : p.join(directory, entryPath));
  final root = p.dirname(entry);
  if (!Directory(root).existsSync()) {
    return (files: <String, String>{}, problem: 'dart: no such folder: $root');
  }
  final files = <String, String>{};
  final pending = <String>[entry];
  final seen = <String>{};
  while (pending.isNotEmpty) {
    final path = pending.removeAt(0);
    if (!seen.add(path)) continue;
    final name = p.relative(path, from: root);
    if (!p.isWithin(root, path) || name.contains(p.separator)) {
      return (
        files: <String, String>{},
        problem: 'dart: $name is outside the folder of $entryPath; '
            'only files beside it are sent',
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      return (files: <String, String>{}, problem: 'dart: no such file: $name');
    }
    if (files.length >= maxFiles) {
      return (
        files: <String, String>{},
        problem: 'dart: this project is more than $maxFiles files',
      );
    }
    final String text;
    try {
      if (file.lengthSync() > maxBytes) {
        return (
          files: <String, String>{},
          problem: 'dart: $name is bigger than ${maxBytes ~/ 1024} KB',
        );
      }
      text = file.readAsStringSync();
    } on Object {
      return (
        files: <String, String>{},
        problem: 'dart: cannot read $name. Turn on "All files access" for this '
            'app, then try again.',
      );
    }
    files[name] = text;
    for (final import in localImportsOf(text)) {
      pending.add(p.normalize(p.join(root, import)));
    }
  }
  return (files: files, problem: null);
}

/// The files a Dart source names by a path of its own: `import`, `export` and
/// `part`. A `package:` or `dart:` name is not a file in the folder, so it is
/// left for the generated pubspec to name.
Iterable<String> localImportsOf(String source) sync* {
  final directive = RegExp(
    r'''^[ \t]*(?:import|export|part)[ \t]+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  for (final match in directive.allMatches(source)) {
    final uri = match.group(1)!;
    if (uri.startsWith('dart:') || uri.startsWith('package:')) continue;
    yield uri;
  }
}

/// What a command run on the relay should print.
class TerminalRun {
  const TerminalRun({
    required this.text,
    required this.exitCode,
    this.files = const <String>[],
    this.bytes = 0,
    this.packages = const <String>{},
    this.note,
  });

  final String text;
  final int exitCode;

  /// What went to the relay, so the debugger can show it without reading the
  /// folder a second time.
  final List<String> files;
  final int bytes;
  final Set<String> packages;

  /// Said by the app instead of the relay, when there was nothing to send.
  final String? note;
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
  final read = readProjectFiles(directory, entryPath);
  final name = p.basename(entryPath);
  if (read.problem != null) {
    return TerminalRun(
      text: read.problem!,
      exitCode: 254,
      note: read.problem,
    );
  }
  final files = read.files;
  if (!files.containsKey(name)) {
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
  final packages = packagesImportedBy(files);
  final project = RelayProject(
    entry: name,
    pubspec: pubspecNamingImports(packages),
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
        files: files.keys.toList()..sort(),
        bytes: files.values.fold(0, (sum, body) => sum + body.length),
        packages: packages,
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
