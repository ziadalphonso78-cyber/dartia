import 'package:dart_code_editor/services/dart_editing_formatters.dart';
import 'package:dart_code_editor/services/dart_snippets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Types [char] at [caret] of [before] and returns what the formatter made of
/// it.
TextEditingValue type(
  TextInputFormatter formatter,
  String before,
  int caret,
  String char,
) {
  final oldValue = TextEditingValue(
    text: before,
    selection: TextSelection.collapsed(offset: caret),
  );
  final typed = before.replaceRange(caret, caret, char);
  return formatter.formatEditUpdate(
    oldValue,
    TextEditingValue(
      text: typed,
      selection: TextSelection.collapsed(offset: caret + char.length),
    ),
  );
}

void main() {
  const autoClose = DartAutoCloseFormatter();

  group('auto close', () {
    test('an opening brace brings its closing brace', () {
      final result = type(autoClose, '', 0, '{');
      expect(result.text, '{}');
      expect(result.selection.baseOffset, 1);
    });

    test('brackets, parentheses and quotes too', () {
      expect(type(autoClose, '', 0, '[').text, '[]');
      expect(type(autoClose, '', 0, '(').text, '()');
      expect(type(autoClose, '', 0, '"').text, '""');
      expect(type(autoClose, '', 0, "'").text, "''");
    });

    test('a closing brace that is already there is stepped over', () {
      final result = type(autoClose, '{}', 1, '}');
      expect(result.text, '{}', reason: 'no second closing brace');
      expect(result.selection.baseOffset, 2);
    });

    test('a quote inside a word stays an apostrophe', () {
      final result = type(autoClose, "don", 3, "'");
      expect(result.text, "don'");
      expect(result.selection.baseOffset, 4);
    });

    test('typing a pair around a selection wraps it', () {
      const before = 'value';
      final result = autoClose.formatEditUpdate(
        const TextEditingValue(
          text: before,
          selection: TextSelection(baseOffset: 0, extentOffset: 5),
        ),
        // Replacing the selection with one character is what the platform
        // hands the formatter: the selected text is gone from newValue.
        const TextEditingValue(
          text: '(',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      expect(result.text, '(value)');
      expect(result.selection.start, 1);
      expect(
        result.selection.end,
        6,
        reason: 'the wrapped text stays selected',
      );
    });

    test('anything that is not a single character passes through', () {
      const pasted = TextEditingValue(
        text: 'print(1);',
        selection: TextSelection.collapsed(offset: 9),
      );
      expect(
        autoClose.formatEditUpdate(TextEditingValue.empty, pasted),
        pasted,
      );
    });
  });

  group('auto indent', () {
    const autoIndent = DartAutoIndentFormatter();

    test('a new line after a brace indents one level', () {
      const before = 'void main() {';
      final result = type(autoIndent, before, before.length, '\n');
      expect(result.text, 'void main() {\n  ');
      expect(result.selection.baseOffset, result.text.length);
    });

    test('a new line keeps the current indent', () {
      const before = '  print(1);';
      final result = type(autoIndent, before, before.length, '\n');
      expect(result.text, '  print(1);\n  ');
    });
  });

  group('snippets', () {
    test('the caret marker is removed and the caret lands there', () {
      final expanded = expandSnippet('void main() {\n  \$0\n}\n');
      expect(expanded.text, 'void main() {\n  \n}\n');
      expect(expanded.caretOffset, 'void main() {\n  '.length);
      expect(expanded.selectionLength, 0);
    });

    test('a placeholder is inserted and selected', () {
      final expanded = expandSnippet('class \${1:Name} {\n  \$0\n}\n');
      expect(expanded.text, 'class Name {\n  \n}\n');
      expect(expanded.caretOffset, 'class '.length);
      expect(expanded.selectionLength, 'Name'.length);
    });

    test('every snippet expands to something with a caret inside', () {
      for (final snippet in dartSnippets) {
        final expanded = expandSnippet(snippet.body);
        expect(expanded.text, isNot(contains(r'$0')));
        expect(expanded.text, isNot(contains(r'${')));
        expect(expanded.caretOffset, inInclusiveRange(0, expanded.text.length));
      }
    });
  });
}
