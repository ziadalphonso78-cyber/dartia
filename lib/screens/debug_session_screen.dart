import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/debug_session.dart';

/// A live debug session: the program runs on the relay, stops where it is told
/// to, and this screen is the hand on the controls.
///
/// The shell is the phone's own; a session is the relay's. They are two
/// different things and they stay in two different screens: this one shows the
/// file it is debugging, where the program is, the buttons that move it, and
/// what it prints — and a box that types into its stdin for real.
class DebugSessionScreen extends StatefulWidget {
  const DebugSessionScreen({
    super.key,
    required this.relayUrl,
    required this.entry,
    required this.pubspec,
    required this.files,
    this.opener,
  });

  final String relayUrl;
  final String entry;
  final String pubspec;
  final Map<String, String> files;

  /// Overridable so a test can drive the screen without a relay.
  final Future<DebugSessionClient> Function()? opener;

  @override
  State<DebugSessionScreen> createState() => _DebugSessionScreenState();
}

class _DebugSessionScreenState extends State<DebugSessionScreen> {
  DebugSessionClient? _session;
  final List<String> _output = <String>[];
  final TextEditingController _stdin = TextEditingController();
  StreamSubscription<String>? _outputSub;
  DebugLocation? _where;
  String? _error;
  bool _busy = false;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await (widget.opener?.call() ??
          DebugSessionClient.open(
            relay: Uri.parse(widget.relayUrl),
            entry: widget.entry,
            pubspec: widget.pubspec,
            files: widget.files,
          ));
      if (!mounted) {
        await session.close();
        return;
      }
      _outputSub = session.output.listen((line) {
        if (!mounted) return;
        setState(() {
          _output.addAll(line.split('\n').where((part) => part.isNotEmpty));
        });
      });
      setState(() {
        _session = session;
        _busy = false;
      });
      await _refresh();
    } on Object catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = '$failure';
        _busy = false;
      });
    }
  }

  Future<void> _refresh() async {
    final session = _session;
    if (session == null) return;
    final where = await session.where();
    if (!mounted) return;
    setState(() {
      _where = where;
      _running = where == null;
    });
  }

  Future<void> _move(Future<void> Function(DebugSessionClient session) action) async {
    final session = _session;
    if (session == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(session);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _refresh();
    } on Object catch (failure) {
      if (mounted) setState(() => _error = '$failure');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    final session = _session;
    if (session == null) return;
    await session.close();
    if (!mounted) return;
    setState(() {
      _session = null;
      _where = null;
      _running = false;
    });
  }

  @override
  void dispose() {
    unawaited(_outputSub?.cancel());
    unawaited(_session?.close());
    _stdin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: Text('Debugger · ${widget.entry}'),
        actions: [
          if (session != null)
            TextButton(
              onPressed: _busy ? null : _stop,
              child: const Text('Stop'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.all(10),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(
                  session == null ? Icons.hourglass_empty : Icons.pause_circle_outline,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    session == null
                        ? (_busy ? 'starting the session…' : 'no session')
                        : (_running
                            ? 'running · ${session.seconds}s limit'
                            : 'paused at ${_where ?? 'the first line'}'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (session != null)
                  Text('${session.seconds}s', style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          if (session != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  _button('Continue', Icons.play_arrow, () => _move((s) => s.resume())),
                  _button('Step over', Icons.redo, () => _move((s) => s.stepOver())),
                  _button('Step in', Icons.login, () => _move((s) => s.stepInto())),
                  _button('Step out', Icons.logout, () => _move((s) => s.stepOut())),
                  _button('Pause', Icons.pause, () => _move((s) => s.pause())),
                ],
              ),
            ),
          const Divider(height: 16),
          Expanded(
            flex: 3,
            child: _codeView(theme),
          ),
          const Divider(height: 1),
          Expanded(
            flex: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      Text('Output', style: theme.textTheme.labelMedium),
                      const Spacer(),
                      if (_output.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(_output.clear),
                          child: const Text('Clear'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ListView(
                      children: [
                        for (final line in _output)
                          Text(
                            line,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                          ),
                        if (_output.isEmpty)
                          Text(
                            'nothing printed yet',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _stdin,
                          decoration: const InputDecoration(
                            labelText: 'Inputs (stdin)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                          onSubmitted: (value) => _sendStdin(value),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => _sendStdin(_stdin.text),
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendStdin(String value) async {
    final session = _session;
    if (session == null) return;
    await session.writeStdin('$value\n');
    if (mounted) _stdin.clear();
  }

  Widget _button(String label, IconData icon, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: OutlinedButton.icon(
        onPressed: _busy ? null : onTap,
        icon: Icon(icon, size: 16),
        label: Text(label),
      ),
    );
  }

  Widget _codeView(ThemeData theme) {
    final code = widget.files[widget.entry] ?? '';
    final lines = code.split('\n');
    final current = _where?.line;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final number = index + 1;
        final here = current == number;
        return Container(
          color: here ? theme.colorScheme.primaryContainer : null,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '$number',
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  lines[index],
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: here ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
