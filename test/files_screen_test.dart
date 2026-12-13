import 'package:dart_code_editor/screens/files_screen.dart';
import 'package:dart_code_editor/services/export_service.dart';
import 'package:dart_code_editor/services/file_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _FakeFileService extends FileService {
  _FakeFileService({Map<String, String>? stored})
    : stored = stored ?? <String, String>{};

  final Map<String, String> stored;
  OpenedFile? pickResult;
  final List<String> deleted = [];

  @override
  Future<List<StoredFile>> listFiles() async {
    final files = <StoredFile>[
      for (final entry in stored.entries)
        StoredFile(
          name: p.basename(entry.key),
          path: entry.key,
          modified: DateTime(2026, 12, 13, 9, 30),
          size: entry.value.length,
        ),
    ];
    files.sort((a, b) => a.name.compareTo(b.name));
    return files;
  }

  @override
  Future<OpenedFile> openStored(String path) async {
    final content = stored[path];
    if (content == null) throw StateError('no such file: $path');
    return OpenedFile(
      name: p.basename(path),
      path: path,
      content: content,
      reused: true,
    );
  }

  @override
  Future<OpenedFile?> pickAndOpen() async => pickResult;

  @override
  Future<void> delete(String path) async {
    deleted.add(path);
    stored.remove(path);
  }
}

class _FakeExportService extends ExportService {
  final List<String> shared = [];

  @override
  Future<void> shareFile({required String path, String? name}) async {
    shared.add(path);
  }
}

void main() {
  late FilesScreenResult? result;

  Future<void> pushFiles(WidgetTester tester, FilesScreen screen) async {
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<FilesScreenResult>(
                    MaterialPageRoute<FilesScreenResult>(
                      builder: (context) => screen,
                    ),
                  );
                },
                child: const Text('open files'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open files'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the files the app owns, with size and date', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/notes.dart': 'void main() {}\n'},
    );

    await pushFiles(tester, FilesScreen(fileService: service));

    expect(find.text('notes.dart'), findsOneWidget);
    expect(find.textContaining('13 Dec 2026'), findsOneWidget);
    expect(find.textContaining('B'), findsOneWidget);
  });

  testWidgets('says so when there is nothing yet', (tester) async {
    await pushFiles(tester, FilesScreen(fileService: _FakeFileService()));

    expect(find.textContaining('No files yet'), findsOneWidget);
  });

  testWidgets('tapping a file hands it back to the editor', (tester) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/old.dart': 'void main() {}\n// kept\n'},
    );

    await pushFiles(tester, FilesScreen(fileService: service));
    await tester.tap(find.text('old.dart'));
    await tester.pumpAndSettle();

    expect(result, isA<OpenStoredFile>());
    final opened = (result as OpenStoredFile).file;
    expect(opened.path, '/app/documents/dartia/old.dart');
    expect(opened.content, 'void main() {}\n// kept\n');
  });

  testWidgets('New file returns a name that is not already taken', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/untitled1.dart': 'void main() {}\n'},
    );

    await pushFiles(tester, FilesScreen(fileService: service));
    await tester.tap(find.text('New file'));
    await tester.pumpAndSettle();

    expect(result, isA<CreateNewFile>());
    expect((result as CreateNewFile).name, 'untitled2.dart');
  });

  testWidgets('Open from device hands back whatever was picked', (
    tester,
  ) async {
    final service = _FakeFileService()
      ..pickResult = OpenedFile(
        name: 'picked.dart',
        path: '/app/documents/dartia/picked.dart',
        content: 'void main() {}\n',
      );

    await pushFiles(tester, FilesScreen(fileService: service));
    await tester.tap(find.byTooltip('Open from device'));
    await tester.pumpAndSettle();

    expect(result, isA<OpenStoredFile>());
    expect((result as OpenStoredFile).file.name, 'picked.dart');
  });

  testWidgets('deleting asks first, then removes the file', (tester) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/old.dart': 'void main() {}\n'},
    );

    await pushFiles(tester, FilesScreen(fileService: service));
    await tester.tap(find.byTooltip('File actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete file?'), findsOneWidget);
    expect(service.deleted, isEmpty, reason: 'nothing goes before the answer');

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(service.deleted, ['/app/documents/dartia/old.dart']);
    expect(find.text('old.dart'), findsNothing);
    expect(find.textContaining('No files yet'), findsOneWidget);
  });

  testWidgets('cancelling a delete keeps the file', (tester) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/old.dart': 'void main() {}\n'},
    );

    await pushFiles(tester, FilesScreen(fileService: service));
    await tester.tap(find.byTooltip('File actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(service.deleted, isEmpty);
    expect(find.text('old.dart'), findsOneWidget);
  });

  testWidgets('sharing from the list hands the file to the share sheet', (
    tester,
  ) async {
    final service = _FakeFileService(
      stored: {'/app/documents/dartia/old.dart': 'void main() {}\n'},
    );
    final exporter = _FakeExportService();

    await pushFiles(
      tester,
      FilesScreen(fileService: service, exportService: exporter),
    );
    await tester.tap(find.byTooltip('File actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    expect(exporter.shared, ['/app/documents/dartia/old.dart']);
    expect(result, isNull, reason: 'sharing does not leave the list');
  });
}
