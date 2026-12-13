import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/editor_file.dart';
import '../services/dart_runner.dart';
import '../services/export_service.dart';
import '../services/file_service.dart';
import '../services/session_store.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/editor_toolbar.dart';
import '../widgets/file_tab_bar.dart';
import '../widgets/run_sheet.dart';
import '../widgets/symbol_bar.dart';
import 'files_screen.dart';
import 'terminal_screen.dart';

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

  /// The code field's focus, so the toolbar can hand focus back after moving
  /// the caret or inserting a symbol.
  final FocusNode _editorFocus = FocusNode();

  final TextEditingController _searchField = TextEditingController();
  bool _searchOpen = false;
  String _searchQuery = '';
  List<int> _matches = const [];
  int _matchIndex = 0;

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
    _searchField.addListener(_runSearch);
    unawaited(_restoreSession());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionSaveTimer?.cancel();
    _searchField.dispose();
    _editorFocus.dispose();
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
        final offset = tab.cursor > opened.content.length
            ? opened.content.length
            : tab.cursor;
        if (offset > 0) {
          file.controller.selection = TextSelection.collapsed(offset: offset);
        }
        restored.add(file);
      } catch (_) {
        // The file was deleted or is unreadable; leave the tab out.
      }
    }
    if (!mounted || restored.isEmpty) return;

    final restoredActiveIndex = _clampIndex(
      session.activeIndex,
      restored.length,
    );
    final replaced = List<EditorFile>.of(_files);
    setState(() {
      for (final file in replaced) {
        _detach(file);
      }
      _files
        ..clear()
        ..addAll(restored);
      for (final file in _files) {
        _attach(file);
      }
      _activeIndex = restoredActiveIndex;
    });
    _disposeAfterFrame(replaced);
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
      await _sessionStore.save(Session(tabs: tabs, activeIndex: activeIndex));
    } catch (_) {
      // Remembering the session is a convenience; failing to write it must
      // never interrupt editing. The next change tries again.
    }
  }

  /// Frees tabs that are no longer open, once the frame that removed them has
  /// been built. Disposing a controller while a field still shows it throws.
  void _disposeAfterFrame(List<EditorFile> files) {
    if (files.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final file in files) {
        file.dispose();
      }
    });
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
  void _openAsTab({
    required String name,
    required String content,
    String? path,
  }) {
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
      final removed = <EditorFile>[];
      setState(() {
        final removedIndex = _files.indexOf(file);
        if (removedIndex < 0) return;
        _detach(file);
        _files.removeAt(removedIndex);
        removed.add(file);
        // Closing a tab before the active one shifts everything after it
        // down, so the active index has to follow the file, not the position.
        if (removedIndex < _activeIndex) {
          _activeIndex -= 1;
        }
        if (_files.isEmpty) {
          final replacement = EditorFile(
            name: 'untitled${_untitledCount++}.dart',
          );
          _attach(replacement);
          _files.add(replacement);
          _activeIndex = 0;
        } else if (_activeIndex >= _files.length) {
          _activeIndex = _files.length - 1;
        }
      });
      _disposeAfterFrame(removed);
      _syncDirty();
      if (_searchOpen) _runSearch();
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
    _openAsTab(name: opened.name, content: opened.content, path: opened.path);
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

  /// Writes the buffer to a new file the user names, and keeps editing that
  /// new file. The old file stays as it was.
  Future<void> _saveActiveFileAs() async {
    final file = _active;
    final name = await _askForFileName(file.name);
    if (name == null || !mounted) return;
    final content = file.content;
    final String path;
    try {
      path = await _fileService.save(content: content, suggestedName: name);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not save $name: $error');
      return;
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      // The saved name can differ from what was typed (a " (2)" suffix when
      // the name is taken), so the tab shows the name that was written.
      file.name = p.basename(path);
      file.path = path;
      file.markSaved(content);
    });
    _showMessage('Saved as $path');
    unawaited(_saveSession());
  }

  Future<String?> _askForFileName(String current) async {
    return showDialog<String>(
      context: context,
      builder: (context) => _FileNameDialog(initialName: current),
    );
  }

  /// Reads the file back from disk, throwing away edits in the buffer.
  Future<void> _reloadActiveFile() async {
    final file = _active;
    final path = file.path;
    if (path == null) {
      _showMessage('${file.name} has never been saved.');
      return;
    }
    if (file.isDirty.value) {
      final discard = await _confirmDiscard(file.name);
      if (discard != true || !mounted) return;
    }
    final String content;
    try {
      content = await _fileService.readFile(path);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not reload ${file.name}: $error');
      return;
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      file.controller.value = TextEditingValue(
        text: content,
        selection: const TextSelection.collapsed(offset: 0),
      );
      file.markSaved(content);
    });
    _showMessage('Reloaded ${file.name}');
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

  /// The scratch panel. It keeps nothing, so it is a route rather than a tab:
  /// leaving it throws the buffer away, which is what it promises.
  Future<void> _openTerminal() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => TerminalScreen(runner: _dartRunner),
      ),
    );
  }

  void _moveCaret(int delta) {
    final controller = _active.controller;
    final text = controller.text;
    var offset = controller.selection.baseOffset;
    if (offset < 0) offset = 0;
    var next = offset + delta;
    if (next < 0) next = 0;
    if (next > text.length) next = text.length;
    controller.selection = TextSelection.collapsed(offset: next);
    _editorFocus.requestFocus();
  }

  void _insertSymbol(String text) {
    _active.controller.insertAtCursor(text);
    _editorFocus.requestFocus();
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    _runSearch();
  }

  void _closeSearch() {
    _searchField.clear();
    setState(() {
      _searchOpen = false;
      _searchQuery = '';
      _matches = const [];
      _matchIndex = 0;
    });
  }

  /// Finds every occurrence of the search text in the active buffer.
  void _runSearch() {
    final query = _searchField.text;
    final text = _active.controller.text;
    final matches = <int>[];
    if (query.isNotEmpty) {
      final haystack = text.toLowerCase();
      final needle = query.toLowerCase();
      var index = haystack.indexOf(needle);
      while (index != -1) {
        matches.add(index);
        index = haystack.indexOf(needle, index + needle.length);
      }
    }
    final previousIndex = _matchIndex;
    final nextIndex = matches.isEmpty
        ? 0
        : (previousIndex >= matches.length
              ? matches.length - 1
              : previousIndex);
    setState(() {
      _searchQuery = query;
      _matches = matches;
      _matchIndex = nextIndex;
    });
    if (matches.isNotEmpty) _selectMatch(nextIndex);
  }

  void _selectMatch(int index) {
    if (index < 0 || index >= _matches.length) return;
    final start = _matches[index];
    final end = start + _searchQuery.length;
    _active.controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );
    _editorFocus.requestFocus();
  }

  void _nextMatch() {
    if (_matches.isEmpty) return;
    setState(() => _matchIndex = (_matchIndex + 1) % _matches.length);
    _selectMatch(_matchIndex);
  }

  void _previousMatch() {
    if (_matches.isEmpty) return;
    setState(() {
      _matchIndex = (_matchIndex - 1 + _matches.length) % _matches.length;
    });
    _selectMatch(_matchIndex);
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _onMenuSelected(String value) {
    switch (value) {
      case 'new':
        _addFile();
      case 'open':
        unawaited(_showFiles());
      case 'open-saf':
        unawaited(_openFile());
      case 'save':
        unawaited(_saveActiveFile());
      case 'save-as':
        unawaited(_saveActiveFileAs());
      case 'reload':
        unawaited(_reloadActiveFile());
      case 'share':
        unawaited(_exportActiveFile());
      case 'terminal':
        unawaited(_openTerminal());
      case 'close':
        unawaited(_closeFile(_activeIndex));
    }
  }

  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.only(left: 12, right: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchField,
              autofocus: true,
              style: const TextStyle(fontSize: 14),
              decoration: const InputDecoration(
                hintText: 'Find in file',
                isDense: true,
                border: InputBorder.none,
              ),
            ),
          ),
          Text(
            _matches.isEmpty ? '0/0' : '${_matchIndex + 1}/${_matches.length}',
            style: theme.textTheme.labelMedium,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up),
            tooltip: 'Previous match',
            visualDensity: VisualDensity.compact,
            onPressed: _matches.isEmpty ? null : _previousMatch,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down),
            tooltip: 'Next match',
            visualDensity: VisualDensity.compact,
            onPressed: _matches.isEmpty ? null : _nextMatch,
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close search',
            visualDensity: VisualDensity.compact,
            onPressed: _closeSearch,
          ),
        ],
      ),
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
          title: const Text('Dartia'),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.menu),
              tooltip: 'File',
              onSelected: _onMenuSelected,
              itemBuilder: (context) => const [
                PopupMenuItem<String>(
                  value: 'new',
                  child: ListTile(
                    leading: Icon(Icons.note_add_outlined),
                    title: Text('New'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'open',
                  child: ListTile(
                    leading: Icon(Icons.folder_outlined),
                    title: Text('Open'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'open-saf',
                  child: ListTile(
                    leading: Icon(Icons.folder_open),
                    title: Text('Open (SAF)'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'save',
                  child: ListTile(
                    leading: Icon(Icons.save_outlined),
                    title: Text('Save'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'save-as',
                  child: ListTile(
                    leading: Icon(Icons.save_as_outlined),
                    title: Text('Save As'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'reload',
                  child: ListTile(
                    leading: Icon(Icons.refresh),
                    title: Text('Reload'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'share',
                  child: ListTile(
                    leading: Icon(Icons.ios_share),
                    title: Text('Share'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'terminal',
                  child: ListTile(
                    leading: Icon(Icons.terminal),
                    title: Text('Terminal'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'close',
                  child: ListTile(
                    leading: Icon(Icons.tab_unselected),
                    title: Text('Close'),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            FileTabBar(
              files: _files,
              activeIndex: _activeIndex,
              onSelect: (i) {
                setState(() => _activeIndex = i);
                if (_searchOpen) _runSearch();
              },
              onClose: _closeFile,
              onAdd: _addFile,
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey(_active),
                child: CodeEditorField(
                  controller: _active.controller,
                  focusNode: _editorFocus,
                  undoController: _active.undoHistory,
                ),
              ),
            ),
            if (_searchOpen) _buildSearchBar(context),
            EditorToolbar(
              controller: _active.controller,
              undoHistory: _active.undoHistory,
              onUndo: () => _active.undoHistory.undo(),
              onRedo: () => _active.undoHistory.redo(),
              onFind: _openSearch,
              onCaretLeft: () => _moveCaret(-1),
              onCaretRight: () => _moveCaret(1),
              onSave: _saveActiveFile,
              onRun: _runActiveFile,
              onCloseTab: () => _closeFile(_activeIndex),
            ),
            SymbolBar(onInsert: _insertSymbol),
          ],
        ),
      ),
    );
  }
}

/// Asks for the name a copy is saved under.
class _FileNameDialog extends StatefulWidget {
  const _FileNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_FileNameDialog> createState() => _FileNameDialogState();
}

class _FileNameDialogState extends State<_FileNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save as'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'File name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final text = _controller.text.trim();
            Navigator.pop(context, text.isEmpty ? null : text);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
