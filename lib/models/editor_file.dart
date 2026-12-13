import 'package:material_ui/material_ui.dart';

import '../services/dart_code_controller.dart';

/// One folded block: the text that was hidden, and where its marker sits in the
/// buffer.
class Fold {
  const Fold({required this.start, required this.end, required this.hidden});

  /// Where the marker begins in the buffer.
  final int start;

  /// Where the marker ends in the buffer.
  final int end;

  /// The text the marker replaced.
  final String hidden;
}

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

  /// The path this file has inside the project it was opened from, e.g.
  /// `lib/app.dart`, or null when the tab was not opened from a project.
  ///
  /// It is what the project's imports are matched against, so an edit in this
  /// tab is the edit the run uses.
  String? projectPath;

  /// True when [path] is a real file on the device, outside the app's own
  /// folder: saving writes that file where it is.
  bool externalPath = false;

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

  /// Blocks folded in this tab.
  ///
  /// A fold replaces the block's body in the buffer with a one-line marker, so
  /// the text on screen is not the text of the file. That is why a folded tab
  /// is read-only and why everything that saves or runs first calls [unfold]:
  /// the marker must never reach the file.
  final List<Fold> folds = <Fold>[];

  /// True while a block is folded: the buffer holds a marker, not the file.
  bool _folding = false;

  /// The dirty state the tab had before the first fold.
  bool _dirtyBeforeFold = false;

  bool get hasFolds => folds.isNotEmpty;

  /// Replaces [start]..[end] of the buffer with [marker], remembering what was
  /// hidden.
  ///
  /// While a block is folded the tab reports the dirty state it had before, so
  /// hiding a block never looks like an edit and never hides a real one.
  void fold({
    required int start,
    required int end,
    required String marker,
    required String hidden,
  }) {
    if (!_folding) {
      _dirtyBeforeFold = isDirty.value;
      _folding = true;
    }
    folds.add(Fold(start: start, end: start + marker.length, hidden: hidden));
    controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, end, marker),
      selection: TextSelection.collapsed(offset: start),
    );
    isDirty.value = _dirtyBeforeFold;
  }

  /// Puts every hidden block back.
  void unfold() {
    if (folds.isEmpty) return;
    var text = controller.text;
    final ordered = List<Fold>.of(folds)
      ..sort((a, b) => b.start.compareTo(a.start));
    for (final fold in ordered) {
      if (fold.end > text.length) continue;
      text = text.replaceRange(fold.start, fold.end, fold.hidden);
    }
    folds.clear();
    _folding = false;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: controller.selection.baseOffset.clamp(0, text.length),
      ),
    );
    _onChanged();
  }

  /// The file's text with every folded block put back, without touching the
  /// buffer.
  ///
  /// A folded tab holds a marker where a block's text should be, so anything
  /// that reads the file as code (a run, a check) asks for this rather than
  /// [content]; otherwise the marker is read as if the user had typed it.
  String get unfoldedContent {
    if (folds.isEmpty) return controller.text;
    var text = controller.text;
    final ordered = List<Fold>.of(folds)
      ..sort((a, b) => b.start.compareTo(a.start));
    for (final fold in ordered) {
      if (fold.end > text.length) continue;
      text = text.replaceRange(fold.start, fold.end, fold.hidden);
    }
    return text;
  }

  /// The text in the buffer.
  String get content => controller.text;

  /// [TextEditingController] notifies for selection and composing changes as
  /// well as text changes, so the dirty flag is derived from the text rather
  /// than set on every notification. That keeps it honest in both directions:
  /// moving the cursor does not make a saved file look edited, and undoing
  /// back to the saved text clears the flag again.
  void _onChanged() {
    // A folded buffer is not the file's text, so it cannot be compared with it.
    final dirty = _folding ? _dirtyBeforeFold : controller.text != _savedText;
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
