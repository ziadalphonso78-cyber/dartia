import 'dart:convert';
import 'dart:io';

import 'package:flutter_pty/flutter_pty.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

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

  /// How the shell is started. The screen starts busybox itself; a test hands
  /// in its own so the same widgets can be driven without a phone.
  final Pty Function()? startPty;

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

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = (data) => _pty?.write(utf8.encode(data));
    _terminal.onResize = (width, height, pixelWidth, pixelHeight) =>
        _pty?.resize(width, height);
    _start();
  }

  void _start() {
    try {
      final pty = widget.startPty?.call() ?? _startShell();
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

  Pty _startShell() {
    final executable = terminalShell();
    try {
      return _ptyFor(executable);
    } on Object {
      // A build that came without the shell still gets one: Android's own,
      // which is there on every phone.
      if (!Platform.isAndroid || executable == '/system/bin/sh') rethrow;
      return _ptyFor('/system/bin/sh');
    }
  }

  Pty _ptyFor(String executable) => Pty.start(
    executable,
    arguments: terminalShellArguments(executable),
    rows: _terminal.viewHeight,
    columns: _terminal.viewWidth,
    environment: <String, String>{
      'TERM': 'xterm-256color',
      'HOME': '/',
      'PATH': '/system/bin:/system/xbin',
    },
  );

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
