import 'package:material_ui/material_ui.dart';

import '../services/export_service.dart';
import '../services/file_service.dart';

/// What the files screen hands back to the editor.
sealed class FilesScreenResult {
  const FilesScreenResult();
}

/// Open the app's copy of a file that is already on disk.
final class OpenStoredFile extends FilesScreenResult {
  const OpenStoredFile(this.file);

  final OpenedFile file;
}

/// Start a new file. It gets a path the first time it is saved.
final class CreateNewFile extends FilesScreenResult {
  const CreateNewFile(this.name);

  final String name;
}

/// The files the app owns, newest first.
///
/// Without this screen the editor had no way back to a file it had already
/// imported: the only entry point was the system picker, which imported a
/// second copy of whatever was picked. Everything the editor has written is
/// listed here, and tapping one opens that exact file.
class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    required this.fileService,
    this.exportService = const ExportService(),
  });

  final FileService fileService;
  final ExportService exportService;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  List<StoredFile> _files = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final files = await widget.fileService.listFiles();
      if (!mounted) return;
      setState(() {
        _files = files;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not read your files: $error';
      });
    }
  }

  Future<void> _openFromDevice() async {
    final OpenedFile? opened;
    try {
      opened = await widget.fileService.pickAndOpen();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not open that file: $error');
      return;
    }
    if (opened == null || !mounted) return;
    Navigator.of(context).pop<FilesScreenResult>(OpenStoredFile(opened));
  }

  Future<void> _open(StoredFile stored) async {
    final OpenedFile opened;
    try {
      opened = await widget.fileService.openStored(stored.path);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not open ${stored.name}: $error');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop<FilesScreenResult>(OpenStoredFile(opened));
  }

  void _createNew() {
    final taken = <String>{for (final file in _files) file.name};
    var counter = 1;
    while (taken.contains('untitled$counter.dart')) {
      counter++;
    }
    Navigator.of(context)
        .pop<FilesScreenResult>(CreateNewFile('untitled$counter.dart'));
  }

  Future<void> _share(StoredFile stored) async {
    try {
      await widget.exportService.shareFile(
        path: stored.path,
        name: stored.name,
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not share ${stored.name}: $error');
    }
  }

  Future<void> _delete(StoredFile stored) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete file?'),
        content: Text(
          '"${stored.name}" will be removed from the app. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.fileService.delete(stored.path);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not delete ${stored.name}: $error');
      return;
    }
    if (!mounted) return;
    await _load();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Files'),
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_open),
            tooltip: 'Open from device',
            onPressed: _openFromDevice,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createNew,
        icon: const Icon(Icons.add),
        label: const Text('New file'),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error, textAlign: TextAlign.center),
        ),
      );
    }
    if (_files.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No files yet.\nOpen one from your device, or start a new file.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: _files.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final stored = _files[index];
        return ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(stored.name),
          subtitle: Text(
            '${_formatDate(stored.modified)} · ${_formatSize(stored.size)}',
          ),
          onTap: () => _open(stored),
          trailing: PopupMenuButton<String>(
            tooltip: 'File actions',
            onSelected: (value) {
              if (value == 'share') _share(stored);
              if (value == 'delete') _delete(stored);
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(value: 'share', child: Text('Share')),
              PopupMenuItem<String>(value: 'delete', child: Text('Delete')),
            ],
          ),
        );
      },
    );
  }
}

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDate(DateTime date) {
  final local = date.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${_monthNames[local.month - 1]} ${local.year}, $hour:$minute';
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kilobytes = bytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  return '${(kilobytes / 1024).toStringAsFixed(1)} MB';
}
