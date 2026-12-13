import 'package:material_ui/material_ui.dart';

import '../services/dart_code_controller.dart';

/// Represents a single open file (tab) in the editor.
///
/// Holds its own [DartCodeController] so cursor position, selection and
/// undo history are preserved when the user switches between tabs.
class EditorFile {
  EditorFile({required this.name, String content = '', this.path, this.uri})
    : _savedText = content,
      controller = DartCodeController(text: content) {
    controller.addListener(_onChanged);
  }

  /// Display name shown in the tab bar, e.g. "main.dart".
  String name;

  /// Absolute path on disk, or null if this file has never been saved or is
  /// not a file the app owns.
  String? path;

  /// The `content://` URI of a document the user keeps outside the app, or
  /// null for the app's own files. When it is set, the document itself is the
  /// file: saving writes to it, and there is no copy in the app.
  String? uri;

  /// Whether this tab edits a document outside the app.
  bool get isExternal => uri != null;

  /// Text editing controller with Dart syntax highlighting attached.
  final DartCodeController controller;

  /// Undo history for this tab's buffer.
  ///
  /// It lives with the file, not with the widget, so switching tabs and coming
  /// back does not throw the history away.
  final UndoHistoryController undoHistory = UndoHistoryController();

  /// When true the buffer cannot be edited by accident: the field refuses
  /// input, and the toolbar says so.
  bool readOnly = false;

  /// Whether the text differs from what was last saved or loaded.
  final ValueNotifier<bool> isDirty = ValueNotifier(false);

  /// The text as it exists on disk: the loaded content, or what the last
  /// successful save wrote.
  String _savedText;

  String get content => controller.text;

  /// [TextEditingController] notifies for selection and composing changes as
  /// well as text changes, so the dirty flag is derived from the text rather
  /// than set on every notification. That keeps it honest in both directions:
  /// moving the cursor does not make a saved file look edited, and undoing
  /// back to the saved text clears the flag again.
  void _onChanged() {
    final dirty = controller.text != _savedText;
    if (isDirty.value != dirty) {
      isDirty.value = dirty;
    }
  }

  /// Records [savedContent] as the text now on disk. Pass the content that was
  /// actually written, not the live buffer: if the user typed during the save
  /// the file is still dirty afterwards.
  void markSaved(String savedContent) {
    _savedText = savedContent;
    _onChanged();
  }

  void dispose() {
    controller.removeListener(_onChanged);
    controller.dispose();
    undoHistory.dispose();
    isDirty.dispose();
  }
}
