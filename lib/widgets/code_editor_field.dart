import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/dart_code_controller.dart';
import '../services/autocomplete_service.dart';

/// A Dart-aware code editing surface: line numbers on the left, a
/// syntax-highlighted, monospaced, scrollable text field on the right,
/// with a lightweight autocomplete bar above the keyboard.
class CodeEditorField extends StatefulWidget {
  const CodeEditorField({
    super.key,
    required this.controller,
    this.focusNode,
    this.undoController,
    this.wordWrap = false,
    this.readOnly = false,
  });

  final DartCodeController controller;

  /// Supplied by the editor so its toolbar can move the caret and give the
  /// field focus back. When null the field owns one.
  final FocusNode? focusNode;

  /// Undo history for the buffer, so the toolbar's undo and redo act on this
  /// tab's edits.
  final UndoHistoryController? undoController;

  /// When true a long line wraps and takes more than one row. The gutter still
  /// lines up: a wrapped line's number sits on its first row and the rows it
  /// takes are counted, so no number points at the wrong row.
  final bool wordWrap;

  /// When true the field refuses edits.
  final bool readOnly;

  @override
  State<CodeEditorField> createState() => _CodeEditorFieldState();
}

class _CodeEditorFieldState extends State<CodeEditorField> {
  final ScrollController _lineNumberScroll = ScrollController();
  final ScrollController _fieldScroll = ScrollController();
  final ScrollController _horizontalScroll = ScrollController();
  final AutocompleteService _autocomplete = AutocompleteService();
  late final FocusNode _ownFocusNode = FocusNode();
  FocusNode get _focusNode => widget.focusNode ?? _ownFocusNode;

  static const double _lineHeight = 20;
  static const double _gutterWidth = 44;
  static const TextStyle _codeStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: 14,
    height: 1.43, // ~20px line height at 14px font
  );

  List<Suggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _fieldScroll.addListener(_syncLineNumbers);
    widget.controller.addListener(_updateSuggestions);
  }

  void _syncLineNumbers() {
    if (_lineNumberScroll.hasClients) {
      _lineNumberScroll.jumpTo(_fieldScroll.offset);
    }
  }

  void _updateSuggestions() {
    final text = widget.controller.text;
    final offset = widget.controller.selection.baseOffset;
    if (offset <= 0) {
      setState(() => _suggestions = const []);
      return;
    }
    final before = text.substring(0, offset);
    final match = RegExp(r'[A-Za-z_][A-Za-z0-9_]*$').firstMatch(before);
    if (match == null) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = const []);
      return;
    }
    final prefix = match.group(0)!;
    setState(() {
      _suggestions = _autocomplete.suggestionsFor(prefix, text);
    });
  }

  void _applySuggestion(Suggestion s) {
    final text = widget.controller.text;
    final offset = widget.controller.selection.baseOffset;
    final before = text.substring(0, offset);
    final match = RegExp(r'[A-Za-z_][A-Za-z0-9_]*$').firstMatch(before);
    final start = match != null ? offset - match.group(0)!.length : offset;
    final newText = text.replaceRange(start, offset, s.insertText);
    widget.controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + s.insertText.length),
    );
    setState(() => _suggestions = const []);
  }

  int get _lineCount => '\n'.allMatches(widget.controller.text).length + 1;

  /// How many rows each logical line takes when it wraps at [maxWidth].
  ///
  /// The gutter draws one number per logical line, so it has to know how tall
  /// that line grew; measuring it with the same style and width the field uses
  /// is what keeps a wrapped line's number on its first row instead of drifting
  /// down the screen.
  List<int> _wrappedRows(double maxWidth) {
    final lines = widget.controller.text.split('\n');
    if (maxWidth <= 0) return List<int>.filled(lines.length, 1);
    final rows = <int>[];
    for (final line in lines) {
      if (line.isEmpty) {
        rows.add(1);
        continue;
      }
      final painter = TextPainter(
        text: TextSpan(text: line, style: _codeStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);
      final count = painter.computeLineMetrics().length;
      painter.dispose();
      rows.add(count < 1 ? 1 : count);
    }
    return rows;
  }

  /// The width of one character in the editor's monospaced font.
  double get _characterWidth {
    final painter = TextPainter(
      text: const TextSpan(text: 'MMMMMMMMMM', style: _codeStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width / 10;
    painter.dispose();
    return width;
  }

  /// How wide the longest line is, so the field can be made that wide and the
  /// long line scrolls sideways instead of wrapping.
  ///
  /// A wrapped line is two rows on screen but one line number, which is how the
  /// numbers drifted away from the code they belong to.
  double _widestLineWidth() {
    final text = widget.controller.text;
    var longest = 0;
    var lineStart = 0;
    for (var i = 0; i <= text.length; i++) {
      if (i == text.length || text.codeUnitAt(i) == 0x0A) {
        final length = i - lineStart;
        if (length > longest) longest = length;
        lineStart = i + 1;
      }
    }
    return longest * _characterWidth;
  }

  @override
  void dispose() {
    _lineNumberScroll.dispose();
    _fieldScroll.dispose();
    _horizontalScroll.dispose();
    if (widget.focusNode == null) _ownFocusNode.dispose();
    widget.controller.removeListener(_updateSuggestions);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = widget.controller.theme.background;

    return Column(
      children: [
        Expanded(
          child: Container(
            color: bg,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // The text gets what the gutter and the padding leave: the
                // wrapping measurement has to use the same width.
                final textWidth = math.max(
                  0.0,
                  constraints.maxWidth - _gutterWidth - 1 - 16,
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LineNumberColumn(
                      controller: _lineNumberScroll,
                      lineCount: _lineCount,
                      rows: widget.wordWrap ? _wrappedRows(textWidth) : null,
                      lineHeight: _lineHeight,
                      background: bg,
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: SingleChildScrollView(
                          controller: _fieldScroll,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              // One logical line is one row: a line that does not
                              // fit scrolls sideways. That keeps the numbers on the
                              // left lined up with the lines on the right.
                              final width = widget.wordWrap
                                  ? constraints.maxWidth
                                  : math.max(
                                      constraints.maxWidth,
                                      _widestLineWidth() + 24,
                                    );
                              return SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                controller: _horizontalScroll,
                                child: SizedBox(
                                  width: width,
                                  child: TextField(
                                    controller: widget.controller,
                                    focusNode: _focusNode,
                                    undoController: widget.undoController,
                                    readOnly: widget.readOnly,
                                    maxLines: null,
                                    minLines: null,
                                    keyboardType: TextInputType.multiline,
                                    style: _codeStyle,
                                    cursorColor: theme.colorScheme.primary,
                                    // A keyboard's helpful defaults are destructive in
                                    // code: autocorrect rewrites identifiers, suggestions
                                    // put words in the bar where code should be, and
                                    // smart quotes and dashes replace the characters
                                    // Dart syntax is made of (a " becomes a “ and the
                                    // string literal no longer compiles).
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    smartQuotesType: SmartQuotesType.disabled,
                                    smartDashesType: SmartDashesType.disabled,
                                    textCapitalization: TextCapitalization.none,
                                    enableIMEPersonalizedLearning: false,
                                    decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    inputFormatters: [_AutoIndentFormatter()],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        if (_suggestions.isNotEmpty)
          _SuggestionBar(
            suggestions: _suggestions,
            onSelected: _applySuggestion,
          ),
      ],
    );
  }
}

/// Keeps indentation consistent when the user presses enter: the new line
/// starts at the previous line's indent, plus one level when that line ends in
/// an opening brace.
///
/// It only reacts to a single inserted newline, and it never dedents.
class _AutoIndentFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final isNewline =
        newValue.text.length == oldValue.text.length + 1 &&
        newValue.selection.baseOffset > 0 &&
        newValue.text[newValue.selection.baseOffset - 1] == '\n';

    if (!isNewline) return newValue;

    final cursor = newValue.selection.baseOffset;
    final beforeNewline = newValue.text.substring(0, cursor - 1);
    final lineStart = beforeNewline.lastIndexOf('\n') + 1;
    final currentLine = beforeNewline.substring(lineStart);
    final indentMatch = RegExp(r'^\s*').firstMatch(currentLine)!.group(0)!;
    final extra = currentLine.trimRight().endsWith('{') ? '  ' : '';
    final insertion = indentMatch + extra;

    if (insertion.isEmpty) return newValue;

    final newText =
        newValue.text.substring(0, cursor) +
        insertion +
        newValue.text.substring(cursor);
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + insertion.length),
    );
  }
}

class _LineNumberColumn extends StatelessWidget {
  const _LineNumberColumn({
    required this.controller,
    required this.lineCount,
    required this.lineHeight,
    required this.background,
    this.rows,
  });

  final ScrollController controller;
  final int lineCount;
  final double lineHeight;

  /// Rows each logical line takes, when the text wraps. Null means one row a
  /// line, which is what happens with wrapping off.
  final List<int>? rows;

  /// The code area's own colour. The gutter paints it too, so a light code
  /// style does not leave a dark strip down the left of the code, and the
  /// numbers pick a shade that reads on it.
  final Color background;

  @override
  Widget build(BuildContext context) {
    final color = background.computeLuminance() > 0.5
        ? const Color(0x8A000000)
        : const Color(0x8AFFFFFF);
    final rowCounts = rows;
    return Container(
      width: _CodeEditorFieldState._gutterWidth,
      color: background,
      child: SingleChildScrollView(
        controller: controller,
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.only(top: 0, right: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 1; i <= lineCount; i++)
                SizedBox(
                  height:
                      lineHeight * (rowCounts == null ? 1 : rowCounts[i - 1]),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Text(
                      '$i',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.43,
                        color: color,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionBar extends StatelessWidget {
  const _SuggestionBar({required this.suggestions, required this.onSelected});

  final List<Suggestion> suggestions;
  final ValueChanged<Suggestion> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        itemCount: suggestions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final s = suggestions[i];
          return ActionChip(
            label: Text(
              s.label,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            onPressed: () => onSelected(s),
          );
        },
      ),
    );
  }
}
