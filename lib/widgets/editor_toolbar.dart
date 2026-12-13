import 'package:material_ui/material_ui.dart';

/// The strip under the code: undo, redo, find, caret movement, save, run and
/// closing the tab, with the caret's line and column on the right.
class EditorToolbar extends StatelessWidget {
  const EditorToolbar({
    super.key,
    required this.controller,
    required this.undoHistory,
    required this.onUndo,
    required this.onRedo,
    required this.onFind,
    required this.onCaretLeft,
    required this.onCaretRight,
    required this.onSave,
    required this.onRun,
    required this.onCloseTab,
  });

  final TextEditingController controller;
  final UndoHistoryController undoHistory;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onFind;
  final VoidCallback onCaretLeft;
  final VoidCallback onCaretRight;
  final VoidCallback onSave;
  final VoidCallback onRun;
  final VoidCallback onCloseTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ValueListenableBuilder<UndoHistoryValue>(
                    valueListenable: undoHistory,
                    builder: (context, value, _) => Row(
                      children: [
                        _button(
                          Icons.undo,
                          'Undo',
                          value.canUndo ? onUndo : null,
                        ),
                        _button(
                          Icons.redo,
                          'Redo',
                          value.canRedo ? onRedo : null,
                        ),
                      ],
                    ),
                  ),
                  _button(Icons.search, 'Find in file', onFind),
                  _button(Icons.keyboard_arrow_left, 'Caret left', onCaretLeft),
                  _button(
                    Icons.keyboard_arrow_right,
                    'Caret right',
                    onCaretRight,
                  ),
                  _button(Icons.save_outlined, 'Save', onSave),
                  _button(Icons.play_arrow, 'Run', onRun),
                  _button(Icons.close, 'Close tab', onCloseTab),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => Text(
                caretPositionLabel(value),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(IconData icon, String tooltip, VoidCallback? onPressed) {
    return IconButton(
      icon: Icon(icon, size: 20),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }
}

/// "Ln 4, Col 12" for the caret in [value], counting from 1 like every editor.
String caretPositionLabel(TextEditingValue value) {
  final offset = value.selection.baseOffset;
  if (offset < 0 || offset > value.text.length) return 'Ln 1, Col 1';
  var line = 1;
  var lineStart = 0;
  for (var i = 0; i < offset; i++) {
    if (value.text.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return 'Ln $line, Col ${offset - lineStart + 1}';
}
