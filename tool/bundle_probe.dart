import 'dart:io';

import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/project_bundler.dart';
import 'package:dart_code_editor/services/project_source.dart';

/// Bundles a small project the way a run does, prints the one file it becomes,
/// then sends that file to the real run service and prints what came back.
///
/// The unit tests prove the merge; this proves the merged text actually
/// compiles and runs where a run goes.
///
///     dart run tool/bundle_probe.dart
Future<void> main() async {
  final files = <String, String>{
    'main.dart':
        "import 'module.dart' as m;\n"
        '\n'
        'void main() {\n'
        "  print(m.greet('Hello, World!'));\n"
        '  print(m.twice(21));\n'
        '}\n',
    'module.dart':
        "String greet(String name) {\n"
        "  return 'Hello, \$name';\n"
        '}\n'
        '\n'
        'int twice(int value) => value * 2;\n',
  };

  final project = await loadProject(
    entryName: 'main.dart',
    entryContent: files['main.dart']!,
    readFile: (name) async => files[name],
  );
  final bundle = bundleProject(project);

  stdout.writeln('files in the project: ${project.files.keys.join(', ')}');
  stdout.writeln(
    'problems: ${bundle.problems.length}, blocked: ${bundle.isBlocked}',
  );
  for (final problem in bundle.problems) {
    stdout.writeln('  ${problem.where}: ${problem.message}');
  }
  stdout.writeln('--- sent (${bundle.summary}) ---');
  stdout.writeln(bundle.code);
  await send(bundle);

  // A project that uses a part instead of an import, which merges differently:
  // the part's code belongs where its directive sits.
  final withPart = await loadProject(
    entryName: 'main.dart',
    entryContent:
        "part 'shapes.dart';\n"
        '\n'
        'void main() {\n'
        '  print(describe(3));\n'
        '}\n',
    readFile: (name) async => name == 'shapes.dart'
        ? "part of 'main.dart';\n"
              '\n'
              "String describe(int n) => 'a shape with \$n sides';\n"
        : null,
  );
  final partBundle = bundleProject(withPart);
  stdout.writeln('');
  stdout.writeln('=== a project with a part ===');
  stdout.writeln(
    'problems: ${partBundle.problems.length}, '
    'blocked: ${partBundle.isBlocked}',
  );
  for (final problem in partBundle.problems) {
    stdout.writeln('  ${problem.where}: ${problem.message}');
  }
  stdout.writeln('--- sent (${partBundle.summary}) ---');
  stdout.writeln(partBundle.code);
  await send(partBundle);
}

Future<void> send(BundleResult bundle) async {
  if (bundle.isBlocked) return;
  final outcome = await DartRunner().run(bundle.code);
  switch (outcome) {
    case RunFinished(result: final result):
      stdout.writeln(
        'status=${result.status} exit=${result.exitCode} '
        'time=${result.timeSeconds}s memory=${result.memoryKb}kB',
      );
      stdout.writeln('--- stdout ---');
      stdout.write(result.output);
      if (result.error.isNotEmpty) {
        stdout.writeln('--- error (as the app would show it) ---');
        stdout.write(bundle.mapCompilerError(result.error));
      }
    case RunRateLimited():
      stdout.writeln('rate limited: the free hourly allowance is used up');
    case RunFailed(message: final message):
      stdout.writeln('failed: $message');
  }
}
