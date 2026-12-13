import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The editor choices that should still be there next time: the code style,
/// whether long lines wrap, and whether the bottom bars are hidden.
class EditorSettings {
  const EditorSettings({
    this.styleName = 'Dark',
    this.wordWrap = false,
    this.miniToolbar = false,
    this.relayUrl = '',
  });

  final String styleName;
  final bool wordWrap;
  final bool miniToolbar;

  /// The address of the relay that runs whole projects with their packages, or
  /// '' to run through the shared service the way it always did.
  final String relayUrl;

  EditorSettings copyWith({
    String? styleName,
    bool? wordWrap,
    bool? miniToolbar,
    String? relayUrl,
  }) {
    return EditorSettings(
      styleName: styleName ?? this.styleName,
      wordWrap: wordWrap ?? this.wordWrap,
      miniToolbar: miniToolbar ?? this.miniToolbar,
      relayUrl: relayUrl ?? this.relayUrl,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'styleName': styleName,
    'wordWrap': wordWrap,
    'miniToolbar': miniToolbar,
    'relayUrl': relayUrl,
  };

  static EditorSettings fromJson(Object? json) {
    if (json is! Map) return const EditorSettings();
    final styleName = json['styleName'];
    return EditorSettings(
      styleName: styleName is String && styleName.isNotEmpty
          ? styleName
          : 'Dark',
      wordWrap: json['wordWrap'] == true,
      miniToolbar: json['miniToolbar'] == true,
      relayUrl: json['relayUrl'] is String ? json['relayUrl'] as String : '',
    );
  }
}

/// Reads and writes [EditorSettings] next to the edited files.
///
/// Same rules as the session: a damaged or missing file falls back to the
/// defaults, and writing goes through a temporary file so a kill mid-write
/// cannot leave half a settings file behind.
class SettingsStore {
  SettingsStore({
    Future<Directory> Function()? documentsDirectory,
    this.editorDirectoryName = 'dartia',
    this.fileName = '.settings.json',
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;
  final String editorDirectoryName;
  final String fileName;

  Future<File> _file() async {
    final base = await _documentsDirectory();
    final dir = Directory(p.join(base.path, editorDirectoryName));
    await dir.create(recursive: true);
    return File(p.join(dir.path, fileName));
  }

  Future<EditorSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const EditorSettings();
      return EditorSettings.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      return const EditorSettings();
    }
  }

  Future<void> save(EditorSettings settings) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await temp.rename(file.path);
  }
}
