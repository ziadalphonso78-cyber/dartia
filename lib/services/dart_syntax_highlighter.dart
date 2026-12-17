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

  static const darcula = DartHighlightTheme(
    name: 'Darcula Night',
    background: Color(0xFF2B2B2B),
    base: Color(0xFFA9B7C6),
    keyword: Color(0xFFCC7832),
    builtinType: Color(0xFF6897BB),
    string: Color(0xFF6A8759),
    comment: Color(0xFF808080),
    number: Color(0xFF6897BB),
    annotation: Color(0xFFBBB529),
    punctuation: Color(0xFFA9B7C6),
    function: Color(0xFFFFC66D),
    matchBackground: Color(0x556A8759),
  );

  static const oneDark = DartHighlightTheme(
    name: 'One Dark Pro',
    background: Color(0xFF282C34),
    base: Color(0xFFABB2BF),
    keyword: Color(0xFFC678DD),
    builtinType: Color(0xFFE5C07B),
    string: Color(0xFF98C379),
    comment: Color(0xFF5C6370),
    number: Color(0xFFD19A66),
    annotation: Color(0xFF56B6C2),
    punctuation: Color(0xFFABB2BF),
    function: Color(0xFF61AFEF),
    matchBackground: Color(0x554B5262),
  );

  static const monokai = DartHighlightTheme(
    name: 'Monokai',
    background: Color(0xFF272822),
    base: Color(0xFFF8F8F2),
    keyword: Color(0xFFF92672),
    builtinType: Color(0xFF66D9EF),
    string: Color(0xFFE6DB74),
    comment: Color(0xFF75715E),
    number: Color(0xFFAE81FF),
    annotation: Color(0xFFA6E22E),
    punctuation: Color(0xFFF8F8F2),
    function: Color(0xFFA6E22E),
    matchBackground: Color(0x55A6E22E),
  );

  static const dracula = DartHighlightTheme(
    name: 'Dracula',
    background: Color(0xFF282A36),
    base: Color(0xFFF8F8F2),
    keyword: Color(0xFFFF79C6),
    builtinType: Color(0xFF8BE9FD),
    string: Color(0xFFF1FA8C),
    comment: Color(0xFF6272A4),
    number: Color(0xFFBD93F9),
    annotation: Color(0xFF50FA7B),
    punctuation: Color(0xFFF8F8F2),
    function: Color(0xFF50FA7B),
    matchBackground: Color(0x55BD93F9),
  );

  static const nord = DartHighlightTheme(
    name: 'Nord',
    background: Color(0xFF2E3440),
    base: Color(0xFFD8DEE9),
    keyword: Color(0xFF81A1C1),
    builtinType: Color(0xFF8FBCBB),
    string: Color(0xFFA3BE8C),
    comment: Color(0xFF616E88),
    number: Color(0xFFB48EAD),
    annotation: Color(0xFF5E81AC),
    punctuation: Color(0xFFD8DEE9),
    function: Color(0xFF88C0D0),
    matchBackground: Color(0x5581A1C1),
  );

  static const solarizedDark = DartHighlightTheme(
    name: 'Solarized Dark',
    background: Color(0xFF002B36),
    base: Color(0xFF839496),
    keyword: Color(0xFF859900),
    builtinType: Color(0xFF268BD2),
    string: Color(0xFF2AA198),
    comment: Color(0xFF586E75),
    number: Color(0xFFD33682),
    annotation: Color(0xFFB58900),
    punctuation: Color(0xFF839496),
    function: Color(0xFF268BD2),
    matchBackground: Color(0x55268BD2),
  );

  static const solarizedLight = DartHighlightTheme(
    name: 'Solarized Light',
    background: Color(0xFFFDF6E3),
    base: Color(0xFF657B83),
    keyword: Color(0xFF859900),
    builtinType: Color(0xFF268BD2),
    string: Color(0xFF2AA198),
    comment: Color(0xFF93A1A1),
    number: Color(0xFFD33682),
    annotation: Color(0xFFB58900),
    punctuation: Color(0xFF657B83),
    function: Color(0xFF268BD2),
    matchBackground: Color(0x33268BD2),
  );

  static const githubDark = DartHighlightTheme(
    name: 'GitHub Dark',
    background: Color(0xFF0D1117),
    base: Color(0xFFC9D1D9),
    keyword: Color(0xFFFF7B72),
    builtinType: Color(0xFF79C0FF),
    string: Color(0xFFA5D6FF),
    comment: Color(0xFF8B949E),
    number: Color(0xFF79C0FF),
    annotation: Color(0xFFD2A8FF),
    punctuation: Color(0xFFC9D1D9),
    function: Color(0xFFD2A8FF),
    matchBackground: Color(0x553388FF),
  );

  static const gruvboxDark = DartHighlightTheme(
    name: 'Gruvbox Dark',
    background: Color(0xFF282828),
    base: Color(0xFFEBDDB2),
    keyword: Color(0xFFFB4934),
    builtinType: Color(0xFF83A598),
    string: Color(0xFFB8BB26),
    comment: Color(0xFF928374),
    number: Color(0xFFD3869B),
    annotation: Color(0xFFFABD2F),
    punctuation: Color(0xFFEBDDB2),
    function: Color(0xFF8EC07C),
    matchBackground: Color(0x55B8BB26),
  );

  static const gruvboxLight = DartHighlightTheme(
    name: 'Gruvbox Light',
    background: Color(0xFFFBF1C7),
    base: Color(0xFF3C3836),
    keyword: Color(0xFF9D0006),
    builtinType: Color(0xFF076678),
    string: Color(0xFF79740E),
    comment: Color(0xFF928374),
    number: Color(0xFF8F3F71),
    annotation: Color(0xFFB57614),
    punctuation: Color(0xFF3C3836),
    function: Color(0xFF427B58),
    matchBackground: Color(0x3379740E),
  );

  static const tokyoNight = DartHighlightTheme(
    name: 'Tokyo Night',
    background: Color(0xFF1A1B26),
    base: Color(0xFFC0CAF5),
    keyword: Color(0xFFBB9AF7),
    builtinType: Color(0xFF7AA2F7),
    string: Color(0xFF9ECE6A),
    comment: Color(0xFF565F89),
    number: Color(0xFFFF9E64),
    annotation: Color(0xFF7DCFFF),
    punctuation: Color(0xFFC0CAF5),
    function: Color(0xFF7DCFFF),
    matchBackground: Color(0x55BB9AF7),
  );

  static const catppuccin = DartHighlightTheme(
    name: 'Catppuccin Mocha',
    background: Color(0xFF1E1E2E),
    base: Color(0xFFCDD6F4),
    keyword: Color(0xFFCBA6F7),
    builtinType: Color(0xFF89B4FA),
    string: Color(0xFFA6E3A1),
    comment: Color(0xFF6C7086),
    number: Color(0xFFFAB387),
    annotation: Color(0xFFF5C2E7),
    punctuation: Color(0xFFCDD6F4),
    function: Color(0xFF89DCEB),
    matchBackground: Color(0x55CBA6F7),
  );

  static const oneLight = DartHighlightTheme(
    name: 'One Light',
    background: Color(0xFFFAFAFA),
    base: Color(0xFF383A42),
    keyword: Color(0xFFA626A4),
    builtinType: Color(0xFFC18401),
    string: Color(0xFF50A14F),
    comment: Color(0xFFA0A1A7),
    number: Color(0xFF986801),
    annotation: Color(0xFF4078F2),
    punctuation: Color(0xFF383A42),
    function: Color(0xFF4078F2),
    matchBackground: Color(0x334078F2),
  );

  static const nightOwl = DartHighlightTheme(
    name: 'Night Owl',
    background: Color(0xFF011627),
    base: Color(0xFFD6DEEB),
    keyword: Color(0xFFC792EA),
    builtinType: Color(0xFF7FDBCA),
    string: Color(0xFFECC48D),
    comment: Color(0xFF637777),
    number: Color(0xFFF78C6C),
    annotation: Color(0xFF82AAFF),
    punctuation: Color(0xFFD6DEEB),
    function: Color(0xFF82AAFF),
    matchBackground: Color(0x5582AAFF),
  );

  static const palenight = DartHighlightTheme(
    name: 'Palenight',
    background: Color(0xFF292D3E),
    base: Color(0xFFA6ACCD),
    keyword: Color(0xFFC792EA),
    builtinType: Color(0xFFFFD580),
    string: Color(0xFFC3E88D),
    comment: Color(0xFF676E95),
    number: Color(0xFFF78C6C),
    annotation: Color(0xFF82AAFF),
    punctuation: Color(0xFFA6ACCD),
    function: Color(0xFF82AAFF),
    matchBackground: Color(0x55C792EA),
  );

  static const synthwave = DartHighlightTheme(
    name: 'Synthwave',
    background: Color(0xFF262335),
    base: Color(0xFFF0EFF1),
    keyword: Color(0xFFF92AAD),
    builtinType: Color(0xFF36F9F6),
    string: Color(0xFFFEDE5D),
    comment: Color(0xFF848BBD),
    number: Color(0xFFF97E72),
    annotation: Color(0xFF72F1B8),
    punctuation: Color(0xFFF0EFF1),
    function: Color(0xFF36F9F6),
    matchBackground: Color(0x55F92AAD),
  );

  /// Every style the picker offers, in the order it shows them.
  static const List<DartHighlightTheme> all = [
    dark,
    light,
    midnight,
    paper,
    darcula,
    oneDark,
    monokai,
    dracula,
    nord,
    solarizedDark,
    solarizedLight,
    githubDark,
    gruvboxDark,
    gruvboxLight,
    tokyoNight,
    catppuccin,
    oneLight,
    nightOwl,
    palenight,
    synthwave,
  ];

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
