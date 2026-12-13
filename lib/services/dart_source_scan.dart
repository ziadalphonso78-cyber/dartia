/// One scan of Dart source, shared by everything that has to tell code from
/// text.
///
/// The bracket matcher, the project bundler and the linter all need the same
/// answer to one question: which characters are code, and which are inside a
/// string or a comment. Answering it once keeps them from drifting apart, and
/// leaves one place that knows about triple quotes and block comments.
///
/// The mask keeps the length of the source and every newline, so an offset
/// found while looking at the mask is the same offset in the file the user is
/// editing. That is what lets a tool report a position it found in code back as
/// a line in the real file.
library;

const String _openers = '{[(';
const String _closers = '}])';

/// [text] with every comment and every string literal blanked out.
///
/// The quotes themselves go too, so what is left is only code: keywords,
/// names, operators and punctuation. Length and newlines are preserved.
String maskDartSource(String text) {
  final units = text.codeUnits.toList(growable: false);
  final masked = List<int>.of(units);

  void blank(int start, int end) {
    final stop = end < masked.length ? end : masked.length;
    for (var i = start; i < stop; i++) {
      if (masked[i] == 0x0A || masked[i] == 0x0D) continue;
      masked[i] = 0x20;
    }
  }

  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == '/' && i + 1 < text.length && text[i + 1] == '/') {
      final newline = text.indexOf('\n', i);
      final end = newline < 0 ? text.length : newline;
      blank(i, end);
      i = end;
      continue;
    }
    if (ch == '/' && i + 1 < text.length && text[i + 1] == '*') {
      final close = text.indexOf('*/', i + 2);
      final end = close < 0 ? text.length : close + 2;
      blank(i, end);
      i = end;
      continue;
    }
    if (ch == "'" || ch == '"') {
      final triple = text.startsWith('$ch$ch$ch', i);
      final delimiter = triple ? '$ch$ch$ch' : ch;
      var j = i + delimiter.length;
      while (j < text.length) {
        if (text[j] == '\\') {
          j += 2;
          continue;
        }
        if (text.startsWith(delimiter, j)) {
          j += delimiter.length;
          break;
        }
        if (!triple && text[j] == '\n') break;
        j++;
      }
      final end = j > text.length ? text.length : j;
      blank(i, end);
      i = end;
      continue;
    }
    i++;
  }
  return String.fromCharCodes(masked);
}

/// The zero-based line [offset] sits on.
int lineOfOffset(String text, int offset) {
  final end = offset < text.length ? offset : text.length;
  var line = 0;
  for (var i = 0; i < end; i++) {
    if (text.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

/// The zero-based column [offset] sits at on its line.
int columnOfOffset(String text, int offset) {
  final end = offset < text.length ? offset : text.length;
  if (end <= 0) return 0;
  final newline = text.lastIndexOf('\n', end - 1);
  return end - (newline + 1);
}

/// The kinds of directive a Dart file can carry at its top level.
enum DartDirectiveKind { import, export, part, partOf, library }

/// One directive, as it is written in the file.
class DartDirective {
  const DartDirective({
    required this.kind,
    required this.uri,
    required this.source,
    required this.line,
    required this.endLine,
    this.prefix,
    this.combinators = const <String>[],
  });

  final DartDirectiveKind kind;

  /// The URI the directive names, or '' when it names none (`library foo;`,
  /// `part of foo;`).
  final String uri;

  /// The directive exactly as written, comments included.
  final String source;

  /// Zero-based line the directive starts on.
  final int line;

  /// Zero-based line holding the `;`.
  final int endLine;

  /// The name in `as name`, when the directive has one.
  final String? prefix;

  /// Every `show ...` / `hide ...` clause, in the order written.
  final List<String> combinators;

  bool get isDart => uri.startsWith('dart:');
  bool get isPackage => uri.startsWith('package:');

  /// True when the URI names a file next to this one, rather than a library
  /// that comes from somewhere else.
  bool get isLocal => uri.isNotEmpty && !isDart && !isPackage;
}

final RegExp _directiveKeyword = RegExp(r'^(import|export|part|library)\b');
final RegExp _partOfKeyword = RegExp(r'^part\s+of\b');
final RegExp _uriPattern = RegExp(
  r'''(?:import|export|part(?:\s+of)?)\s+(?:'([^']*)'|"([^"]*)")''',
);
final RegExp _prefixPattern = RegExp(r'\bas\s+([A-Za-z_$][\w$]*)');
final RegExp _combinatorPattern = RegExp(r'\b(?:show|hide)\s+[^;]+');

/// Every top-level directive in [text], in the order they appear.
///
/// Directives are read from the masked source, so a line that only looks like
/// an import because it sits inside a string or a comment is not one, and the
/// URI is read from the source itself, where it is still written out.
List<DartDirective> dartDirectives(String text) {
  final maskedLines = maskDartSource(text).split('\n');
  final lines = text.split('\n');
  final directives = <DartDirective>[];
  var i = 0;
  while (i < maskedLines.length) {
    final trimmed = maskedLines[i].trim();
    final keyword = _directiveKeyword.firstMatch(trimmed);
    if (keyword == null) {
      i++;
      continue;
    }
    var end = i;
    var statement = trimmed;
    while (!statement.endsWith(';') && end + 1 < maskedLines.length) {
      end++;
      statement = '$statement ${maskedLines[end].trim()}';
    }
    final source = lines.sublist(i, end + 1).join('\n');
    final uriMatch = _uriPattern.firstMatch(source);
    final uri = uriMatch == null
        ? ''
        : (uriMatch.group(1) ?? uriMatch.group(2) ?? '');
    final prefixMatch = _prefixPattern.firstMatch(source);
    final combinators = _combinatorPattern
        .allMatches(source)
        .map((match) => match.group(0)!.trim())
        .toList();
    directives.add(
      DartDirective(
        kind: _kindOf(keyword.group(1)!, trimmed),
        uri: uri,
        source: source,
        line: i,
        endLine: end,
        prefix: prefixMatch?.group(1),
        combinators: combinators,
      ),
    );
    i = end + 1;
  }
  return directives;
}

DartDirectiveKind _kindOf(String keyword, String trimmed) {
  switch (keyword) {
    case 'import':
      return DartDirectiveKind.import;
    case 'export':
      return DartDirectiveKind.export;
    case 'library':
      return DartDirectiveKind.library;
  }
  return _partOfKeyword.hasMatch(trimmed)
      ? DartDirectiveKind.partOf
      : DartDirectiveKind.part;
}

final RegExp _namedDeclaration = RegExp(
  r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
  r'(?:class|enum|mixin|typedef)\s+([A-Za-z_$][\w$]*)',
);
final RegExp _extensionDeclaration = RegExp(
  r'^extension\s+(?:type\s+)?([A-Za-z_$][\w$]*)',
);
final RegExp _accessorDeclaration = RegExp(
  r'^(?:[A-Za-z_$][\w$<>?,]*\s+)+(?:get|set)\s+([A-Za-z_$][\w$]*)',
);
final RegExp _modifierDeclaration = RegExp(
  r'^(?:const|final|var|late)\s+(?:[A-Za-z_$][\w$<>?,]*\s+)?'
  r'([A-Za-z_$][\w$]*)\s*(?:=|;)',
);
final RegExp _typedDeclaration = RegExp(
  r'^(?:[A-Za-z_$][\w$<>?,]*\s+)+([A-Za-z_$][\w$]*)\s*=',
);
final RegExp _functionDeclaration = RegExp(
  r'^(?:[A-Za-z_$][\w$<>?,]*\s+)+([A-Za-z_$][\w$]*)\s*(?:<[^>]*>)?\s*\(',
);
final RegExp _bareFunction = RegExp(r'^([A-Za-z_$][\w$]*)\s*\(');

/// The names a file declares at its top level, mapped to the zero-based line
/// they are declared on.
///
/// This is a line-by-line reading, not a parser: it is enough to spot a name
/// declared twice once two files become one library, which is what the bundler
/// needs before it sends anything.
Map<String, int> topLevelDeclarations(String text) {
  final maskedLines = maskDartSource(text).split('\n');
  final found = <String, int>{};
  var depth = 0;
  for (var i = 0; i < maskedLines.length; i++) {
    final line = maskedLines[i];
    if (depth == 0) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) {
        final name = _declaredName(trimmed);
        if (name != null) found.putIfAbsent(name, () => i);
      }
    }
    for (final unit in line.codeUnits) {
      if (unit == 0x7B) {
        depth++;
      } else if (unit == 0x7D) {
        depth--;
        if (depth < 0) depth = 0;
      }
    }
  }
  return found;
}

String? _declaredName(String trimmed) {
  final patterns = <RegExp>[
    _namedDeclaration,
    _extensionDeclaration,
    _accessorDeclaration,
    _modifierDeclaration,
    _typedDeclaration,
    _functionDeclaration,
    _bareFunction,
  ];
  for (final pattern in patterns) {
    final match = pattern.firstMatch(trimmed);
    if (match != null) return match.group(1);
  }
  return null;
}

/// True when [text] declares a `main`, which is the only thing a run needs.
bool declaresMain(String text) => topLevelDeclarations(text).containsKey('main');

/// The bracket characters of [text] that are code, in order, as offsets.
///
/// Same scan as the mask, kept here so a caller that needs the brackets does
/// not walk the source a second time with its own rules.
List<int> codeBracketOffsets(String text) {
  final masked = maskDartSource(text);
  final offsets = <int>[];
  for (var i = 0; i < masked.length; i++) {
    final ch = masked[i];
    if (_openers.contains(ch) || _closers.contains(ch)) offsets.add(i);
  }
  return offsets;
}
