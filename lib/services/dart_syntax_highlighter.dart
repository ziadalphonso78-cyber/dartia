import 'package:material_ui/material_ui.dart';

/// Color palette for one syntax theme.
///
/// Four are provided (two dark, two light) and you can supply your own. The
/// background is part of the palette, so switching the style changes the code
/// area and not only the token colors.
class DartHighlightTheme {
  const DartHighlightTheme({
    required this.name,
    required this.background,
    required this.base,
    required this.keyword,
    required this.builtinType,
    required this.string,
    required this.comment,
    required this.number,
    required this.annotation,
    required this.punctuation,
    required this.function,
    required this.matchBackground,
  });

  /// Shown in the style picker.
  final String name;

  /// The code area's own background.
  final Color background;

  final Color base;
  final Color keyword;
  final Color builtinType;
  final Color string;
  final Color comment;
  final Color number;
  final Color annotation;
  final Color punctuation;
  final Color function;

  /// Behind the bracket at the caret and its partner. Translucent so the
  /// character underneath stays readable in every style.
  final Color matchBackground;

  static const dark = DartHighlightTheme(
    name: 'Dark',
    background: Color(0xFF1B1B1F),
    base: Color(0xFFD4D4D4),
    keyword: Color(0xFF569CD6),
    builtinType: Color(0xFF4EC9B0),
    string: Color(0xFFCE9178),
    comment: Color(0xFF6A9955),
    number: Color(0xFFB5CEA8),
    annotation: Color(0xFFC586C0),
    punctuation: Color(0xFFD4D4D4),
    function: Color(0xFFDCDCAA),
    matchBackground: Color(0x553C6EA5),
  );

  static const light = DartHighlightTheme(
    name: 'Light',
    background: Color(0xFFFAFAFA),
    base: Color(0xFF1F1F1F),
    keyword: Color(0xFF0000FF),
    builtinType: Color(0xFF267F99),
    string: Color(0xFFA31515),
    comment: Color(0xFF008000),
    number: Color(0xFF098658),
    annotation: Color(0xFF808000),
    punctuation: Color(0xFF1F1F1F),
    function: Color(0xFF795E26),
    matchBackground: Color(0x332B6CB0),
  );

  static const midnight = DartHighlightTheme(
    name: 'Midnight',
    background: Color(0xFF0B1021),
    base: Color(0xFFC8D3F5),
    keyword: Color(0xFF82AAFF),
    builtinType: Color(0xFF7FDBCA),
    string: Color(0xFFC3E88D),
    comment: Color(0xFF5A6685),
    number: Color(0xFFF78C6C),
    annotation: Color(0xFFC099FF),
    punctuation: Color(0xFFC8D3F5),
    function: Color(0xFFFFCB6B),
    matchBackground: Color(0x55636FBF),
  );

  static const paper = DartHighlightTheme(
    name: 'Paper',
    background: Color(0xFFF6F1E7),
    base: Color(0xFF3B3A36),
    keyword: Color(0xFF8A4B08),
    builtinType: Color(0xFF0F6E6B),
    string: Color(0xFF2E6B34),
    comment: Color(0xFF8A8577),
    number: Color(0xFF9A3B3B),
    annotation: Color(0xFF6B4E9A),
    punctuation: Color(0xFF3B3A36),
    function: Color(0xFF2F5FA8),
    matchBackground: Color(0x33C9A227),
  );

  /// Every style the picker offers, in the order it shows them.
  static const List<DartHighlightTheme> all = [dark, light, midnight, paper];

  /// The style named [name], or [dark] when nothing matches.
  static DartHighlightTheme byName(String? name) {
    for (final theme in all) {
      if (theme.name == name) return theme;
    }
    return dark;
  }
}

/// A small, dependency-free tokenizer for Dart source, good enough for
/// editor-grade syntax highlighting (not a full language parser).
class DartSyntaxHighlighter {
  DartSyntaxHighlighter(this.theme);

  DartHighlightTheme theme;

  static const _keywords = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'covariant',
    'default',
    'deferred',
    'do',
    'dynamic',
    'else',
    'enum',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'for',
    'Function',
    'get',
    'hide',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'library',
    'mixin',
    'new',
    'null',
    'on',
    'operator',
    'part',
    'required',
    'rethrow',
    'return',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'true',
    'try',
    'typedef',
    'var',
    'void',
    'while',
    'with',
    'yield',
  };

  static const _builtinTypes = {
    'int',
    'double',
    'num',
    'bool',
    'String',
    'List',
    'Map',
    'Set',
    'Object',
    'Iterable',
    'Future',
    'Stream',
    'Duration',
    'Never',
    'Record',
  };

  // Order matters: earlier patterns win when spans overlap at the same
  // start index during the scan below.
  //
  // Every alternative is a raw literal that avoids its own delimiter, because
  // a raw string cannot escape the quote that would close it. Adjacent
  // literals are concatenated into one pattern by the compiler.
  static final _tokenPattern = RegExp(
    r'(//.*)' // line comment
    r'|(/\*[\s\S]*?\*/)' // block comment
    r"|(r'''[\s\S]*?'''" // raw strings
    r'|r"""[\s\S]*?"""'
    r"|r'[^'\n]*'"
    r'|r"[^"\n]*")'
    r"|('''[\s\S]*?'''" // strings
    r'|"""[\s\S]*?"""'
    r"|'(?:\\.|[^'\\\n])*'"
    r'|"(?:\\.|[^"\\\n])*")'
    r'|(@[A-Za-z_][A-Za-z0-9_]*)' // annotations
    r'|\b(\d+\.\d+|\d+)\b' // numbers
    r'|\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()' // function/method calls
    r'|\b([A-Za-z_][A-Za-z0-9_]*)\b', // identifiers/keywords
  );

  TextSpan build(String text, {Set<int> highlightOffsets = const <int>{}}) {
    final spans = <TextSpan>[];
    var lastEnd = 0;

    for (final match in _tokenPattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }

      final value = match[0]!;
      Color color = theme.base;

      if (match[1] != null || match[2] != null) {
        color = theme.comment;
      } else if (match[3] != null || match[4] != null) {
        color = theme.string;
      } else if (match[5] != null) {
        color = theme.annotation;
      } else if (match[6] != null) {
        color = theme.number;
      } else if (match[7] != null) {
        color = theme.function;
      } else if (match[8] != null) {
        final word = match[8]!;
        if (_keywords.contains(word)) {
          color = theme.keyword;
        } else if (_builtinTypes.contains(word)) {
          color = theme.builtinType;
        } else {
          color = theme.base;
        }
      }

      spans.add(
        TextSpan(
          text: value,
          style: TextStyle(color: color),
        ),
      );
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }

    return TextSpan(
      style: TextStyle(color: theme.base),
      children: _withMatchBackground(spans, highlightOffsets),
    );
  }

  /// Splits the finished spans where a bracket sits, so the two brackets that
  /// belong together get a background without disturbing the token colours.
  List<TextSpan> _withMatchBackground(List<TextSpan> spans, Set<int> offsets) {
    if (offsets.isEmpty) return spans;
    final out = <TextSpan>[];
    var position = 0;
    for (final span in spans) {
      final text = span.text ?? '';
      if (text.isEmpty) continue;
      var cursor = 0;
      while (cursor < text.length) {
        final isMatch = offsets.contains(position + cursor);
        var end = cursor + 1;
        while (end < text.length &&
            offsets.contains(position + end) == isMatch) {
          end++;
        }
        final style = span.style;
        out.add(
          TextSpan(
            text: text.substring(cursor, end),
            style: isMatch
                ? (style ?? const TextStyle()).copyWith(
                    backgroundColor: theme.matchBackground,
                  )
                : style,
          ),
        );
        cursor = end;
      }
      position += text.length;
    }
    return out;
  }
}
