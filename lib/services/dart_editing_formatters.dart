import 'package:flutter/services.dart';

/// Closes brackets and quotes as they are typed, and steps over a closing
/// character that is already there.
///
/// A phone keyboard makes `{`, `}` and `"` expensive to reach, and typing the
/// pair by hand is how unbalanced code happens. This formatter only reacts to a
/// single typed character; a paste, a deletion or an IME composition passes
/// through untouched.
class DartAutoCloseFormatter extends TextInputFormatter {
  const DartAutoCloseFormatter();

  static const Map<String, String> pairs = {
    '(': ')',
    '[': ']',
    '{': '}',
    '"': '"',
    "'": "'",
  };

  static const String closers = ')]}"\'';

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // A selection being replaced: wrap what was selected instead of inserting
    // a pair around nothing.
    if (!oldValue.selection.isCollapsed &&
        newValue.text.length ==
            oldValue.text.length -
                (oldValue.selection.end - oldValue.selection.start) +
                1) {
      final typed = newValue.text.substring(
        oldValue.selection.start,
        oldValue.selection.start + 1,
      );
      final closer = pairs[typed];
      if (closer != null) {
        final selected = oldValue.text.substring(
          oldValue.selection.start,
          oldValue.selection.end,
        );
        final start = oldValue.selection.start;
        final text =
            oldValue.text.substring(0, start) +
            typed +
            selected +
            closer +
            oldValue.text.substring(oldValue.selection.end);
        return TextEditingValue(
          text: text,
          selection: TextSelection(
            baseOffset: start + 1,
            extentOffset: start + 1 + selected.length,
          ),
        );
      }
      return newValue;
    }

    if (newValue.text.length != oldValue.text.length + 1) return newValue;
    if (!newValue.selection.isCollapsed) return newValue;
    final caret = newValue.selection.baseOffset;
    if (caret <= 0 || caret > newValue.text.length) return newValue;

    final typed = newValue.text[caret - 1];
    final after = newValue.text.substring(caret);

    // Typing a closer that is already in front of the caret steps over it
    // instead of adding a second one.
    if (closers.contains(typed) && after.startsWith(typed)) {
      return TextEditingValue(
        text: oldValue.text,
        selection: TextSelection.collapsed(offset: caret),
      );
    }

    final closer = pairs[typed];
    if (closer == null) return newValue;

    // A quote in the middle of a word is an apostrophe, not a string.
    if (typed == '"' || typed == "'") {
      final previous = caret >= 2 ? newValue.text[caret - 2] : '';
      if (_isWordCharacter(previous)) return newValue;
    }

    // Nothing to close when the closer is already the next character.
    if (after.startsWith(closer)) {
      return TextEditingValue(
        text: newValue.text,
        selection: TextSelection.collapsed(offset: caret),
      );
    }

    return TextEditingValue(
      text: newValue.text.substring(0, caret) + closer + after,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  static bool _isWordCharacter(String ch) {
    if (ch.isEmpty) return false;
    final unit = ch.codeUnitAt(0);
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x5A) ||
        (unit >= 0x61 && unit <= 0x7A) ||
        ch == '_' ||
        ch == r'$';
  }
}

/// Keeps indentation consistent when the user presses enter: the new line
/// starts at the previous line's indent, plus one level when that line ends in
/// an opening brace.
///
/// It only reacts to a single inserted newline, and it never dedents.
class DartAutoIndentFormatter extends TextInputFormatter {
  const DartAutoIndentFormatter();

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
