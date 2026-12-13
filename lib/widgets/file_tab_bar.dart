import 'package:material_ui/material_ui.dart';

import '../models/editor_file.dart';

class FileTabBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 40,
      color: theme.colorScheme.surfaceContainerHigh,
      child: Row(
        children: [
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: files.length,
              itemBuilder: (context, i) {
                final file = files[i];
                final selected = i == activeIndex;
                return InkWell(
                  onTap: () => onSelect(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: selected
                          ? theme.colorScheme.surface
                          : Colors.transparent,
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
                        // A document the user keeps outside the app says so:
                        // saving writes over their own file, not a copy.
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
                              fontWeight: selected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => onClose(i),
                          child: const Icon(Icons.close, size: 16),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (trailing != null) trailing!,
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New file',
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}
