import 'dart:io';

import 'package:dart_code_editor/services/project_reader.dart';
import 'package:dart_code_editor/services/project_source.dart';
import 'package:dart_code_editor/services/saf_service.dart';
import 'package:dart_code_editor/services/storage_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A device whose answers the test decides.
class _FakeSaf extends SafService {
  _FakeSaf({
    this.allFiles = false,
    this.realPaths = const <String, String>{},
    this.trees = const <String, SafTree>{},
    this.documentIds = const <String, String>{},
    this.documents = const <String, String>{},
  });

  final bool allFiles;
  final Map<String, String> realPaths;
  final Map<String, SafTree> trees;
  final Map<String, String> documentIds;
  final Map<String, String> documents;

  @override
  Future<bool> allFilesAccess() async => allFiles;

  @override
  Future<String?> realPath(String uri) async => realPaths[uri];

  @override
  Future<SafTree?> treeFor(String uri) async => trees[uri];

  @override
  Future<SafDocumentInfo?> documentInfo(String uri) async {
    final id = documentIds[uri];
    if (id == null) return null;
    return SafDocumentInfo(
      uri: uri,
      documentId: id,
      name: p.basename(id),
      lastModified: 0,
      size: 0,
    );
  }

  @override
  Future<String?> readTreeFile({
    required String treeUri,
    required String documentId,
  }) async => documents[documentId];
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('dartia_access');
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  test('with All files access the project is read by real path', () async {
    final folder = Directory(p.join(root.path, 'projects', 'notes'))
      ..createSync(recursive: true);
    File(p.join(folder.path, 'main.dart'))
        .writeAsStringSync("import 'module.dart';\n\nvoid main() {}\n");
    File(p.join(folder.path, 'module.dart'))
        .writeAsStringSync("String greet() => 'hi';\n");
    const uri = 'content://com.android.externalstorage.documents/document/'
        'primary%3Aprojects%2Fnotes%2Fmain.dart';

    final access = StorageAccess(
      saf: _FakeSaf(
        allFiles: true,
        realPaths: {
          uri: p.join(folder.path, 'main.dart'),
        },
      ),
    );

    final choice = await access.forDocument(uri: uri, entryName: 'main.dart');
    expect(choice.kind, ProjectAccessKind.allFiles);
    expect(choice.entryPath, 'main.dart');
    expect(choice.root, folder.path);

    final project = await loadProject(
      entryName: choice.entryPath,
      entryContent: File(p.join(folder.path, 'main.dart')).readAsStringSync(),
      readFile: choice.read,
    );
    expect(project.files.keys, <String>['main.dart', 'module.dart']);
  });

  test('without it, a granted folder is read by document id', () async {
    const tree = SafTree(
      uri: 'content://com.android.externalstorage.documents/tree/'
          'primary%3Aprojects',
      documentId: 'primary:projects',
      name: 'projects',
    );
    const entryUri = 'content://com.android.externalstorage.documents/'
        'document/primary%3Aprojects%2Fnotes%2Fmain.dart';

    final access = StorageAccess(
      saf: _FakeSaf(
        trees: {entryUri: tree},
        documentIds: {entryUri: 'primary:projects/notes/main.dart'},
        documents: {
          'primary:projects/notes/module.dart': "String greet() => 'hi';\n",
        },
      ),
    );

    final choice = await access.forDocument(uri: entryUri, entryName: 'main.dart');
    expect(choice.kind, ProjectAccessKind.tree);
    expect(choice.entryPath, 'notes/main.dart');
    expect(choice.canFollowImports, isTrue);

    final project = await loadProject(
      entryName: choice.entryPath,
      entryContent: "import 'module.dart';\n\nvoid main() {}\n",
      readFile: choice.read,
    );
    expect(project.files.keys, <String>['notes/main.dart', 'notes/module.dart']);
    expect(project.missing, isEmpty);
  });

  test('with neither, the document is all there is', () async {
    final access = StorageAccess(saf: _FakeSaf());
    final choice = await access.forDocument(
      uri: 'content://com.android.externalstorage.documents/document/'
          'primary%3Aprojects%2Fmain.dart',
      entryName: 'main.dart',
    );
    expect(choice.kind, ProjectAccessKind.documentOnly);
    expect(choice.canFollowImports, isFalse);
    expect(await choice.read('module.dart'), isNull);
  });

  test('a granted folder that does not hold the file is not used', () async {
    const tree = SafTree(
      uri: 'content://tree/primary%3Aother',
      documentId: 'primary:other',
      name: 'other',
    );
    const entryUri = 'content://document/primary%3Aprojects%2Fmain.dart';
    final access = StorageAccess(
      saf: _FakeSaf(
        trees: {entryUri: tree},
        documentIds: {entryUri: 'primary:projects/main.dart'},
      ),
    );
    final choice = await access.forDocument(uri: entryUri, entryName: 'main.dart');
    expect(choice.kind, ProjectAccessKind.documentOnly);
  });

  test('the caps hold for a project read from a granted folder', () async {
    const tree = SafTree(
      uri: 'content://tree/primary%3Aprojects',
      documentId: 'primary:projects',
      name: 'projects',
    );
    const entryUri = 'content://document/primary%3Aprojects%2Fmain.dart';
    final access = StorageAccess(
      saf: _FakeSaf(
        trees: {entryUri: tree},
        documentIds: {entryUri: 'primary:projects/main.dart'},
        documents: {'primary:projects/big.dart': 'x' * 4096},
      ),
    );
    final choice = await access.forDocument(uri: entryUri, entryName: 'main.dart');
    final reader = LimitedReader(
      read: choice.read,
      limits: const ProjectLimits(maxFileBytes: 1024),
    );
    expect(() => reader.call('big.dart'), throwsA(isA<ProjectReadStop>()));
  });
}
