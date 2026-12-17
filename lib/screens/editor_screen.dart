import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../lint/compiler_errors.dart';
import '../lint/lint_engine.dart';
import '../lint/lint_finding.dart';
import '../lint/lint_project.dart';
import '../models/editor_file.dart';
import '../services/bracket_matcher.dart';
import '../services/dart_formatter.dart';
import '../services/dart_snippets.dart';
import '../services/dart_runner.dart';
import '../services/debug_session.dart';
import '../services/relay_project.dart';
import '../services/terminal_commands.dart';
import 'debug_session_screen.dart';
import '../services/dart_syntax_highlighter.dart';
import '../services/editor_settings.dart';
import '../services/export_service.dart';
import '../services/file_service.dart';
import '../services/project_bundler.dart';
import '../services/project_reader.dart';
import '../services/project_source.dart';
import '../services/relay_project.dart';
import '../services/relay_runner.dart';
import '../services/storage_access.dart';
import '../services/saf_service.dart';
import '../services/session_store.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/editor_toolbar.dart';
import '../widgets/file_tab_bar.dart';
import '../widgets/lint_panel.dart';
import '../widgets/run_sheet.dart';
import '../widgets/symbol_bar.dart';
import '../widgets/tree_file_picker.dart';
import 'files_screen.dart';
import 'terminal_beta_screen.dart';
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
    this.settingsStore,
    this.safService,
    this.storageAccess,
    this.relayRunner,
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

  /// Overridable so tests do not touch app storage for the editor settings.
  final SettingsStore? settingsStore;

  /// Overridable so tests can open and save documents without the system
  /// picker.
  final SafService? safService;

  /// Overridable so tests can decide how a project's files are reached without
  /// a device's storage underneath.
  final StorageAccess? storageAccess;

  /// Overridable so tests can run a project through a relay without one. The
  /// app builds one from the address in the settings.
  final RelayRunner? relayRunner;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final FileService _fileService = widget.fileService ?? FileService();
  late final SessionStore _sessionStore = widget.sessionStore ?? SessionStore();
  late final DartRunner _dartRunner = widget.dartRunner ?? DartRunner();
  late final SettingsStore _settingsStore =
      widget.settingsStore ?? SettingsStore();
  late final SafService _safService = widget.safService ?? SafService();
  late final StorageAccess _storageAccess =
      widget.storageAccess ?? StorageAccess();
  EditorSettings _settings = const EditorSettings();

  final List<EditorFile> _files = [
    EditorFile(name: 'main.dart', content: _welcomeSnippet),
  ];

  /// Tabs whose close is already being confirmed. A double tap on the close
  /// button used to stack two dialogs and then discard a second file that was
  /// never chosen, so the second tap is ignored while the first is pending.
  final Set<EditorFile> _closing = <EditorFile>{};

  /// Names of outside documents whose text came back as an app-owned tab
  /// because the document itself was gone or out of reach.
  final List<String> _recoveredExternal = <String>[];

  /// True when any open file has unsaved edits; drives the back-button guard.
  final ValueNotifier<bool> _anyDirty = ValueNotifier<bool>(false);

  /// The code field's focus, so the toolbar can hand focus back after moving
  /// the caret or inserting a symbol.
  final FocusNode _editorFocus = FocusNode();

  final TextEditingController _searchField = TextEditingController();
  final TextEditingController _replaceField = TextEditingController();
  bool _searchOpen = false;
  String _searchQuery = '';
  List<int> _matches = const [];
  int _matchIndex = 0;

  int _activeIndex = 0;
  int _untitledCount = 1;
  bool _autosaveInProgress = false;
  Timer? _sessionSaveTimer;

  /// The last check of the project, and the timer that schedules the next one.
  ///
  /// Checking waits for typing to stop, so a keystroke does not start a check
  /// the next keystroke makes stale.
  LintReport? _lint;
  Timer? _lintTimer;
  int _lintGeneration = 0;

  /// What the last run's compiler said, as findings on the files and lines that
  /// produced them. Cleared as soon as the code is edited, so a fixed error
  /// does not stay on screen.
  List<LintFinding> _runFindings = const <LintFinding>[];

  /// Whether the editor has already offered to read the folder an outside
  /// document lives in. It offers once, and then leaves it to the menu.
  bool _askedForProjectAccess = false;

  /// Set while the user is in the system settings turning "All files access"
  /// on, so coming back to the app can pick it up.
  bool _awaitingAllFilesAccess = false;

  EditorFile get _active => _files[_activeIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach(_files.first);
    _searchField.addListener(_runSearch);
    unawaited(_loadSettings());
    unawaited(_restoreSession());
    _scheduleLint();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionSaveTimer?.cancel();
    _lintTimer?.cancel();
    _searchField.dispose();
    _replaceField.dispose();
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
    file.controller.addListener(_onEdited);
  }

  void _detach(EditorFile file) {
    file.isDirty.removeListener(_syncDirty);
    file.controller.removeListener(_scheduleSessionSave);
    file.controller.removeListener(_onEdited);
  }

  /// The code changed, so the last run's errors are no longer about this text.
  void _onEdited() {
    if (_runFindings.isNotEmpty) {
      setState(() {
        _runFindings = const <LintFinding>[];
      });
    }
    _scheduleLint();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // From here the process can be killed without another chance to ask, so
      // write every dirty file to the copy the app owns, then record which
      // tabs were open and where the caret was.
      unawaited(_autosaveAndRemember());
      return;
    }
    if (state == AppLifecycleState.resumed && _awaitingAllFilesAccess) {
      // The user went to the settings screen for this; coming back is the
      // moment to find out whether it worked.
      unawaited(_pickUpAllFilesAccess());
    }
  }

  /// Checks "All files access" again after the user came back from settings.
  Future<void> _pickUpAllFilesAccess() async {
    final granted = await _storageAccess.hasAllFilesAccess();
    if (!mounted) return;
    _awaitingAllFilesAccess = false;
    if (granted) {
      _showMessage('All files access is on: imports are read from the folder.');
      _scheduleLint();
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
        final uri = tab.uri;
        if (uri != null) {
          final file = await _restoreExternalTab(tab, uri);
          if (file != null) restored.add(file);
          continue;
        }
        final path = tab.path;
        if (path == null) continue;
        final opened = await _fileService.openStored(path);
        final file = EditorFile(
          name: opened.name,
          content: opened.content,
          path: opened.path,
        );
        file.controller.setTheme(
          DartHighlightTheme.byName(_settings.styleName),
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

  Future<void> _loadSettings() async {
    final settings = await _settingsStore.load();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _applyStyle();
    });
  }

  /// Gives every open buffer the current palette.
  void _applyStyle() {
    final theme = DartHighlightTheme.byName(_settings.styleName);
    for (final file in _files) {
      file.controller.setTheme(theme);
    }
  }

  Future<void> _updateSettings(EditorSettings next) async {
    setState(() {
      _settings = next;
      _applyStyle();
    });
    try {
      await _settingsStore.save(next);
    } catch (_) {
      // Losing a preference is not worth interrupting the editor over.
    }
  }

  void _scheduleSessionSave() {
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_saveSession());
    });
  }

  /// Brings back a tab that edits a document outside the app.
  ///
  /// Three things can have happened to it: it is still reachable (with or
  /// without unsaved edits kept in a draft), the app lost its permission, or
  /// the file is gone. The first opens the document, the other two keep the
  /// draft as an app-owned tab, because the text is the user's work even when
  /// the file it came from is not reachable any more.
  Future<EditorFile?> _restoreExternalTab(SessionTab tab, String uri) async {
    final name = tab.name ?? 'document.dart';
    final draft = await _fileService.readDraft(uri);
    String? content;
    var reachable = false;
    if (await _safService.hasPermission(uri)) {
      try {
        content = await _safService.read(uri);
        reachable = true;
      } on SafUnavailable {
        reachable = false;
      }
    }
    if (reachable && content != null) {
      final file = EditorFile(name: name, content: draft ?? content, uri: uri);
      file.markSaved(content);
      file.controller.setTheme(DartHighlightTheme.byName(_settings.styleName));
      final offset = tab.cursor > file.content.length
          ? file.content.length
          : tab.cursor;
      if (offset > 0) {
        file.controller.selection = TextSelection.collapsed(offset: offset);
      }
      return file;
    }
    if (draft == null) return null;
    // Not reachable: the work becomes an app-owned file so it cannot vanish.
    final file = EditorFile(name: name, content: draft);
    file.markSaved('');
    file.controller.setTheme(DartHighlightTheme.byName(_settings.styleName));
    _recoveredExternal.add(name);
    return file;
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
      final uri = file.uri;
      if (path == null && uri == null) continue;
      if (identical(file, _active)) activeIndex = tabs.length;
      final offset = file.controller.selection.baseOffset;
      tabs.add(
        SessionTab(
          path: uri == null ? path : null,
          uri: uri,
          name: uri == null ? null : file.name,
          cursor: offset < 0 ? 0 : offset,
        ),
      );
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
    file.controller.setTheme(DartHighlightTheme.byName(_settings.styleName));
    _attach(file);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
    unawaited(_saveSession());
  }

  /// Starts a new file under a name the user types, instead of dropping an
  /// "untitled1.dart" on them and leaving the naming for later.
  Future<void> _newFileNamed() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _FileNameDialog(
        initialName: 'untitled$_untitledCount.dart',
        title: 'New file',
        confirmLabel: 'Create',
      ),
    );
    if (name == null || !mounted) return;
    if (_files.any((file) => file.name == name)) {
      _showMessage('"$name" is already open.');
      return;
    }
    if (await _fileService.nameTaken(name)) {
      if (!mounted) return;
      _showMessage('"$name" already exists. Open it instead.');
      return;
    }
    if (!mounted) return;
    _openAsTab(name: name, content: '');
  }

  /// Renames the active file: the file on disk and the open tab, so the tab
  /// keeps its text, its history and its place in the session.
  Future<void> _renameActiveFile() async {
    final file = _active;
    if (file.isExternal) {
      _showMessage(
        '${file.name} lives in its own folder. Rename it there, then open it '
        'again.',
      );
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _FileNameDialog(
        initialName: file.name,
        title: 'Rename',
        confirmLabel: 'Rename',
      ),
    );
    if (name == null || !mounted) return;
    if (name == file.name) return;
    if (_files.any((other) => other.name == name)) {
      _showMessage('"$name" is already open.');
      return;
    }
    if (await _fileService.nameTaken(name)) {
      if (!mounted) return;
      _showMessage('"$name" already exists. Pick another name.');
      return;
    }
    final path = file.path;
    if (path == null) {
      // Never saved: only the tab's name changes.
      setState(() => file.name = name);
      return;
    }
    final String renamed;
    try {
      renamed = await _fileService.rename(path: path, newName: name);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not rename ${file.name}: $error');
      return;
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      file.path = renamed;
      file.name = name;
    });
    _showMessage('Renamed to $name');
    unawaited(_saveSession());
  }

  /// Adds a file that came from the files screen or the device picker.
  void _openAsTab({
    required String name,
    required String content,
    String? path,
    String? uri,
    String? projectPath,
    bool externalPath = false,
  }) {
    final file = EditorFile(name: name, content: content, path: path, uri: uri);
    file.projectPath = projectPath;
    file.externalPath = externalPath;
    file.controller.setTheme(DartHighlightTheme.byName(_settings.styleName));
    _attach(file);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
    _syncDirty();
    unawaited(_saveSession());
    _scheduleLint();
  }

  Future<void> _closeFile(int index) async {
    if (index < 0 || index >= _files.length) return;
    _unfoldAll();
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
      for (final file in removed) {
        final uri = file.uri;
        if (uri == null) continue;
        // Closing the tab is the end of the app's interest in the document:
        // its draft goes, and so does the permission it was holding.
        unawaited(_fileService.deleteDraft(uri));
        unawaited(_safService.releasePermission(uri));
      }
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

  /// Opens a document where the user keeps it, and edits it there.
  ///
  /// Nothing is copied: the tab holds the document's URI, and Save writes over
  /// that document. If the app already has a tab on it, that tab comes forward
  /// instead of a second one being opened on the same file.
  Future<void> _openDocumentOutsideApp() async {
    final SafDocument? document;
    try {
      document = await _safService.open();
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    if (document == null || !mounted) return;

    final open = _tabForUri(document.uri);
    if (open != null) {
      setState(() => _activeIndex = _files.indexOf(open));
      _showMessage('${open.name} is already open.');
      return;
    }

    // Edits kept from a run that ended without saving win over the file on
    // disk: that text is the user's work, and the document never got it.
    final draft = await _fileService.readDraft(document.uri);
    if (!mounted) return;
    _addExternalTab(
      document: document,
      content: draft ?? document.content,
      restoredDraft: draft != null && draft != document.content,
    );
  }

  /// Creates a new document in a folder the user picks, and edits it there.
  Future<void> _newDocumentOutsideApp() async {
    final SafDocument? document;
    try {
      document = await _safService.create(
        suggestedName: 'untitled$_untitledCount.dart',
      );
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    if (document == null || !mounted) return;
    final open = _tabForUri(document.uri);
    if (open != null) {
      setState(() => _activeIndex = _files.indexOf(open));
      return;
    }
    _addExternalTab(document: document, content: '');
    _showMessage('Created ${document.name} where you chose');
  }

  EditorFile? _tabForUri(String uri) {
    for (final file in _files) {
      if (file.uri == uri) return file;
    }
    return null;
  }

  void _addExternalTab({
    required SafDocument document,
    required String content,
    bool restoredDraft = false,
  }) {
    final file = EditorFile(
      name: document.name,
      content: content,
      uri: document.uri,
    );
    // The document's own text is the baseline: if a draft was restored the tab
    // is dirty, which is what it is.
    file.markSaved(restoredDraft ? document.content : content);
    file.controller.setTheme(DartHighlightTheme.byName(_settings.styleName));
    _attach(file);
    setState(() {
      _files.add(file);
      _activeIndex = _files.length - 1;
    });
    _syncDirty();
    if (restoredDraft) {
      _showMessage('Restored the unsaved changes to ${document.name}');
    }
    unawaited(_saveSession());
  }

  /// Writes an outside document in place, after asking.
  ///
  /// The ask is the point: this writes over a file the app does not own, in a
  /// folder the user chose, and there is no copy to fall back on.
  Future<void> _saveToDocument(EditorFile file) async {
    final uri = file.uri;
    if (uri == null) return;
    final confirmed = await _confirmExternalSave(file.name);
    if (confirmed != true || !mounted) return;
    final content = file.content;
    try {
      await _safService.write(uri, content);
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    await _fileService.deleteDraft(uri);
    if (!mounted || !_files.contains(file)) return;
    setState(() => file.markSaved(content));
    _showMessage('Saved ${file.name} in its own folder');
    unawaited(_saveSession());
  }

  Future<bool?> _confirmExternalSave(String name) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Write over the original?'),
        content: Text(
          '$name is a file you keep outside the app. Saving writes over it in '
          'its own folder.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Turns a failed document operation into something the user can act on.
  String _safMessage(SafUnavailable error) {
    switch (error.reason) {
      case SafReason.denied:
        return 'The app no longer has permission for that file. Open it again '
            'to give it access.';
      case SafReason.gone:
        return 'That file is not there any more: it was deleted or moved.';
      case SafReason.failed:
        return error.message;
    }
  }

  /// Reads an outside document back over the buffer.
  Future<void> _reloadExternal(EditorFile file) async {
    final uri = file.uri;
    if (uri == null) return;
    if (file.isDirty.value) {
      final discard = await _confirmDiscard(file.name);
      if (discard != true || !mounted) return;
    }
    final String content;
    try {
      content = await _safService.read(uri);
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    await _fileService.deleteDraft(uri);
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

  Future<void> _saveActiveFile() async {
    _unfoldAll();
    final file = _active;
    if (file.isExternal) {
      await _saveToDocument(file);
      return;
    }
    if (file.externalPath) {
      await _saveToRealPath(file);
      return;
    }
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

  /// Writes the buffer over the real file it came from.
  ///
  /// A failed write leaves the tab exactly as it was, still marked as edited:
  /// the text is the user's work, and losing it to a permission that was taken
  /// away would be worse than a save that did not happen.
  Future<void> _saveToRealPath(EditorFile file) async {
    final path = file.path;
    if (path == null) {
      _showMessage('${file.name} has no path to save to.');
      return;
    }
    final content = file.content;
    try {
      await File(path).writeAsString(content, flush: true);
    } on FileSystemException catch (error) {
      if (!mounted) return;
      final reason = error.osError?.message ?? error.message;
      _showMessage(
        'Could not save $path: $reason. Your changes are still in the tab.',
      );
      return;
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      file.markSaved(content);
    });
    _showMessage('Saved $path');
    unawaited(_saveSession());
  }

  /// Writes the buffer to a new file the user names, and keeps editing that
  /// new file. The old file stays as it was.
  Future<void> _saveActiveFileAs() async {
    _unfoldAll();
    final file = _active;
    if (file.isExternal) {
      await _saveDocumentAsCopy(file);
      return;
    }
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

  /// Saves an outside document as a new document, in a folder the user picks.
  ///
  /// The tab moves to the new document: that is what "save as" means, and
  /// leaving the tab pointing at the old file would write the next save over
  /// the file the user just saved away from.
  Future<void> _saveDocumentAsCopy(EditorFile file) async {
    final content = file.content;
    final SafDocument? created;
    try {
      created = await _safService.create(suggestedName: file.name);
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    if (created == null || !mounted) return;
    try {
      await _safService.write(created.uri, content);
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(_safMessage(error));
      return;
    }
    final previousUri = file.uri;
    if (previousUri != null) {
      await _fileService.deleteDraft(previousUri);
      unawaited(_safService.releasePermission(previousUri));
    }
    if (!mounted || !_files.contains(file)) return;
    setState(() {
      file.uri = created!.uri;
      file.name = created.name;
      file.markSaved(content);
    });
    _showMessage('Saved as ${created.name} where you chose');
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
    _unfoldAll();
    final file = _active;
    if (file.isExternal) {
      await _reloadExternal(file);
      return;
    }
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

  /// Hides the body of the block the caret is in, leaving a one-line marker.
  ///
  /// A folded tab cannot be edited (the marker is not the file's text), and
  /// every save, share or run unfolds first, so a marker never reaches a file.
  void _foldAtCaret() {
    final file = _active;
    final block = foldableBlockAt(
      file.controller.text,
      file.controller.selection.baseOffset,
    );
    if (block == null) {
      _showMessage('Nothing to fold here: put the caret inside a block.');
      return;
    }
    final lines = block.hiddenLines;
    final marker = ' ⋯ $lines ${lines == 1 ? "line" : "lines"} ⋯ ';
    final hidden = file.controller.text.substring(
      block.openOffset + 1,
      block.closeOffset,
    );
    setState(() {
      file.fold(
        start: block.openOffset + 1,
        end: block.closeOffset,
        marker: marker,
        hidden: hidden,
      );
    });
    _showMessage('Folded $lines ${lines == 1 ? "line" : "lines"}');
  }

  /// Puts every folded block in every tab back the way it was.
  void _unfoldAll() {
    var changed = false;
    for (final file in _files) {
      if (!file.hasFolds) continue;
      file.unfold();
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  /// Lists the ready-made Dart pieces and inserts the one that is tapped.
  Future<void> _showSnippets() async {
    final snippet = await showModalBottomSheet<DartSnippet>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final snippet in dartSnippets)
              ListTile(
                title: Text(snippet.label),
                subtitle: Text(
                  // The expanded first line, not the raw template: the
                  // placeholders are for the buffer, not for the list.
                  expandSnippet(snippet.body).text.split('\n').first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                onTap: () => Navigator.pop(context, snippet),
              ),
          ],
        ),
      ),
    );
    if (snippet == null || !mounted) return;
    _insertSnippet(snippet);
  }

  /// Puts [snippet] where the caret is, and selects its first placeholder so
  /// it can be typed over.
  void _insertSnippet(DartSnippet snippet) {
    final controller = _active.controller;
    final expanded = expandSnippet(snippet.body);
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    final text = controller.text.replaceRange(start, end, expanded.text);
    final caret = start + expanded.caretOffset;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: caret,
        extentOffset: caret + expanded.selectionLength,
      ),
    );
    _editorFocus.requestFocus();
  }

  /// Shares the active file with another app, which is the only way work gets
  /// out of the editor: the app's copies live in its own storage.
  ///
  /// An unsaved or edited file is written first, so what is shared is what is
  /// on screen.
  Future<void> _exportActiveFile() async {
    _unfoldAll();
    final file = _active;
    if (file.isExternal) {
      await _exportExternalFile(file);
      return;
    }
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
    // What runs must be what is in the file, not a folded view of it.
    _unfoldAll();
    final file = _active;
    // Read the buffer now: the tab may be closed while the project's files are
    // being read from disk.
    final name = file.name;
    final code = file.content;
    var resolved = await _resolveProject(file, code);
    if (!mounted) return;
    if (resolved.choice.kind == ProjectAccessKind.documentOnly &&
        resolved.project.missing.isNotEmpty) {
      final granted = await _offerProjectAccess(file);
      if (granted && mounted) {
        resolved = await _resolveProject(file, code);
        if (!mounted) return;
      }
    }
    if (!mounted) return;
    final bundle = bundleProject(resolved.project);
    final moduleReport = lintProject(_lintProjectOf(resolved.project));
    // A relay runs the project as files, packages and all; the shared service
    // compiles one merged file. The module checks stop either one.
    final relayUrl = _settings.relayUrl.trim();
    final RelayProject? relayProject;
    if (relayUrl.isEmpty) {
      relayProject = null;
    } else {
      final built = relayProjectOf(resolved.project, entryPath: name);
      final problem = relayProjectProblem(built);
      if (problem.isNotEmpty) {
        _showMessage(problem);
        return;
      }
      relayProject = built;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => RunSheet(
        fileName: name,
        code: code,
        bundle: bundle,
        moduleReport: moduleReport,
        runner: _dartRunner,
        relayRunner: relayUrl.isEmpty
            ? null
            : (widget.relayRunner ?? RelayRunner(baseUrl: relayUrl)),
        relayProject: relayProject,
        onResult: (result) => _recordRunErrors(name, result),
      ),
    );
  }

  /// The project a run sends: the open file plus every file it reaches through
  /// a relative import, with the open buffers winning over the copies on disk.
  /// The project the open file belongs to, and how its files were reached.
  ///
  /// A file the app owns is read from the app's folder. A document the user
  /// opened from the device is read from wherever the app may reach it: by real
  /// path with "All files access", through a granted folder, or not at all.
  Future<({ProjectSource project, ProjectReaderChoice choice})> _resolveProject(
    EditorFile entry,
    String entryContent,
  ) async {
    final uri = entry.uri;
    final ProjectReaderChoice choice;
    if (uri == null) {
      choice = ProjectReaderChoice(
        kind: ProjectAccessKind.appFolder,
        entryPath: entry.name,
        read: (path) async {
          // An open tab is the text the user is looking at, so it wins over the
          // copy on disk.
          for (final open in _files) {
            if (open.uri != null) continue;
            if (open.name == path) return open.unfoldedContent;
          }
          final stored = await _storedPathNamed(path);
          if (stored == null) return null;
          return _fileService.readFile(stored);
        },
      );
    } else {
      choice = await _storageAccess.forDocument(
        uri: uri,
        entryName: entry.name,
      );
    }

    // An open tab is the text the user is looking at, so it wins over the copy
    // on disk, whichever way the file is reached.
    Future<String?> readWithOpenTabs(String path) async {
      for (final open in _files) {
        final key = open.projectPath ?? open.name;
        if (key == path) return open.unfoldedContent;
      }
      return choice.read(path);
    }

    final limited = LimitedReader(
      read: readWithOpenTabs,
      entryContent: entryContent,
    );
    final project = await loadProject(
      entryName: choice.entryPath,
      entryContent: entryContent,
      entryUri: uri,
      readFile: limited.call,
    );
    return (project: project, choice: choice);
  }

  /// Offers to read the folder an outside document lives in, once.
  ///
  /// Nothing here opens the system settings on its own: the offer is a dialog,
  /// and the settings screen opens because the user tapped the button.
  Future<bool> _offerProjectAccess(EditorFile entry) async {
    final uri = entry.uri;
    if (uri == null || _askedForProjectAccess) return false;
    _askedForProjectAccess = true;

    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Read the files this one imports'),
        content: const SingleChildScrollView(
          child: Text(
            'This file is outside the app, so Dartia can only see this one '
            'file. To run it with the files it imports, it has to read the '
            'folder it lives in, and there are two ways to allow that.\n\n'
            'All files access lets the editor read any file by its path, with '
            'no folder picker. It only works in the APK downloaded from the '
            'GitHub release: Google Play does not grant it to a code editor.\n\n'
            "Or grant just this file's folder, which covers the files around "
            'it and nothing else.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('later'),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('folder'),
            child: const Text('Choose the folder'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('settings'),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );

    if (!mounted) return false;
    switch (choice) {
      case 'settings':
        final opened = await _storageAccess.openAllFilesSettings();
        if (mounted && opened) {
          _awaitingAllFilesAccess = true;
          _showMessage(
            'Turn on All files access for Dartia, then come back to the app.',
          );
        }
        return false;
      case 'folder':
        final tree = await _storageAccess.openTree(nearUri: uri);
        if (!mounted) return false;
        if (tree == null) return false;
        _showMessage('${tree.name}: the files in it are readable now.');
        return true;
    }
    return false;
  }

  /// The path of the app's own copy of a file, by name.
  Future<String?> _storedPathNamed(String name) async {
    try {
      for (final stored in await _fileService.listFiles()) {
        if (stored.name == name) return stored.path;
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// Checks the project a moment after typing stops.
  void _scheduleLint() {
    _lintTimer?.cancel();
    _lintTimer = Timer(const Duration(milliseconds: 700), () {
      unawaited(_refreshLint());
    });
  }

  /// Runs every rule over the project the open file belongs to.
  ///
  /// The check covers the files a run would send, not just the open tab: a name
  /// declared twice, or an import that points nowhere, is only visible across
  /// files.
  Future<LintReport> _refreshLint() async {
    final generation = ++_lintGeneration;
    final file = _active;
    final resolved = await _resolveProject(file, file.unfoldedContent);
    final report = lintProject(_lintProjectOf(resolved.project));
    if (mounted && generation == _lintGeneration) {
      setState(() {
        _lint = report;
      });
    }
    return report;
  }

  /// The project as the rules see it: the files a run would send, plus the ones
  /// an import named and the app could not read, so "not there" and "there but
  /// unreadable" stay different answers.
  LintProject _lintProjectOf(ProjectSource project) {
    return LintProject(
      entryName: project.entryName,
      files: {
        for (final entry in project.files.values)
          entry.path: LintFile(name: entry.path, content: entry.content),
      },
      unreadable: project.unreadable,
    );
  }

  /// Keeps the compiler's errors, already mapped to the files that produced
  /// them, so the problems panel can list them by file and open the line.
  void _recordRunErrors(String entryName, RunResult result) {
    final findings = result.error.trim().isEmpty
        ? const <LintFinding>[]
        : compilerFindings(result.error, entryName: entryName);
    if (!mounted) return;
    setState(() {
      _runFindings = findings;
    });
  }

  Future<void> _showProblems() async {
    final report = await _refreshLint();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => LintPanel(
        report: report,
        openFileName: _active.name,
        runFindings: _runFindings,
        onOpen: (finding) {
          Navigator.of(sheetContext).pop();
          unawaited(_openFinding(finding));
        },
      ),
    );
  }

  /// Opens the file a finding is in and puts the caret on its line.
  Future<void> _openFinding(LintFinding finding) async {
    var index = _files.indexWhere(
      (file) =>
          file.projectPath == finding.fileName || file.name == finding.fileName,
    );
    if (index < 0) {
      final path = await _storedPathNamed(finding.fileName);
      if (path == null) {
        if (!await _openFromProject(finding.fileName)) return;
      } else {
        final String content;
        try {
          content = await _fileService.readFile(path);
        } on Object catch (error) {
          if (!mounted) return;
          _showMessage('Could not open ${finding.fileName}: $error');
          return;
        }
        if (!mounted) return;
        _openAsTab(name: finding.fileName, content: content, path: path);
      }
      index = _files.indexWhere(
        (file) =>
            file.projectPath == finding.fileName ||
            file.name == finding.fileName,
      );
      if (index < 0) return;
    }
    final file = _files[index];
    if (file.hasFolds) file.unfold();
    if (!mounted) return;
    setState(() {
      _activeIndex = index;
    });
    final lines = file.controller.text.split('\n');
    var offset = 0;
    for (var i = 0; i < finding.line - 1 && i < lines.length; i++) {
      offset += lines[i].length + 1;
    }
    final lineLength = finding.line - 1 < lines.length
        ? lines[finding.line - 1].length
        : 0;
    final column = (finding.column - 1).clamp(0, lineLength).toInt();
    file.controller.selection = TextSelection.collapsed(
      offset: offset + column,
    );
    _editorFocus.requestFocus();
  }

  /// Opens a file of the project the editor is showing, when it is not a file
  /// the app owns.
  ///
  /// A file that lives in a folder the app only reads is opened to look at, not
  /// to edit: an edit in this tab would be a copy in the app rather than the
  /// file the project runs, so the tab says it is read only instead of
  /// pretending otherwise.
  Future<bool> _openFromProject(String name) async {
    final entry = _active;
    final resolved = await _resolveProject(entry, entry.unfoldedContent);
    if (!mounted) return false;
    final projectFile = resolved.project.files[name];
    if (projectFile == null) {
      _showMessage('$name is not open and has no saved copy.');
      return false;
    }
    final display = p.basename(name);
    // Where saving writes: the real file when the app holds "All files
    // access", the document's URI inside a granted folder otherwise. Either
    // way the tab edits the project's own file, not a copy.
    final choice = resolved.choice;
    final root = choice.root;
    if (choice.kind == ProjectAccessKind.allFiles && root != null) {
      _openAsTab(
        name: display,
        content: projectFile.content,
        path: p.join(root, name),
        projectPath: name,
        externalPath: true,
      );
      return true;
    }
    final tree = choice.tree;
    if (tree != null) {
      final safEntry = await _storageAccess.entryFor(tree, name);
      if (!mounted) return false;
      if (safEntry != null) {
        _openAsTab(
          name: display,
          content: projectFile.content,
          uri: safEntry.uri,
          projectPath: name,
        );
        return true;
      }
    }
    _openAsTab(name: display, content: projectFile.content, projectPath: name);
    _showMessage('Opened $name from this project.');
    return true;
  }

  /// Opens a folder the user grants, then one of the Dart files in it.
  Future<void> _openFolder() async {
    final SafTree? tree;
    try {
      tree = await _storageAccess.openTree();
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(error.message);
      return;
    }
    if (tree == null || !mounted) return;
    final granted = tree;

    final entry = await showModalBottomSheet<SafEntry>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) =>
          TreeFilePicker(storage: _storageAccess, tree: granted),
    );
    if (entry == null || !mounted) return;

    final String content;
    try {
      content = await _safService.read(entry.uri);
    } on SafUnavailable catch (error) {
      if (!mounted) return;
      _showMessage(error.message);
      return;
    }
    if (!mounted) return;
    final existing = _files.indexWhere((file) => file.uri == entry.uri);
    if (existing >= 0) {
      setState(() {
        _activeIndex = existing;
      });
      _showMessage('${entry.name} is already open.');
      return;
    }
    _openAsTab(name: entry.name, content: content, uri: entry.uri);
  }

  /// Says whether "All files access" is on, and offers the screen that turns
  /// it on.
  /// Asks for the address of the relay that runs whole projects.
  ///
  /// With an address set, Run sends the project's files and its pubspec to that
  /// relay instead of one merged file to the shared service. With the field
  /// empty the editor behaves exactly as it did before, which is what a device
  /// with no relay should do.
  Future<void> _askForRunnerAddress() async {
    final field = TextEditingController(text: _settings.relayUrl);
    final answer = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Runner address'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A relay runs a whole project, packages and all, on a machine '
                'of its own. Leave it empty to run through the shared service '
                'the way you always have.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: field,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  hintText: 'https://your-relay.onrender.com',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(''),
            child: const Text('Clear'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    field.dispose();
    if (answer == null || !mounted) return;
    if (answer.isNotEmpty && !answer.startsWith('http')) {
      _showMessage('That does not look like an address. It starts with https://');
      return;
    }
    await _updateSettings(_settings.copyWith(relayUrl: answer));
    if (!mounted) return;
    _showMessage(
      answer.isEmpty
          ? 'Runs go through the shared service again.'
          : 'Runs go through $answer.',
    );
  }

  Future<void> _showFilesAccess() async {
    final granted = await _storageAccess.hasAllFilesAccess();
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Files access'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                granted ? 'All files access: on' : 'All files access: off',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'With it on, a file that imports another one is read from the '
                'folder it lives in, with no folder picker and no question '
                'each time.',
              ),
              const SizedBox(height: 8),
              const Text(
                'It only works in the APK downloaded from the GitHub release. '
                'Google Play does not grant it to a code editor, so a Play '
                'build falls back to the folder you grant instead.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Without it, Dartia still runs a project through the folder '
                'grant: choose the folder once and the files in it are '
                'readable.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('close'),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('settings'),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (action != 'settings' || !mounted) return;
    final opened = await _storageAccess.openAllFilesSettings();
    if (!mounted || !opened) return;
    _awaitingAllFilesAccess = true;
    _showMessage(
      'Turn on All files access for Dartia, then come back to the app.',
    );
  }

  /// The problems button, carrying how many there are.
  Widget _problemsButton(BuildContext context) {
    final theme = Theme.of(context);
    final report = _lint;
    final errors = report?.errorCount ?? 0;
    // The badge counts everything the panel lists, the checks and what the last
    // run reported, so its number and the panel's first chip always agree.
    final count = (report?.total ?? 0) + _runFindings.length;
    final inFile =
        (report?.countIn(_active.name) ?? 0) +
        _runFindings
            .where((finding) => finding.fileName == _active.name)
            .length;
    // The badge carries the project's count, and says how much of it is in the
    // file on screen when the two differ.
    final label = count == 0
        ? ''
        : inFile == count
        ? '$count'
        : '$inFile/$count';
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.rule),
          tooltip: count == 0
              ? 'Problems'
              : 'Problems · $inFile in ${_active.name}, $count across the project',
          onPressed: () => unawaited(_showProblems()),
        ),
        if (count > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: errors > 0
                    ? theme.colorScheme.error
                    : theme.colorScheme.tertiary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontSize: 9,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// A shell running on this phone, on the other end of a pseudo terminal.
  /// The old terminal, which asks the run service, is untouched.
  Future<void> _openRealTerminal() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const TerminalBetaScreen()),
    );
  }

  /// The scratch panel. It keeps nothing, so it is a route rather than a tab:
  /// leaving it throws the buffer away, which is what it promises.
  Future<void> _openTerminal({EditorFile? file}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => TerminalScreen(
          runner: _dartRunner,
          initialCode: file?.controller.text,
          initialName: file?.name,
        ),
      ),
    );
  }

  /// The debugger on the tab that is open: its code, its errors, its input and
  /// its output, rather than a fresh buffer that knows nothing about the tab.
  Future<void> _openDebuggerForActiveTab() => _openTerminal(file: _active);

  /// A live session on the relay: the program stops where it is told to, and
  /// the buttons here move it. The files are the tab's own project — the tab
  /// itself and what it imports — and nothing else.
  Future<void> _openDebugSession() async {
    final file = _active;
    final relay = _settings.relayUrl.trim();
    if (relay.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Name a runner address first (Runner address…).'),
        ),
      );
      return;
    }
    final path = file.path;
    final files = <String, String>{};
    if (path != null) {
      final read = readProjectFiles(p.dirname(path), p.basename(path));
      if (read.problem == null) files.addAll(read.files);
    }
    // The tab as it stands on screen is what gets debugged, not the copy on
    // disk: an unsaved edit is still the line the program should stop on.
    files[file.name] = file.controller.text;
    final entry = file.name;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => DebugSessionScreen(
          relayUrl: relay,
          entry: entry,
          pubspec: pubspecNamingImports(packagesImportedBy(files)),
          files: files,
        ),
      ),
    );
  }

  /// Tidies the buffer in place: indentation from the braces, no trailing
  /// spaces, no runs of blank lines. The caret stays on the same line.
  void _formatActiveFile() {
    final file = _active;
    if (file.readOnly) {
      _showMessage('${file.name} is read only.');
      return;
    }
    final before = file.content;
    final after = DartFormatter.format(before);
    if (after == before) {
      _showMessage('Nothing to format.');
      return;
    }
    final caretLine = _lineOfOffset(
      before,
      file.controller.selection.baseOffset,
    );
    final offset = _offsetOfLine(after, caretLine);
    setState(() {
      file.controller.value = TextEditingValue(
        text: after,
        selection: TextSelection.collapsed(offset: offset),
      );
    });
    _showMessage('Formatted ${file.name}');
  }

  static int _lineOfOffset(String text, int offset) {
    if (offset <= 0) return 0;
    var line = 0;
    for (var i = 0; i < offset && i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  static int _offsetOfLine(String text, int line) {
    var current = 0;
    for (var i = 0; i < text.length; i++) {
      if (current == line) return i;
      if (text.codeUnitAt(i) == 0x0A) current++;
    }
    return text.length;
  }

  void _toggleReadOnly() {
    final file = _active;
    setState(() {
      file.readOnly = !file.readOnly;
    });
    _showMessage(
      file.readOnly
          ? '${file.name} is read only now'
          : '${file.name} can be edited again',
    );
  }

  void _toggleWordWrap() {
    unawaited(
      _updateSettings(_settings.copyWith(wordWrap: !_settings.wordWrap)),
    );
  }

  void _toggleMiniToolbar() {
    unawaited(
      _updateSettings(_settings.copyWith(miniToolbar: !_settings.miniToolbar)),
    );
  }

  Future<void> _pickStyle() async {
    final picked = await showDialog<DartHighlightTheme>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Code style'),
        children: [
          for (final theme in DartHighlightTheme.all)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, theme),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: theme.background,
                      border: Border.all(color: theme.keyword),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(theme.name),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    await _updateSettings(_settings.copyWith(styleName: picked.name));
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
    _replaceField.clear();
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

  /// Shares a document the app does not own by handing another app a copy of
  /// what is on screen, so sharing never writes over the user's file.
  Future<void> _exportExternalFile(EditorFile file) async {
    final String path;
    try {
      path = await _fileService.writeShareCopy(
        name: file.name,
        content: file.content,
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not share ${file.name}: $error');
      return;
    }
    try {
      await widget.exportService.shareFile(path: path, name: file.name);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not share ${file.name}: $error');
    }
  }

  /// Writes every dirty file to the copy the app owns. Called when the app is
  /// going to the background, where it can be killed at any moment.
  Future<void> _autosaveDirtyFiles() async {
    // A folded buffer is not the file's text: unfold before anything writes.
    _unfoldAll();
    if (_autosaveInProgress) return;
    _autosaveInProgress = true;
    try {
      for (final file in List<EditorFile>.of(_files)) {
        if (!file.isDirty.value) continue;
        final content = file.content;
        final uri = file.uri;
        if (uri != null) {
          // The document itself is the user's: saving it is their decision, so
          // the background copy goes to a draft instead. The tab stays dirty,
          // which is honest, and the text survives a kill.
          try {
            await _fileService.writeDraft(uri, content);
          } catch (error) {
            debugPrint('Draft failed for ${file.name}: $error');
          }
          continue;
        }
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

  /// One row of the file menu. A ListTile would be 56dp each, and this menu
  /// has fifteen entries; forty keeps the whole thing on one phone screen.
  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) {
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 12),
          // Flexible so a long label or a large system font shrinks instead of
          // overflowing the menu row.
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }

  void _onMenuSelected(String value) {
    switch (value) {
      case 'new':
        unawaited(_newFileNamed());
      case 'new-saf':
        unawaited(_newDocumentOutsideApp());
      case 'rename':
        unawaited(_renameActiveFile());
      case 'open':
        unawaited(_showFiles());
      case 'open-saf':
        unawaited(_openDocumentOutsideApp());
      case 'import':
        unawaited(_openFile());
      case 'save':
        unawaited(_saveActiveFile());
      case 'save-as':
        unawaited(_saveActiveFileAs());
      case 'reload':
        unawaited(_reloadActiveFile());
      case 'share':
        unawaited(_exportActiveFile());
      case 'format':
        _formatActiveFile();
      case 'snippets':
        unawaited(_showSnippets());
      case 'debugger':
        unawaited(_openDebuggerForActiveTab());
      case 'debug-session':
        unawaited(_openDebugSession());
      case 'problems':
        unawaited(_showProblems());
      case 'open-folder':
        unawaited(_openFolder());
      case 'files-access':
        unawaited(_showFilesAccess());
      case 'runner':
        unawaited(_askForRunnerAddress());
      case 'fold':
        if (_active.hasFolds) {
          _unfoldAll();
        } else {
          _foldAtCaret();
        }
      case 'word-wrap':
        _toggleWordWrap();
      case 'mini-toolbar':
        _toggleMiniToolbar();
      case 'read-only':
        _toggleReadOnly();
      case 'style':
        unawaited(_pickStyle());
      case 'terminal':
        unawaited(_openTerminal());
      case 'terminal-beta':
        unawaited(_openRealTerminal());
      case 'close':
        unawaited(_closeFile(_activeIndex));
    }
  }

  /// Replaces the match the editor is standing on, then finds again so the
  /// count and the next match reflect the new text.
  void _replaceCurrentMatch() {
    final query = _searchField.text;
    if (query.isEmpty || _matches.isEmpty) return;
    final index = _matchIndex < 0 || _matchIndex >= _matches.length
        ? 0
        : _matchIndex;
    final start = _matches[index];
    final text = _active.controller.text;
    final replacement = _replaceField.text;
    final updated = text.replaceRange(start, start + query.length, replacement);
    _active.controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
    _runSearch();
  }

  /// Replaces every match in one step, ignoring case like the search does.
  void _replaceAllMatches() {
    final query = _searchField.text;
    if (query.isEmpty) return;
    final text = _active.controller.text;
    final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
    final count = pattern.allMatches(text).length;
    if (count == 0) return;
    final updated = text.replaceAll(pattern, _replaceField.text);
    _active.controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(
        offset: updated.length < _active.controller.selection.baseOffset
            ? updated.length
            : _active.controller.selection.baseOffset,
      ),
    );
    _runSearch();
    _showMessage('Replaced $count ${count == 1 ? "match" : "matches"}');
  }

  /// Says the tab is showing folded blocks, and unfolds them on a tap: a tab
  /// that cannot be edited needs to explain itself and offer the way back.
  Widget _buildFoldBar(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: InkWell(
        onTap: _unfoldAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.unfold_more,
                size: 16,
                color: theme.colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Text(
                'Folded · tap to unfold',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.only(left: 12, right: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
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
                _matches.isEmpty
                    ? '0/0'
                    : '${_matchIndex + 1}/${_matches.length}',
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _replaceField,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    hintText: 'Replace with',
                    isDense: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.find_replace),
                tooltip: 'Replace',
                visualDensity: VisualDensity.compact,
                onPressed: _matches.isEmpty ? null : _replaceCurrentMatch,
              ),
              IconButton(
                icon: const Icon(Icons.change_circle_outlined),
                tooltip: 'Replace all',
                visualDensity: VisualDensity.compact,
                onPressed: _matches.isEmpty ? null : _replaceAllMatches,
              ),
            ],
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
            _problemsButton(context),
            PopupMenuButton<String>(
              icon: const Icon(Icons.menu),
              tooltip: 'File',
              onSelected: _onMenuSelected,
              itemBuilder: (context) => [
                _menuItem('new', Icons.note_add_outlined, 'New…'),
                _menuItem(
                  'new-saf',
                  Icons.create_new_folder_outlined,
                  'New in a folder…',
                ),
                _menuItem('open', Icons.folder_outlined, 'Open'),
                _menuItem(
                  'open-saf',
                  Icons.folder_open,
                  'Open a file anywhere…',
                ),
                _menuItem(
                  'open-folder',
                  Icons.folder_copy_outlined,
                  'Open a folder…',
                ),
                _menuItem(
                  'import',
                  Icons.file_download_outlined,
                  'Import a copy…',
                ),
                _menuItem('save', Icons.save_outlined, 'Save'),
                _menuItem('save-as', Icons.save_as_outlined, 'Save As…'),
                _menuItem('rename', Icons.drive_file_rename_outline, 'Rename…'),
                _menuItem('reload', Icons.refresh, 'Reload'),
                _menuItem('share', Icons.ios_share, 'Share'),
                _menuItem('format', Icons.format_align_left, 'Format'),
                _menuItem('snippets', Icons.notes, 'Snippets…'),
                _menuItem(
                  'debugger',
                  Icons.bug_report_outlined,
                  'Debugger for this tab',
                ),
                _menuItem(
                  'debug-session',
                  Icons.play_circle_outline,
                  'Debug session (relay)…',
                ),
                _menuItem('problems', Icons.rule, 'Problems…'),
                _menuItem(
                  'files-access',
                  Icons.shield_outlined,
                  'Files access…',
                ),
                _menuItem(
                  'runner',
                  Icons.dns_outlined,
                  'Runner address…',
                ),
                _menuItem(
                  'fold',
                  Icons.unfold_less,
                  _active.hasFolds ? 'Unfold' : 'Fold block',
                ),
                _menuItem(
                  'word-wrap',
                  Icons.wrap_text,
                  _settings.wordWrap ? 'Word wrap: on' : 'Word wrap: off',
                ),
                _menuItem(
                  'mini-toolbar',
                  Icons.vertical_distribute,
                  _settings.miniToolbar
                      ? 'Mini toolbar: on'
                      : 'Mini toolbar: off',
                ),
                _menuItem(
                  'read-only',
                  _active.readOnly ? Icons.lock : Icons.lock_open,
                  _active.readOnly ? 'Read only: on' : 'Read only: off',
                ),
                _menuItem('style', Icons.palette_outlined, 'Code style'),
                _menuItem('terminal', Icons.terminal, 'Terminal'),
                _menuItem(
                  'terminal-beta',
                  Icons.terminal_outlined,
                  'Terminal (Beta): a shell on this phone',
                ),
                _menuItem('close', Icons.tab_unselected, 'Close'),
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
                // Leaving a tab puts its folded blocks back, so no tab is ever
                // left holding a marker instead of its text.
                _unfoldAll();
                setState(() => _activeIndex = i);
                if (_searchOpen) _runSearch();
                _scheduleLint();
              },
              onClose: _closeFile,
              onAdd: _addFile,
              trailing: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // A locked tab says so where the code is, not only in the
                    // menu: a tap that does nothing needs an explanation on
                    // screen.
                    if (_active.readOnly) ...[
                      Icon(
                        Icons.lock,
                        size: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                    ],
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _active.controller,
                      builder: (context, value, _) => Text(
                        caretPositionLabel(value),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey(_active),
                child: CodeEditorField(
                  controller: _active.controller,
                  focusNode: _editorFocus,
                  undoController: _active.undoHistory,
                  wordWrap: _settings.wordWrap,
                  readOnly: _active.readOnly || _active.hasFolds,
                ),
              ),
            ),
            if (_searchOpen) _buildSearchBar(context),
            if (_active.hasFolds) _buildFoldBar(context),
            if (!_settings.miniToolbar) ...[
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
              SymbolBar(
                onInsert: _insertSymbol,
                onSnippets: () => unawaited(_showSnippets()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks for the name a copy is saved under.
class _FileNameDialog extends StatefulWidget {
  const _FileNameDialog({
    required this.initialName,
    this.title = 'Save as',
    this.confirmLabel = 'Save',
  });

  final String initialName;
  final String title;
  final String confirmLabel;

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
      title: Text(widget.title),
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
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
