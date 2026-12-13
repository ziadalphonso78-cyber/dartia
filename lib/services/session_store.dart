import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One tab as it was left: the file it edits, and where the caret was.
///
/// A tab is either one of the app's own files ([path]) or a document the user
/// keeps outside the app ([uri], with the [name] to show on the tab). The URI
/// is what makes the document still reachable after a restart: it is the
/// persisted grant, not a copy.
class SessionTab {
  const SessionTab({this.path, this.uri, this.name, required this.cursor});

  final String? path;
  final String? uri;
  final String? name;
  final int cursor;

  Map<String, Object?> toJson() => <String, Object?>{
    if (path != null) 'path': path,
    if (uri != null) 'uri': uri,
    if (name != null) 'name': name,
    'cursor': cursor,
  };

  static SessionTab? fromJson(Object? json) {
    if (json is! Map) return null;
    final path = json['path'];
    final uri = json['uri'];
    final hasPath = path is String && path.isNotEmpty;
    final hasUri = uri is String && uri.isNotEmpty;
    if (!hasPath && !hasUri) return null;
    final name = json['name'];
    final cursor = json['cursor'];
    return SessionTab(
      path: hasPath ? path : null,
      uri: hasUri ? uri : null,
      name: name is String && name.isNotEmpty ? name : null,
      cursor: cursor is int && cursor >= 0 ? cursor : 0,
    );
  }
}

/// The tabs that were open when the app was last closed.
class Session {
  const Session({required this.tabs, required this.activeIndex});

  final List<SessionTab> tabs;
  final int activeIndex;
}

/// Remembers which files were open, and where the caret was, across restarts.
///
/// It is a single small JSON file next to the edited files, written through a
/// temporary file and renamed, so a process killed mid-write leaves the
/// previous session intact instead of a half-written one.
class SessionStore {
  SessionStore({
    Future<Directory> Function()? documentsDirectory,
    this.editorDirectoryName = 'dartia',
    this.fileName = '.session.json',
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;
  final String editorDirectoryName;
  final String fileName;

  Future<File> _sessionFile() async {
    final base = await _documentsDirectory();
    final dir = Directory(p.join(base.path, editorDirectoryName));
    await dir.create(recursive: true);
    return File(p.join(dir.path, fileName));
  }

  /// The last session, or null when there is none (first launch) or it cannot
  /// be read.
  Future<Session?> load() async {
    try {
      final file = await _sessionFile();
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return null;
      final rawTabs = raw['tabs'];
      if (rawTabs is! List) return null;
      final tabs = <SessionTab>[
        for (final rawTab in rawTabs)
          if (SessionTab.fromJson(rawTab) case final SessionTab tab) tab,
      ];
      if (tabs.isEmpty) return null;
      final rawIndex = raw['activeIndex'];
      final activeIndex =
          rawIndex is int && rawIndex >= 0 && rawIndex < tabs.length
          ? rawIndex
          : 0;
      return Session(tabs: tabs, activeIndex: activeIndex);
    } catch (_) {
      // An unreadable session must never keep the editor from starting.
      return null;
    }
  }

  Future<void> save(Session session) async {
    final file = await _sessionFile();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode(<String, Object?>{
        'version': 1,
        'activeIndex': session.activeIndex,
        'tabs': <Object?>[for (final tab in session.tabs) tab.toJson()],
      }),
      flush: true,
    );
    await temp.rename(file.path);
  }

  Future<void> clear() async {
    final file = await _sessionFile();
    if (await file.exists()) await file.delete();
  }
}
