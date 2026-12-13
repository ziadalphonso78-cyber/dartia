import 'package:material_ui/material_ui.dart';

import '../models/editor_file.dart';

/// The open files, in order, with the active one underlined.
///
/// The row scrolls sideways when there are more tabs than width, and the tab
/// that becomes active is scrolled into view: a file opened from a finding or
/// from a project would otherwise be open behind a tab nobody can see.
class FileTabBar extends StatefulWidget {
  const FileTabBar({
    super.key,
    required this.files,
    required this.activeIndex,
    required this.onSelect,
    required this.onClose,
    required this.onAdd,
    this.trailing,
  });

  final List<EditorFile> files;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onClose;
  final VoidCallback onAdd;

  /// Shown to the right of the tabs, before the add button: the caret's
  /// position lives here so the toolbar has the whole width for its buttons.
  final Widget? trailing;

  @override
  State<FileTabBar> createState() => _FileTabBarState();
}

class _FileTabBarState extends State<FileTabBar> {
  /// One key per tab, so the active tab can be scrolled into view.
  final Map<EditorFile, GlobalKey> _tabKeys =
      <EditorFile, GlobalKey>{}.cast<EditorFile, GlobalKey>();

  GlobalKey _keyFor(EditorFile file) =>
      _tabKeys.putIfAbsent(file, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
  }

  @override
  void didUpdateWidget(FileTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex ||
        oldWidget.files.length != widget.files.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
    }
  }

  void _revealActive() {
    if (!mounted) return;
    final index = widget.activeIndex;
    if (index < 0 || index >= widget.files.length) return;
    final context = _tabKeys[widget.files[index]]?.currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: const Duration(milliseconds: 120),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 40,
      color: theme.colorScheme.surfaceContainerHigh,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < widget.files.length; i++)
                    _tab(theme, i),
                ],
              ),
            ),
          ),
          if (widget.trailing != null) widget.trailing!,
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New file',
            onPressed: widget.onAdd,
          ),
        ],
      ),
    );
  }

  Widget _tab(ThemeData theme, int i) {
    final file = widget.files[i];
    final selected = i == widget.activeIndex;
    return KeyedSubtree(
      key: _keyFor(file),
      child: InkWell(
        onTap: () => widget.onSelect(i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.surface : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: selected
                    ? theme.colorScheme.primary
                    : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A document the user keeps outside the app says so: saving
              // writes over their own file, not a copy.
              if (file.isExternal) ...[
                Icon(
                  Icons.folder_outlined,
                  size: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
              ValueListenableBuilder<bool>(
                valueListenable: file.isDirty,
                builder: (context, dirty, _) => Text(
                  dirty ? '${file.name} •' : file.name,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => widget.onClose(i),
                child: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
