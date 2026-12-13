import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/editor_file.dart';
import '../services/dart_runner.dart';
import '../services/export_service.dart';
import '../services/file_service.dart';
import '../services/session_store.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/file_tab_bar.dart';
import '../widgets/run_sheet.dart';
import 'files_screen.dart';

const _welcomeSnippet = '''
void main() {
  print('Hello, Dart!');
}
''';

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.fileService,
    this.sessionStore,
    this.exportService = const ExportService(),
    this.dartRunner,
  });

  /// Overridable so tests can supply a service that does no file IO. The app
  /// uses the default [FileService].
  final FileService? fileService;

  /// Overridable so tests can supply a session without touching app storage.
  final SessionStore? sessionStore;

  /// Overridable so tests can see what would be shared without opening the
  /// system share sheet.
  final ExportService exportService;

  /// Overridable so tests can run the editor without reaching the network.
  final DartRunner? dartRunner;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final FileService _fileService = widget.fileService ?? FileService();
  late final SessionStore _sessionStore = widget.sessionStore ?? SessionStore();
  late final DartRunner _dartRunner = widget.dartRunner ?? DartRunner();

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
  Timer? _sessionSaveTimer;

  EditorFile get _active => _files[_activeIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach(_files.first);
    unawaited(_restoreSession());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionSaveTimer?.cancel();
    for (final file in _files) {
      _detach(file);
      file.dispose();
    }
    _anyDirty.dispose();
    super.dispose();
  }

  /// Listens for the two things the editor has to react to: whether a file is
  /// dirty, and where the caret is (the session remembers it across restarts).
  void _attach(EditorFile file) {
    file.isDirty.addListener(_syncDirty);
    file.controller.addListener(_scheduleSessionSave);
  }

  void _detach(EditorFile file) {
    file.isDirty.removeListener(_syncDirty);
    file.controller.removeListener(_scheduleSessionSave);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // From here the process can be killed without another chance to ask, so
      // write every dirty file to the copy the app owns, then record which
      // tabs were open and where the caret was.
      unawaited(_autosaveAndRemember());
    }
  }

  Future<void> _autosaveAndRemember() async {
    await _autosaveDirtyFiles();
    await _saveSession();
  }

  void _syncDirty() {
    final anyDirty = _files.any((file) => file.isDirty.value);
    if (_anyDirty.value != anyDirty) {
      _anyDirty.value = anyDirty;
    }
  }

  /// Reopens the tabs that were open when the app was last closed, at the
  /// caret position they were left at.
  ///
  /// Tabs whose file is gone are dropped rather than restored as an empty tab,
  /// so a deleted file cannot come back as a blank one.
  Future<void> _restoreSession() async {
    final Session? session;
    try {
      session = await _sessionStore.load();
    } catch (_) {
      return;
    }
    if (session == null) return;

    final restored = <EditorFile>[];
    for (final tab in session.tabs) {
      try {
        final opened = await _fileService.openStored(tab.path);
        final file = EditorFile(
          name: opened.name,
          content: opened.content,
          path: opened.path,
        );
        final offset =
            tab.cursor > opened.content.length ? opened.content.length : tab.cursor;
        if (offset > 0) {
          file.controller.selection = TextSelection.collapsed(offset: offset);
        }
        restored.add(file);
      } catch (_) {
        // The file was deleted or is unreadable; leave the tab out.
      }
    }
    if (!mounted || restored.isEmpty) return;

    final restoredActiveIndex = _clampIndex(session.activeIndex, restored.length);
    setState(() {
      for (final file in _files) {
        _detach(file);
        file.dispose();
      }
      _files
        ..clear()
        ..addAll(restored);
      for (final file in _files) {
        _attach(file);
      }
      _activeIndex = restoredActiveIndex;
    });
    _syncDirty();
  }

  void _scheduleSessionSave() {
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_saveSession());
    });
  }

  /// Records the open tabs and the caret position of each.
  ///
  /// A tab that has never been saved has no path to restore from; the autosave
  /// that runs before this on the way to the background gives it one.
  Future<void> _saveSession() async {
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = null;

    final tabs = <SessionTab>[];
    var activeIndex = 0;
    for (final file in _files) {
      final path = file.path;
      if (path == null) continue;
      if (identical(file, _active)) activeIndex = tabs.length;
      final offset = file.controller.selection.baseOffset;
      tabs.add(SessionTab(path: path, cursor: offset < 0 ? 0 : offset));
    }

    try {
      if (tabs.isEmpty) {
        await _sessionStore.clear();
        return;
      }
      await _sessionStore.save(
        Session(tabs: tabs, activeIndex: activeIndex),
      );
    } catch (_) {
      // Remembering the session is a convenience; failing to write it must
      // never interrupt editing. The next change tries again.
    }
  }

  static int _clampIndex(int index, int length) {
    if (index < 0) return 0;
    if (index >= length) return length - 1;
    return index;
  }

  void _addFile() {
    final file = EditorFile(name: 'untitled${_untitledCount++}.dart');
    _attach(file);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
    unawaited(_saveSession());
  }

  /// Adds a file that came from the files screen or the device picker.
  void _openAsTab({required String name, required String content, String? path}) {
    final file = EditorFile(name: name, content: content, path: path);
    _attach(file);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
    _syncDirty();
    unawaited(_saveSession());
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
        _detach(file);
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
          _attach(replacement);
          _files.add(replacement);
          _activeIndex = 0;
        } else if (_activeIndex >= _files.length) {
          _activeIndex = _files.length - 1;
        }
      });
      _syncDirty();
      unawaited(_saveSession());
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

  /// The files the app already owns. This is the way back to work from an
  /// earlier session; the device picker below only imports new files.
  Future<void> _showFiles() async {
    final result = await Navigator.of(context).push<FilesScreenResult>(
      MaterialPageRoute<FilesScreenResult>(
        builder: (context) => FilesScreen(
          fileService: _fileService,
          exportService: widget.exportService,
        ),
      ),
    );
    if (result == null || !mounted) return;
    switch (result) {
      case OpenStoredFile(file: final opened):
        _openAsTab(
          name: opened.name,
          content: opened.content,
          path: opened.path,
        );
        if (opened.reused) {
          _showMessage('Opened your copy of ${opened.name}');
        }
      case CreateNewFile(name: final name):
        _openAsTab(name: name, content: '');
    }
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
    _openAsTab(
      name: opened.name,
      content: opened.content,
      path: opened.path,
    );
    if (opened.reused) {
      _showMessage('Opened your copy of ${opened.name}');
    }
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
    // The file has a path now, so it can be reopened on the next launch.
    unawaited(_saveSession());
  }

  /// Shares the active file with another app, which is the only way work gets
  /// out of the editor: the app's copies live in its own storage.
  ///
  /// An unsaved or edited file is written first, so what is shared is what is
  /// on screen.
  Future<void> _exportActiveFile() async {
    final file = _active;
    final content = file.content;
    var path = file.path;

    if (path == null || file.isDirty.value) {
      try {
        path = await _fileService.save(
          content: content,
          path: path,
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
      unawaited(_saveSession());
    }

    try {
      await widget.exportService.shareFile(path: path, name: file.name);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not share ${file.name}: $error');
    }
  }

  /// Runs the code that is on screen.
  ///
  /// The buffer is sent, not the last saved file, so what runs is what is
  /// visible. Nothing is written to disk by running.
  Future<void> _runActiveFile() async {
    final file = _active;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => RunSheet(
        fileName: file.name,
        code: file.content,
        runner: _dartRunner,
      ),
    );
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
              icon: const Icon(Icons.play_arrow),
              tooltip: 'Run',
              visualDensity: VisualDensity.compact,
              onPressed: _runActiveFile,
            ),
            IconButton(
              icon: const Icon(Icons.folder_outlined),
              tooltip: 'Files',
              visualDensity: VisualDensity.compact,
              onPressed: _showFiles,
            ),
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Open file',
              visualDensity: VisualDensity.compact,
              onPressed: _openFile,
            ),
            IconButton(
              icon: const Icon(Icons.save),
              tooltip: 'Save',
              visualDensity: VisualDensity.compact,
              onPressed: _saveActiveFile,
            ),
            IconButton(
              icon: const Icon(Icons.ios_share),
              tooltip: 'Share',
              visualDensity: VisualDensity.compact,
              onPressed: _exportActiveFile,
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
