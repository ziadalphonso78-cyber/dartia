import 'package:material_ui/material_ui.dart';

import '../services/saf_service.dart';
import '../services/storage_access.dart';

/// Picks a Dart file inside a folder the user granted.
///
/// It walks down only: the grant covers one folder and everything under it, so
/// there is nowhere above the root to go.
class TreeFilePicker extends StatefulWidget {
  const TreeFilePicker({super.key, required this.storage, required this.tree});

  final StorageAccess storage;
  final SafTree tree;

  @override
  State<TreeFilePicker> createState() => _TreeFilePickerState();
}

class _TreeFilePickerState extends State<TreeFilePicker> {
  final List<_Folder> _stack = <_Folder>[];
  List<SafEntry> _entries = const <SafEntry>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _stack.add(_Folder(id: widget.tree.documentId, name: widget.tree.name));
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await widget.storage.children(
        widget.tree,
        documentId: _stack.last.id,
      );
      if (!mounted) return;
      setState(() {
        _entries = entries
            .where(
              (entry) =>
                  entry.isDirectory || entry.name.toLowerCase().endsWith('.dart'),
            )
            .toList()
          ..sort((a, b) {
            if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        _loading = false;
      });
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.7,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_stack.length > 1)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Back',
                      onPressed: () {
                        setState(() {
                          _stack.removeLast();
                        });
                        _load();
                      },
                    ),
                  const Icon(Icons.folder_open, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _stack.last.name,
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                'Only .dart files are shown. The folder you granted is '
                'readable; nothing above it is.',
                style: theme.textTheme.bodySmall,
              ),
              const Divider(height: 1),
              Expanded(child: _body(theme)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(ThemeData theme) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(error, style: theme.textTheme.bodyMedium),
        ),
      );
    }
    if (_entries.isEmpty) {
      return Center(
        child: Text(
          'No .dart files in this folder.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(right: 8),
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final entry = _entries[index];
        return ListTile(
          dense: true,
          leading: Icon(
            entry.isDirectory ? Icons.folder_outlined : Icons.description_outlined,
            size: 20,
          ),
          title: Text(entry.name, overflow: TextOverflow.ellipsis),
          trailing: entry.isDirectory
              ? const Icon(Icons.chevron_right, size: 18)
              : null,
          onTap: () {
            if (entry.isDirectory) {
              setState(() {
                _stack.add(_Folder(id: entry.documentId, name: entry.name));
              });
              _load();
              return;
            }
            Navigator.of(context).pop(entry);
          },
        );
      },
    );
  }
}

class _Folder {
  const _Folder({required this.id, required this.name});

  final String id;
  final String name;
}
