import 'package:flutter/services.dart';

/// A document that lives outside the app, addressed by its `content://` URI.
class SafDocument {
  const SafDocument({
    required this.uri,
    required this.name,
    required this.content,
  });

  final String uri;
  final String name;
  final String content;
}

/// A folder the user granted, which covers every file under it.
class SafTree {
  const SafTree({
    required this.uri,
    required this.documentId,
    required this.name,
  });

  /// The `content://` URI of the granted folder.
  final String uri;

  /// The folder's document id, e.g. `primary:projects/notes`.
  final String documentId;

  final String name;
}

/// One thing inside a granted folder.
class SafEntry {
  const SafEntry({
    required this.name,
    required this.uri,
    required this.documentId,
    required this.isDirectory,
    required this.lastModified,
    required this.size,
  });

  final String name;
  final String uri;
  final String documentId;
  final bool isDirectory;

  /// Milliseconds since the epoch, or 0 when the provider does not say.
  final int lastModified;

  /// Bytes, or 0 when the provider does not say.
  final int size;
}

/// What the system says about one document.
class SafDocumentInfo {
  const SafDocumentInfo({
    required this.uri,
    required this.documentId,
    required this.name,
    required this.lastModified,
    required this.size,
  });

  final String uri;

  /// The document id, e.g. `primary:projects/main.dart`.
  final String documentId;

  final String? name;
  final int lastModified;
  final int size;
}

/// Why a document could not be read or written.
enum SafReason {
  /// The app may no longer touch this document: the grant was revoked, or the
  /// provider stopped honouring it.
  denied,

  /// The document is not there any more: deleted, moved, or the card holding
  /// it is gone.
  gone,

  /// Anything else the provider reported.
  failed,
}

/// A document the app can no longer reach, with a reason the UI can act on.
class SafUnavailable implements Exception {
  const SafUnavailable(this.reason, this.message);

  final SafReason reason;
  final String message;

  @override
  String toString() => message;
}

/// Edits a file where the user keeps it, through the Storage Access Framework.
///
/// The picking and the reading happen in the Android side of the app
/// (`MainActivity`), because Dart cannot open a `content://` URI itself. What
/// this class adds is the shape the editor works with, and one exception type
/// that says whether the document is gone or simply out of reach.
class SafService {
  SafService({this.channel = const MethodChannel('dartia/saf')});

  final MethodChannel channel;

  /// Opens the system picker on any document and returns it, or null when the
  /// user backs out.
  Future<SafDocument?> open() => _pickDocument('openDocument');

  /// Asks the system where to create a new document, and returns it empty.
  Future<SafDocument?> create({required String suggestedName}) =>
      _pickDocument('createDocument', <String, Object?>{'name': suggestedName});

  /// Reads the document again, e.g. after the app came back to the front.
  Future<String> read(String uri) async {
    try {
      return await channel.invokeMethod<String>(
            'readDocument',
            <String, Object?>{'uri': uri},
          ) ??
          '';
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      throw const SafUnavailable(
        SafReason.failed,
        'This build cannot open documents.',
      );
    }
  }

  /// Writes [content] over the document, in place.
  Future<void> write(String uri, String content) async {
    try {
      await channel.invokeMethod<void>('writeDocument', <String, Object?>{
        'uri': uri,
        'content': content,
      });
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      throw const SafUnavailable(
        SafReason.failed,
        'This build cannot save documents.',
      );
    }
  }

  /// Whether this build may read the storage by path, without a picker.
  ///
  /// True with "All files access" on Android 11 and newer, and with the old
  /// storage permission before it.
  Future<bool> allFilesAccess() async {
    try {
      return await channel.invokeMethod<bool>('allFilesAccess') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Opens the settings screen that grants [allFilesAccess].
  ///
  /// Only ever called because the user tapped: the app never leaves itself.
  Future<bool> openAllFilesSettings() async {
    try {
      return await channel.invokeMethod<bool>('openAllFilesSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The real path behind a document URI, or null when the document has none
  /// (a cloud provider, or a document inside a provider that is not storage).
  Future<String?> realPath(String uri) async {
    try {
      return await channel.invokeMethod<String>('realPath', <String, Object?>{
        'uri': uri,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// The document id and the timestamps of [uri], or null when it cannot be
  /// read at all.
  Future<SafDocumentInfo?> documentInfo(String uri) async {
    try {
      final raw = await channel.invokeMethod<Map<Object?, Object?>>(
        'documentInfo',
        <String, Object?>{'uri': uri},
      );
      if (raw == null) return null;
      final documentId = raw['documentId'];
      if (documentId is! String || documentId.isEmpty) return null;
      final name = raw['name'];
      return SafDocumentInfo(
        uri: uri,
        documentId: documentId,
        name: name is String ? name : null,
        lastModified: _asInt(raw['lastModified']),
        size: _asInt(raw['size']),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Asks the user for a folder, and returns the grant.
  ///
  /// [nearUri] is a document inside the folder the picker should open at.
  Future<SafTree?> openTree({String? nearUri}) async {
    final raw = await _pick('openTree', <String, Object?>{
      if (nearUri != null) 'nearUri': nearUri,
    });
    if (raw == null) return null;
    final uri = raw['uri'];
    final documentId = raw['documentId'];
    if (uri is! String || uri.isEmpty) return null;
    if (documentId is! String || documentId.isEmpty) return null;
    final name = raw['name'];
    return SafTree(
      uri: uri,
      documentId: documentId,
      name: name is String && name.isNotEmpty ? name : documentId,
    );
  }

  /// The granted folder that holds [uri], or null when none does.
  Future<SafTree?> treeFor(String uri) async {
    try {
      final raw = await channel.invokeMethod<Map<Object?, Object?>>(
        'treeFor',
        <String, Object?>{'uri': uri},
      );
      if (raw == null) return null;
      final treeUri = raw['uri'];
      final documentId = raw['documentId'];
      if (treeUri is! String || treeUri.isEmpty) return null;
      if (documentId is! String || documentId.isEmpty) return null;
      return SafTree(uri: treeUri, documentId: documentId, name: documentId);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Reads a document inside a granted folder by its document id.
  Future<String?> readTreeFile({
    required String treeUri,
    required String documentId,
  }) async {
    try {
      return await channel.invokeMethod<String>('readTreeFile', <String, Object?>{
        'treeUri': treeUri,
        'documentId': documentId,
      });
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      return null;
    }
  }

  /// The entries of one folder inside a granted folder.
  Future<List<SafEntry>> children({
    required String treeUri,
    String? documentId,
  }) async {
    try {
      final raw = await channel.invokeMethod<List<Object?>>(
        'children',
        <String, Object?>{
          'treeUri': treeUri,
          if (documentId != null) 'documentId': documentId,
        },
      );
      if (raw == null) return const <SafEntry>[];
      final entries = <SafEntry>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final uri = item['uri'];
        final name = item['name'];
        final id = item['documentId'];
        if (uri is! String || name is! String || id is! String) continue;
        entries.add(
          SafEntry(
            name: name,
            uri: uri,
            documentId: id,
            isDirectory: item['isDirectory'] == true,
            lastModified: _asInt(item['lastModified']),
            size: _asInt(item['size']),
          ),
        );
      }
      return entries;
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      return const <SafEntry>[];
    }
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  /// Whether the persisted grant on [uri] is still in place.
  Future<bool> hasPermission(String uri) async {
    try {
      return await channel.invokeMethod<bool>(
            'hasPermission',
            <String, Object?>{'uri': uri},
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Gives the grant back, when the user closes a document for good.
  Future<void> releasePermission(String uri) async {
    try {
      await channel.invokeMethod<void>('releasePermission', <String, Object?>{
        'uri': uri,
      });
    } on PlatformException {
      // Nothing to release, or nothing that can be released.
    } on MissingPluginException {
      // Same.
    }
  }

  Future<Map<Object?, Object?>?> _pick(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await channel.invokeMethod<Map<Object?, Object?>>(
        method,
        arguments,
      );
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      throw const SafUnavailable(
        SafReason.failed,
        'This build cannot open documents.',
      );
    }
  }

  Future<SafDocument?> _pickDocument(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      final raw = await _pick(method, arguments);
      if (raw == null) return null;
      final uri = raw['uri'];
      if (uri is! String || uri.isEmpty) return null;
      final name = raw['name'];
      final content = raw['content'];
      return SafDocument(
        uri: uri,
        name: name is String && name.isNotEmpty ? name : 'document.dart',
        content: content is String ? content : '',
      );
    } on SafUnavailable {
      rethrow;
    } on PlatformException catch (error) {
      throw SafUnavailable(_reason(error.code), _message(error));
    } on MissingPluginException {
      throw const SafUnavailable(
        SafReason.failed,
        'This build cannot open documents.',
      );
    }
  }

  static SafReason _reason(String? code) {
    switch (code) {
      case 'denied':
        return SafReason.denied;
      case 'gone':
        return SafReason.gone;
      default:
        return SafReason.failed;
    }
  }

  static String _message(PlatformException error) =>
      error.message ?? 'The document could not be reached.';
}
