import 'package:material_ui/material_ui.dart';

import '../services/dart_code_controller.dart';
import '../services/dart_runner.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/run_outcome_view.dart';
import '../services/dart_snippets.dart';
import '../widgets/symbol_bar.dart';

/// A scratch panel: type Dart, run it, see what it printed, and feed a program
/// that reads from the keyboard.
///
/// Nothing here is kept. The code is not a file, it is not part of the session,
/// and each run starts from nothing on the service, so a program cannot see
/// what an earlier run did. The panel says that, because a terminal that looks
/// like it remembers would be a lie.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, this.runner, this.initialCode, this.initialName});

  /// Overridable so tests can run the terminal without reaching the network.
  final DartRunner? runner;

  /// The tab this debugger was opened on: its text, and the name it has there.
  /// Opening the debugger from a tab is opening the tab, not a fresh buffer.
  final String? initialCode;
  final String? initialName;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  static const String _starter = '''void main() {
  print('hi');
}
''';

  late final DartRunner _runner = widget.runner ?? DartRunner();
  late final DartCodeController _code =
      DartCodeController(text: widget.initialCode ?? _starter);
  final UndoHistoryController _undoHistory = UndoHistoryController();
  final FocusNode _focus = FocusNode();
  final TextEditingController _stdin = TextEditingController();

  RunOutcome? _outcome;
  bool _running = false;
  bool _hasRun = false;
  bool _stdinOpen = false;

  @override
  void dispose() {
    _code.dispose();
    _undoHistory.dispose();
    _focus.dispose();
    _stdin.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _hasRun = true;
    });
    final outcome = await _runner.run(_code.text, stdin: _stdin.text);
    if (!mounted) return;
    setState(() {
      _outcome = outcome;
      _running = false;
    });
  }

  void _clearOutput() {
    setState(() {
      _outcome = null;
      _hasRun = false;
    });
  }

  void _insertSymbol(String text) {
    _code.insertAtCursor(text);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initialName == null
              ? 'Debugger'
              : 'Debugger · ${widget.initialName}',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.play_arrow),
            tooltip: 'Run',
            onPressed: _running ? null : _run,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: theme.colorScheme.surfaceContainerHigh,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'كل تشغيل مستقل: مفيش حالة محفوظة بين التشغيلات، والكود هنا مش بيتحفظ في ملف.',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Each run starts fresh: nothing carries over, and nothing '
                  'here is saved to a file.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: CodeEditorField(
              controller: _code,
              focusNode: _focus,
              undoController: _undoHistory,
            ),
          ),
          if (_stdinOpen)
            Container(
              color: theme.colorScheme.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                controller: _stdin,
                maxLines: 3,
                minLines: 1,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: const InputDecoration(
                  labelText: 'stdin',
                  helperText: 'اللي البرنامج بيقراه من الكيبورد',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _stdinOpen = !_stdinOpen),
                icon: Icon(
                  _stdinOpen ? Icons.expand_more : Icons.expand_less,
                  size: 18,
                ),
                label: const Text('stdin'),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FilledButton.icon(
                  onPressed: _running ? null : _run,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Run'),
                ),
              ),
            ],
          ),
          const Divider(height: 1),
          Expanded(flex: 4, child: _buildOutput(context)),
          SymbolBar(onInsert: _insertSymbol, onSnippets: _showSnippets),
        ],
      ),
    );
  }

  /// The same ready-made Dart pieces the editor offers, for the scratch pad.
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
                onTap: () => Navigator.pop(context, snippet),
              ),
          ],
        ),
      ),
    );
    if (snippet == null || !mounted) return;
    final expanded = expandSnippet(snippet.body);
    final controller = _code;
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
  }

  Widget _buildOutput(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.fromLTRB(10, 4, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Output', style: theme.textTheme.labelMedium),
                const Spacer(),
                if (_hasRun)
                  TextButton(
                    onPressed: _clearOutput,
                    child: const Text('Clear'),
                  ),
              ],
            ),
            Expanded(
              child: _hasRun
                  ? RunOutcomeView(outcome: _outcome, running: _running)
                  : Text(
                      'شغّل الكود تشوف الناتج هنا.',
                      style: theme.textTheme.bodySmall,
                    ),
            ),
            if (_hasRun && !_running) RunOutcomeFooter(outcome: _outcome),
          ],
        ),
      ),
    );
  }
}
