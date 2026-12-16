import 'dart:async';
import 'dart:convert';

import 'package:flutter_pty/flutter_pty.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../services/storage_access.dart';
import '../services/terminal_shell.dart';

/// A shell running on this device, in a real terminal.
///
/// The old terminal sent a command to the run service and showed what came
/// back. This one is a process of its own on the phone, on the other end of a
/// pseudo terminal: it has a working directory, an environment, a prompt, and
/// Ctrl-C means what it means.
class TerminalBetaScreen extends StatefulWidget {
  const TerminalBetaScreen({
    super.key,
    this.startPty,
    this.resolveStart,
    this.storageAccess,
    this.terminal,
    this.textStyle,
    this.title = 'Terminal (Beta)',
    this.probeWindow = const Duration(milliseconds: 1500),
  });

  /// The terminal to draw. The screen makes its own; a test hands in one so it
  /// can read the screen's text as a person would.
  final Terminal? terminal;

  /// The font the terminal draws with. The default is the platform's
  /// monospace; a run that carries its own font names it here.
  final TerminalStyle? textStyle;

  /// How a shell is started, given the executable and its arguments. The
  /// screen starts busybox itself; a test hands in its own so the same widgets
  /// can be driven without a phone.
  final Pty Function(String executable, List<String> arguments)? startPty;

  /// Where the shell should start. The screen works it out from the device; a
  /// test hands in its own so both answers can be driven.
  final Future<TerminalStart> Function()? resolveStart;

  /// Reaching the storage permission, which the screen offers to turn on.
  final StorageAccess? storageAccess;

  final String title;

  /// How long a shell is watched before it is called running. A test that has
  /// its own clock passes zero and takes the shell as it is.
  final Duration probeWindow;

  @override
  State<TerminalBetaScreen> createState() => _TerminalBetaScreenState();
}

class _TerminalBetaScreenState extends State<TerminalBetaScreen> {
  late final Terminal _terminal =
      widget.terminal ?? Terminal(maxLines: 5000);
  final TerminalController _controller = TerminalController();
  Pty? _pty;
  bool _ctrl = false;
  String? _failure;
  TerminalStart? _startInfo;
  bool _askedForAccess = false;
  bool _bannerDismissed = false;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = (data) => _pty?.write(utf8.encode(data));
    _terminal.onResize = (width, height, pixelWidth, pixelHeight) =>
        _pty?.resize(width, height);
    _start();
  }

  /// Writes a line the screen owns, so it reads as the app talking and not as
  /// something the shell printed.
  void _note(String line) => _terminal.write('[$line]\r\n');

  /// The shells this screen tries, in order. The first one that stays running
  /// is the one the person gets.
  List<_ShellCandidate> _candidates() {
    final bundled = terminalShell();
    final bundledArguments = terminalShellArguments(bundled);
    final candidates = <_ShellCandidate>[
      _ShellCandidate(bundled, bundledArguments),
    ];
    // The same binary without `-i`: a shell that refuses to be interactive
    // still runs, and the screen says which one it was.
    if (bundledArguments.isNotEmpty) {
      candidates.add(_ShellCandidate(bundled, const []));
    }
    candidates
      ..add(const _ShellCandidate('/system/bin/sh', <String>[]))
      ..add(const _ShellCandidate('/system/bin/sh', <String>['-i']));
    return candidates;
  }

  Future<void> _start() async {
    final start = await (widget.resolveStart ?? terminalStartDirectory)();
    if (!mounted) return;
    setState(() => _startInfo = start);
    _note('folder: ${start.directory}');
    if (start.note != null) _note(start.note!);

    for (final candidate in _candidates()) {
      _note('trying: ${candidate.line}');
      Pty pty;
      try {
        pty = widget.startPty?.call(candidate.executable, candidate.arguments) ??
            _ptyFor(candidate, start.directory);
      } on Object catch (error) {
        // The exception is the whole diagnosis when a shell cannot be created.
        _note('could not start it: $error');
        continue;
      }
      final probe = await _probe(pty, window: widget.probeWindow);
      if (!probe.alive) {
        final said = probe.output.trim();
        _note('it exited: exit code ${probe.code ?? 'unknown'}'
            '${said.isEmpty ? '; it said nothing' : '; it said: $said'}');
        continue;
      }
      _attach(pty, probe, candidate);
      return;
    }

    if (!mounted) return;
    setState(() => _failure = 'none of the shells stayed running');
  }

  /// Watches a shell long enough to tell a shell that runs from one that dies
  /// at once, and keeps whatever it said either way.
  Future<_Probe> _probe(Pty pty, {required Duration window}) async {
    final said = StringBuffer();
    var exited = false;
    int? code;
    final subscription = pty.output.listen(
      (data) => said.write(utf8.decode(data, allowMalformed: true)),
    );
    unawaited(pty.exitCode.then((value) {
      exited = true;
      code = value;
    }));
    if (window > Duration.zero) {
      final deadline = DateTime.now().add(window);
      while (DateTime.now().isBefore(deadline) && !exited) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (exited) {
      // Give the last bytes a moment to arrive before saying it is over.
      if (window > Duration.zero) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      await subscription.cancel();
      return _Probe(alive: false, code: code, output: said.toString());
    }
    return _Probe(alive: true, output: said.toString(), subscription: subscription);
  }

  /// Hands a running shell to the screen, keeping what it already said.
  void _attach(Pty pty, _Probe probe, _ShellCandidate candidate) {
    _pty = pty;
    final already = probe.output;
    if (already.isNotEmpty) _terminal.write(already);
    probe.subscription?.onData(
      (data) => _terminal.write(utf8.decode(data, allowMalformed: true)),
    );
    probe.subscription?.onDone(() => _terminal.write('\r\n[the shell has ended]\r\n'));
    unawaited(pty.exitCode.then((code) {
      if (!mounted) return;
      _note('the shell ended: exit code $code');
    }));
    _note('running: ${candidate.line}');
  }

  Pty _ptyFor(_ShellCandidate candidate, String directory) => Pty.start(
    candidate.executable,
    arguments: candidate.arguments,
    workingDirectory: directory,
    rows: _terminal.viewHeight,
    columns: _terminal.viewWidth,
    environment: <String, String>{
      'TERM': 'xterm-256color',
      'HOME': directory,
      'PATH': '/system/bin:/system/xbin',
    },
  );

  /// Turns on "All files access", then starts the shell again in the folder it
  /// was meant for. Nothing happens when the app cannot ask.
  Future<void> _askForAccess() async {
    setState(() => _askedForAccess = true);
    final access = widget.storageAccess ?? StorageAccess();
    try {
      await access.openAllFilesSettings();
    } on Object {
      return;
    }
  }

  @override
  void dispose() {
    _pty?.kill();
    _controller.dispose();
    super.dispose();
  }

  void _key(TerminalKey key) => _terminal.keyInput(key);

  void _ctrlKey(TerminalKey key) {
    if (_ctrl) {
      _terminal.keyInput(key, ctrl: true);
      setState(() => _ctrl = false);
    } else {
      _terminal.keyInput(key);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Close the shell',
            icon: const Icon(Icons.close),
            onPressed: () {
              _pty?.kill();
              Navigator.of(context).maybePop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (_accessBannerVisible) _accessBanner(),
          Expanded(
            child: _failure == null
                ? TerminalView(
                    _terminal,
                    controller: _controller,
                    autofocus: true,
                    backgroundOpacity: 1,
                    textStyle: widget.textStyle ?? const TerminalStyle(),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('The shell did not start: $_failure'),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  _keyButton('Ctrl', active: _ctrl, onTap: () => setState(() => _ctrl = !_ctrl)),
                  _keyButton('Tab', onTap: () => _key(TerminalKey.tab)),
                  _keyButton('Esc', onTap: () => _key(TerminalKey.escape)),
                  _keyButton('↑', onTap: () => _ctrlKey(TerminalKey.arrowUp)),
                  _keyButton('↓', onTap: () => _ctrlKey(TerminalKey.arrowDown)),
                  _keyButton('←', onTap: () => _ctrlKey(TerminalKey.arrowLeft)),
                  _keyButton('→', onTap: () => _ctrlKey(TerminalKey.arrowRight)),
                  _keyButton('C', onTap: () => _terminal.keyInput(TerminalKey.keyC, ctrl: true)),
                  _keyButton('D', onTap: () => _terminal.keyInput(TerminalKey.keyD, ctrl: true)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// True while the app has not been able to open shared storage and has not
  /// been told to stop asking.
  bool get _accessBannerVisible =>
      (_startInfo?.needsAllFilesAccess ?? false) && !_askedForAccess && !_bannerDismissed;

  /// Says where the shell started and offers the one tap that changes it.
  Widget _accessBanner() {
    return MaterialBanner(
      content: Text(
        'The shell started in ${_startInfo?.directory ?? 'the app folder'}: '
        'shared storage is not open to this app yet.',
      ),
      actions: [
        TextButton(onPressed: _askForAccess, child: const Text('Allow access')),
        TextButton(
          onPressed: () => setState(() => _bannerDismissed = true),
          child: const Text('Not now'),
        ),
      ],
    );
  }

  Widget _keyButton(String label, {VoidCallback? onTap, bool active = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: active ? Theme.of(context).colorScheme.primaryContainer : null,
          minimumSize: const Size(44, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        child: Text(label, style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}

/// One way of starting a shell, and how to say it out loud.
class _ShellCandidate {
  const _ShellCandidate(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;

  String get line => [executable, ...arguments].join(' ');
}

/// What a shell did in the moment after it was started.
class _Probe {
  _Probe({required this.alive, this.code, required this.output, this.subscription});

  final bool alive;
  final int? code;
  final String output;
  final StreamSubscription<List<int>>? subscription;
}
