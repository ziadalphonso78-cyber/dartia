import 'package:material_ui/material_ui.dart';

import 'bracket_matcher.dart';
import 'dart_syntax_highlighter.dart';

/// A [TextEditingController] that paints Dart syntax highlighting instead
/// of plain text. Works with the standard [TextField]/[EditableText] via
/// the [buildTextSpan] override, so no extra rendering layer is needed.
class DartCodeController extends TextEditingController {
  DartCodeController({
    super.text,
    DartHighlightTheme theme = DartHighlightTheme.dark,
  }) : _highlighter = DartSyntaxHighlighter(theme);

  DartHighlightTheme get theme => _highlighter.theme;
  final DartSyntaxHighlighter _highlighter;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Delegate to the tokenizer; withComposing (IME composing region
    // underline) isn't specially highlighted here to keep things simple,
    // but the base TextStyle is still applied by the framework.
    // The bracket at the caret and its partner are painted by the same span
    // builder, so they keep their token colours and only gain a background.
    final highlighted = _highlighter.build(
      text,
      highlightOffsets: matchingBrackets(text, selection.baseOffset),
    );
    if (style == null) return highlighted;
    return TextSpan(style: style, children: [highlighted]);
  }

  /// Switches the palette without losing the text or the caret.
  void setTheme(DartHighlightTheme next) {
    _highlighter.theme = next;
    notifyListeners();
  }

  /// Inserts [snippet] at the current cursor position, replacing any
  /// selection, and leaves the cursor after the inserted text.
  void insertAtCursor(String snippet) {
    final sel = selection.isValid
        ? selection
        : const TextSelection.collapsed(offset: 0);
    final newText = text.replaceRange(sel.start, sel.end, snippet);
    final newOffset = sel.start + snippet.length;
    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }
}
