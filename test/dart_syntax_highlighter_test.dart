import 'package:flutter_test/flutter_test.dart';
import 'package:dart_code_editor/services/dart_syntax_highlighter.dart';
import 'package:material_ui/material_ui.dart';

/// Flattens the span tree into (text, color) pairs.
List<(String, Color?)> tokens(TextSpan span) {
  final result = <(String, Color?)>[];
  for (final child in span.children ?? const <InlineSpan>[]) {
    if (child is TextSpan) {
      result.add((child.text ?? '', child.style?.color));
    }
  }
  return result;
}

String textOf(TextSpan span) => tokens(span).map((t) => t.$1).join();

bool hasToken(List<(String, Color?)> spans, String text, Color color) =>
    spans.any((t) => t.$1 == text && t.$2 == color);

void main() {
  final highlighter = DartSyntaxHighlighter(DartHighlightTheme.dark);
  const theme = DartHighlightTheme.dark;

  test('a raw string keeps the other quote style inside it', () {
    const code = '''
final a = r"it's here";
final b = r'say "hi"';
''';

    final spans = tokens(highlighter.build(code));

    expect(
      textOf(highlighter.build(code)),
      code,
      reason: 'the tokenizer must never drop or duplicate text',
    );
    expect(
      hasToken(spans, 'r"it\'s here"', theme.string),
      isTrue,
      reason: 'the whole raw string is one token, coloured as a string',
    );
    expect(hasToken(spans, 'r\'say "hi"\'', theme.string), isTrue);
  });

  test('raw strings in all four quote styles are single string tokens', () {
    const rawStrings = [
      'r"double"',
      "r'single'",
      'r"""triple double"""',
      "r'''triple single'''",
    ];

    for (final raw in rawStrings) {
      final code = 'final x = $raw;';
      expect(textOf(highlighter.build(code)), code);
      expect(
        hasToken(tokens(highlighter.build(code)), raw, theme.string),
        isTrue,
        reason: '$raw should be one string token',
      );
    }
  });

  test('ordinary strings, comments and identifiers keep their colours', () {
    const code = "// note\nvar s = 'text';\n/* block */ var name = 1;";

    final spans = tokens(highlighter.build(code));

    expect(textOf(highlighter.build(code)), code);
    expect(hasToken(spans, '// note', theme.comment), isTrue);
    expect(hasToken(spans, '/* block */', theme.comment), isTrue);
    expect(hasToken(spans, "'text'", theme.string), isTrue);
    expect(hasToken(spans, '1', theme.number), isTrue);
    expect(hasToken(spans, 'name', theme.base), isTrue);
  });

  test('text that is not code at all still round-trips', () {
    const code = 'a\n\n\t  b "unclosed\n\\ ';

    expect(textOf(highlighter.build(code)), code);
  });
}
