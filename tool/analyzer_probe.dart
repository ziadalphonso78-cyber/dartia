// Measures what `package:analyzer` costs inside this app: can it analyze a Dart
// file, does it report diagnostics and resolve a go-to-definition target, and
// how long the first analysis and an incremental one take.
//
// Run with:
//
//     dart run tool/analyzer_probe.dart
//
// The project it analyzes is written to a temporary directory on disk, and the
// "unsaved buffer" is an in-memory overlay on top of it (OverlayResourceProvider
// + changeFile), which is exactly the shape the editor would use: the file on
// disk is the project, the text on screen is an overlay that has not been saved.
//
// ignore_for_file: avoid_print
//
// Timings are from this machine's Dart VM, not from a phone. They bound the
// order of magnitude, not the phone's number.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/file_system/overlay_file_system.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:path/path.dart' as p;

const _mainSource = '''
import 'helper.dart';

void main() {
  final value = helper(2);
  print(value);
  print(missingFunction());
}
''';

const _helperSource = '''
int helper(int input) {
  return input * 2;
}
''';

Future<void> main() async {
  final root = await Directory.systemTemp.createTemp('dartia_analyzer_probe');
  try {
    await _writeProject(root);
    final mainPath = p.join(root.path, 'lib', 'main.dart');

    final provider = OverlayResourceProvider(PhysicalResourceProvider.INSTANCE);

    final stopwatch = Stopwatch()..start();
    final collection = AnalysisContextCollection(
      includedPaths: [root.path],
      resourceProvider: provider,
    );
    final context = collection.contextFor(mainPath);
    final session = context.currentSession;
    stopwatch.stop();
    print('context setup:            ${stopwatch.elapsedMilliseconds} ms');

    // Cold: the first analysis of the file, including resolving its imports.
    var watch = Stopwatch()..start();
    final first = await session.getErrors(mainPath);
    watch.stop();
    print('first analysis:           ${watch.elapsedMilliseconds} ms');
    print('  diagnostics: ${_describe(first)}');

    // Warm: one character changes in the buffer, then analyze again.
    final warm = <int>[];
    var text = _mainSource;
    for (var i = 0; i < 5; i++) {
      text = text.replaceFirst('print(value);', 'print(value); // $i');
      provider.setOverlay(mainPath, content: text, modificationStamp: i + 1);
      context.changeFile(mainPath);
      await context.applyPendingFileChanges();
      watch = Stopwatch()..start();
      await context.currentSession.getErrors(mainPath);
      watch.stop();
      warm.add(watch.elapsedMilliseconds);
    }
    print('incremental (1 char x5):  ${warm.join(", ")} ms');
    print(
      '  average: ${(warm.reduce((a, b) => a + b) / warm.length).toStringAsFixed(1)} ms',
    );

    // Go to definition: the call to helper() resolves to helper.dart.
    final resolved = await context.currentSession.getResolvedUnit(mainPath);
    if (resolved is ResolvedUnitResult) {
      final target = _identifierAt(resolved.unit, text.indexOf('helper(2)'));
      final element = target?.element;
      print(
        'go to definition:         ${element == null ? "none" : element.displayName}',
      );
      final fragment = element?.firstFragment;
      final location = fragment?.libraryFragment?.source.fullName;
      print('  defined in: ${location ?? "unknown"} at ${fragment?.offset}');
    } else {
      print('go to definition:         unresolved unit');
    }

    collection.dispose();
  } finally {
    await root.delete(recursive: true);
  }
}

Future<void> _writeProject(Directory root) async {
  await Directory(p.join(root.path, 'lib')).create(recursive: true);
  await File(p.join(root.path, 'pubspec.yaml')).writeAsString('''
name: probe_project
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
  await File(p.join(root.path, 'lib', 'main.dart')).writeAsString(_mainSource);
  await File(p.join(root.path, 'lib', 'helper.dart'))
      .writeAsString(_helperSource);
}

String _describe(SomeErrorsResult result) {
  if (result is! ErrorsResult) {
    return 'no errors result (${result.runtimeType})';
  }
  final diagnostics = result.diagnostics;
  if (diagnostics.isEmpty) return 'none';
  return diagnostics
      .map((error) => '${error.diagnosticCode.lowerCaseName}@${error.offset}')
      .join(', ');
}

/// The identifier node that covers [offset], so a definition can be asked of it.
SimpleIdentifier? _identifierAt(CompilationUnit unit, int offset) {
  final visitor = _IdentifierFinder(offset);
  unit.accept(visitor);
  return visitor.found;
}

class _IdentifierFinder extends RecursiveAstVisitor<void> {
  _IdentifierFinder(this.offset);

  final int offset;
  SimpleIdentifier? found;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.offset <= offset && offset < node.offset + node.length) {
      found = node;
    }
  }
}
