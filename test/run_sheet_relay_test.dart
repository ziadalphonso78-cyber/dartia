import 'package:dart_code_editor/services/dart_runner.dart';
import 'package:dart_code_editor/services/project_bundler.dart';
import 'package:dart_code_editor/services/project_source.dart';
import 'package:dart_code_editor/services/relay_project.dart';
import 'package:dart_code_editor/services/relay_runner.dart';
import 'package:dart_code_editor/widgets/run_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A project that imports a package from pub. Merged into one file it cannot
/// run (the shared service has no packages); sent as files to a relay it can.
ProjectSource _packageProject() => const ProjectSource(
  entryName: 'main.dart',
  files: {
    'main.dart': ProjectFile(
      path: 'main.dart',
      content:
          "import 'package:path/path.dart' as p;\n"
          '\n'
          'void main() {\n'
          "  print(p.join('a', 'b'));\n"
          '}\n',
    ),
  },
);

/// A project of two files that import each other, with no packages at all.
ProjectSource _twoFileProject() => const ProjectSource(
  entryName: 'main.dart',
  files: {
    'main.dart': ProjectFile(
      path: 'main.dart',
      content:
          "import 'shapes.dart';\n"
          '\n'
          'void main() {\n'
          '  print(Box(3, 4).area);\n'
          '}\n',
    ),
    'shapes.dart': ProjectFile(
      path: 'shapes.dart',
      content:
          'class Box {\n'
          '  const Box(this.w, this.h);\n'
          '  final int w;\n'
          '  final int h;\n'
          '  int get area => w * h;\n'
          '}\n',
    ),
  },
);

DartRunner _neverUsedRunner() => DartRunner(
  sender: (code, stdin) async => const RunHttpResponse(
    statusCode: 200,
    body: '{"output":"","error":"","status":"success","exit_code":0}',
  ),
);

/// A relay that starts a job and answers it at once, so a test does not wait.
RelayRunner _relay({required String output, int seconds = 22}) => RelayRunner(
  baseUrl: 'https://relay.test',
  pollInterval: const Duration(milliseconds: 1),
  sender: (method, url, body) async => RelayHttpResponse(
    statusCode: method == 'POST' ? 202 : 200,
    body: method == 'POST'
        ? '{"status":"running","jobId":"job-1","cached":false}'
        : '{"status":"done","seconds":$seconds,"result":{"output":"$output",'
              '"error":"","exitCode":0,"truncated":false,'
              '"runner":"github-actions"}}',
  ),
);

Future<void> _pumpSheet(
  WidgetTester tester, {
  required ProjectSource project,
  RelayRunner? relay,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RunSheet(
          fileName: project.entryName,
          code: project.files[project.entryName]!.content,
          bundle: bundleProject(project),
          runner: _neverUsedRunner(),
          relayRunner: relay,
          relayProject: relay == null ? null : relayProjectOf(project),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets(
    'a package import does not block a relay run, and the relay answer shows',
    (tester) async {
      await _pumpSheet(
        tester,
        project: _packageProject(),
        relay: _relay(output: 'a/b\\n'),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('comes from pub'),
        findsNothing,
        reason: 'the relay resolves packages, so the one-file rule must not '
            'stop the run',
      );
      expect(find.textContaining('Nothing was sent'), findsNothing);
      expect(find.textContaining('a/b'), findsOneWidget);
    },
  );

  testWidgets('the footer says the run happened on a runner, with its time', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      project: _twoFileProject(),
      relay: _relay(output: '12\\n', seconds: 22),
    );
    await tester.pumpAndSettle();

    expect(find.text('exit 0 · 22s on a runner (GitHub Actions)'), findsOneWidget);
    expect(find.textContaining('onlinecompiler.io'), findsNothing);
  });

  testWidgets('without a relay the shared service keeps its own words', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      project: _twoFileProject(),
      relay: null,
    );
    await tester.pumpAndSettle();

    expect(
      find.text('exit 0 · Dart 3.13 on onlinecompiler.io'),
      findsOneWidget,
      reason: 'a run on the shared compile service still credits it',
    );
  });

  testWidgets('a package import still blocks a run with no relay', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      project: _packageProject(),
      relay: null,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Nothing was sent'), findsOneWidget);
    expect(find.textContaining('comes from pub'), findsOneWidget);
  });
}
