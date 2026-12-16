import 'dart:convert';
import 'dart:io';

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
  });

  /// The terminal to draw. The screen makes its own; a test hands in one so it
  /// can read the screen's text as a person would.
  final Terminal? terminal;

  /// The font the terminal draws with. The default is the platform's
  /// monospace; a run that carries its own font names it here.
  final TerminalStyle? textStyle;

  /// How the shell is started, given the folder it starts in. The screen
  /// starts busybox itself; a test hands in its own so the same widgets can be
  /// driven without a phone.
  final Pty Function(String directory)? startPty;

  /// Where the shell should start. The screen works it out from the device; a
  /// test hands in its own so both answers can be driven.
  final Future<TerminalStart> Function()? resolveStart;

  /// Reaching the storage permission, which the screen offers to turn on.
  final StorageAccess? storageAccess;

  final String title;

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

  Future<void> _start() async {
    final start = await (widget.resolveStart ?? terminalStartDirectory)();
    if (!mounted) return;
    setState(() => _startInfo = start);
    if (start.note != null) {
      // Said before the shell speaks, so it reads as a note about the shell
      // rather than as something the shell printed.
      _terminal.write('[${start.note}]\r\n');
    }
    try {
      final pty = widget.startPty?.call(start.directory) ??
          _startShell(start.directory);
      _pty = pty;
      pty.output.listen(
        (data) => _terminal.write(utf8.decode(data, allowMalformed: true)),
        onDone: () => _terminal.write('\r\n[the shell has ended]\r\n'),
      );
    } on Object catch (error) {
      // A phone that refuses the shell must not take the editor down with it:
      // the screen says what happened, and the old terminal is untouched.
      if (!mounted) {
        _failure = '$error';
        return;
      }
      setState(() => _failure = '$error');
    }
  }

  Pty _startShell(String directory) {
    final executable = terminalShell();
    try {
      return _ptyFor(executable, directory);
    } on Object {
      // A build that came without the shell still gets one: Android's own,
      // which is there on every phone.
      if (!Platform.isAndroid || executable == '/system/bin/sh') rethrow;
      return _ptyFor('/system/bin/sh', directory);
    }
  }

  Pty _ptyFor(String executable, String directory) => Pty.start(
    executable,
    arguments: terminalShellArguments(executable),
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
