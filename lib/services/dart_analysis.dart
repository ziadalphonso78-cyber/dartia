// A first, honest probe of what `package:analyzer` costs inside this app.
//
// It exists so the size and the speed can be measured on a real build instead
// of argued about: the editor's "Analyze (probe)" menu item calls this, which
// keeps the analyzer in the APK, and the numbers it prints come from the device
// it runs on.
//
// What it does: writes the text to a throwaway project on disk (a pubspec plus
// one file, because the analyzer resolves imports through a package context),
// analyzes it, and reports the diagnostics, the timings and one go-to-definition
// target.
//
// What it cannot do on a phone: the analyzer reads a real Dart SDK from disk
// (`<sdk>/version` and the SDK's libraries). A shipped app has no SDK, so
// [analyzeSource] takes an [sdkPath] and fails with a clear message when it is
// missing. That is the finding this probe is here to prove.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/file_system/overlay_file_system.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:path/path.dart' as p;

/// What one probe run found.
class AnalysisOutcome {
  const AnalysisOutcome({
    required this.diagnostics,
    required this.setupMs,
    required this.firstAnalysisMs,
    required this.incrementalMs,
    this.definition,
  });

  final List<String> diagnostics;
  final int setupMs;
  final int firstAnalysisMs;
  final int incrementalMs;
  final String? definition;

  bool get ok => diagnostics.isNotEmpty || firstAnalysisMs > 0;
}

/// Analyzes [content] as if it were `lib/<fileName>` of a small package.
///
/// [sdkPath] must be a real Dart SDK on disk; without one the analyzer cannot
/// resolve `String`, `int` or anything else from the core libraries.
Future<AnalysisOutcome> analyzeSource({
  required String fileName,
  required String content,
  String? sdkPath,
}) async {
  final root = await Directory.systemTemp.createTemp('dartia_analyze');
  try {
    final lib = Directory(p.join(root.path, 'lib'));
    await lib.create(recursive: true);
    await File(p.join(root.path, 'pubspec.yaml')).writeAsString('''
name: dartia_analysis
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
    final mainFile = File(p.join(lib.path, fileName));
    await mainFile.writeAsString(content);

    final provider = OverlayResourceProvider(PhysicalResourceProvider.INSTANCE);
    final setup = Stopwatch()..start();
    final collection = AnalysisContextCollection(
      includedPaths: [root.path],
      resourceProvider: provider,
      sdkPath: sdkPath,
    );
    final context = collection.contextFor(mainFile.path);
    final session = context.currentSession;
    setup.stop();

    final first = Stopwatch()..start();
    final errors = await session.getErrors(mainFile.path);
    first.stop();

    final diagnostics = <String>[];
    if (errors is ErrorsResult) {
      for (final diagnostic in errors.diagnostics) {
        final location = errors.lineInfo.getLocation(diagnostic.offset);
        diagnostics.add(
          '${diagnostic.diagnosticCode.lowerCaseName} '
          '(${location.lineNumber}:${location.columnNumber})',
        );
      }
    }

    // One character changes in the overlay, and the next analysis is timed.
    final edited = '$content\n// probe edit\n';
    provider.setOverlay(mainFile.path, content: edited, modificationStamp: 1);
    context.changeFile(mainFile.path);
    await context.applyPendingFileChanges();
    final incremental = Stopwatch()..start();
    await context.currentSession.getErrors(mainFile.path);
    incremental.stop();

    String? definition;
    final resolved = await context.currentSession.getResolvedUnit(
      mainFile.path,
    );
    if (resolved is ResolvedUnitResult) {
      final finder = _FirstIdentifier();
      resolved.unit.accept(finder);
      final element = finder.found?.element;
      definition = element?.displayName;
    }

    collection.dispose();
    return AnalysisOutcome(
      diagnostics: diagnostics,
      setupMs: setup.elapsedMilliseconds,
      firstAnalysisMs: first.elapsedMilliseconds,
      incrementalMs: incremental.elapsedMilliseconds,
      definition: definition,
    );
  } finally {
    try {
      await root.delete(recursive: true);
    } catch (_) {
      // A leftover temp directory is not worth failing the probe over.
    }
  }
}

class _FirstIdentifier extends RecursiveAstVisitor<void> {
  SimpleIdentifier? found;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    found ??= node;
  }
}
