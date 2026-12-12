import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/editor_file.dart';
import '../services/file_service.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/file_tab_bar.dart';

const _welcomeSnippet = '''
void main() {
  print('Hello, Dart!');
}
''';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, this.fileService});

  /// Overridable so tests can supply a service that does no file IO. The app
  /// uses the default [FileService].
  final FileService? fileService;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final FileService _fileService = widget.fileService ?? FileService();

  final List<EditorFile> _files = [
    EditorFile(name: 'main.dart', content: _welcomeSnippet),
  ];

  /// Tabs whose close is already being confirmed. A double tap on the close
  /// button used to stack two dialogs and then discard a second file that was
  /// never chosen, so the second tap is ignored while the first is pending.
  final Set<EditorFile> _closing = <EditorFile>{};

  /// True when any open file has unsaved edits; drives the back-button guard.
  final ValueNotifier<bool> _anyDirty = ValueNotifier<bool>(false);

  int _activeIndex = 0;
  int _untitledCount = 1;
  bool _autosaveInProgress = false;

  EditorFile get _active => _files[_activeIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _files.first.isDirty.addListener(_syncDirty);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final file in _files) {
      file.isDirty.removeListener(_syncDirty);
      file.dispose();
    }
    _anyDirty.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // From here the process can be killed without another chance to ask, so
      // write every dirty file to the copy the app owns.
      _autosaveDirtyFiles();
    }
  }

  void _syncDirty() {
    final anyDirty = _files.any((file) => file.isDirty.value);
    if (_anyDirty.value != anyDirty) {
      _anyDirty.value = anyDirty;
    }
  }

  void _addFile() {
    final file = EditorFile(name: 'untitled${_untitledCount++}.dart');
    file.isDirty.addListener(_syncDirty);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
  }

  Future<void> _closeFile(int index) async {
    if (index < 0 || index >= _files.length) return;
    final file = _files[index];
    if (!_closing.add(file)) return;
    try {
      if (file.isDirty.value) {
        final shouldClose = await _confirmDiscard(file.name);
        if (shouldClose != true || !mounted) return;
      }
      setState(() {
        final removedIndex = _files.indexOf(file);
        if (removedIndex < 0) return;
        file.isDirty.removeListener(_syncDirty);
        file.dispose();
        _files.removeAt(removedIndex);
        // Closing a tab before the active one shifts everything after it
        // down, so the active index has to follow the file, not the position.
        if (removedIndex < _activeIndex) {
          _activeIndex -= 1;
        }
        if (_files.isEmpty) {
          final replacement =
              EditorFile(name: 'untitled${_untitledCount++}.dart');
          replacement.isDirty.addListener(_syncDirty);
          _files.add(replacement);
          _activeIndex = 0;
        } else if (_activeIndex >= _files.length) {
          _activeIndex = _files.length - 1;
        }
      });
      _syncDirty();
    } finally {
      _closing.remove(file);
    }
  }

  Future<bool?> _confirmDiscard(String name) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: Text('"$name" has unsaved changes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
  }

  /// Confirmation for leaving the app with unsaved edits, shown by the
  /// [PopScope] below when the Android back button would discard work.
  Future<void> _confirmExit() async {
    final dirtyNames = [
      for (final file in _files)
        if (file.isDirty.value) file.name,
    ];
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: Text(
          dirtyNames.length == 1
              ? '"${dirtyNames.single}" has unsaved changes.'
              : '${dirtyNames.length} files have unsaved changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    await SystemNavigator.pop();
  }

  Future<void> _openFile() async {
    final OpenedFile? opened;
    try {
      opened = await _fileService.pickAndOpen();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not open that file: $error');
      return;
    }
    if (opened == null || !mounted) return;
    final file = EditorFile(
      name: opened.name,
      content: opened.content,
      path: opened.path,
    );
    file.isDirty.addListener(_syncDirty);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
  }

  Future<void> _saveActiveFile() async {
    final file = _active;
    final content = file.content;
    final String path;
    try {
      path = await _fileService.save(
        content: content,
        path: file.path,
        suggestedName: file.name,
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not save ${file.name}: $error');
      return;
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      file.path = path;
      file.markSaved(content);
    });
    _showMessage('Saved to $path');
  }

  /// Writes every dirty file to the copy the app owns. Called when the app is
  /// going to the background, where it can be killed at any moment.
  Future<void> _autosaveDirtyFiles() async {
    if (_autosaveInProgress) return;
    _autosaveInProgress = true;
    try {
      for (final file in List<EditorFile>.of(_files)) {
        if (!file.isDirty.value) continue;
        final content = file.content;
        try {
          final path = await _fileService.save(
            content: content,
            path: file.path,
            suggestedName: file.name,
          );
          if (!_files.contains(file)) continue;
          file.path = path;
          file.markSaved(content);
        } catch (error) {
          // The edits stay in the buffer and the tab stays dirty, so the user
          // still sees there is something unsaved when they come back.
          debugPrint('Autosave failed for ${file.name}: $error');
        }
      }
    } finally {
      _autosaveInProgress = false;
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _anyDirty,
      builder: (context, anyDirty, child) {
        return PopScope(
          canPop: !anyDirty,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _confirmExit();
          },
          child: child!,
        );
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dart Editor'),
          actions: [
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Open file',
              onPressed: _openFile,
            ),
            IconButton(
              icon: const Icon(Icons.save),
              tooltip: 'Save',
              onPressed: _saveActiveFile,
            ),
          ],
        ),
        body: Column(
          children: [
            FileTabBar(
              files: _files,
              activeIndex: _activeIndex,
              onSelect: (i) => setState(() => _activeIndex = i),
              onClose: _closeFile,
              onAdd: _addFile,
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey(_active),
                child: CodeEditorField(controller: _active.controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
