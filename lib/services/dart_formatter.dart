/// A small, space-based tidy-up for Dart source.
///
/// It is deliberately not `dart format`. It fixes the things that go wrong
/// while typing on a phone: indentation that no longer matches the braces,
/// trailing spaces, runs of blank lines, and a missing final newline. It does
/// not reflow argument lists, wrap long lines, or reorder anything, because a
/// formatter that moves code around is not something a one-tap button should
/// do.
///
/// Braces inside strings and comments do not count towards the indentation.
class DartFormatter {
  const DartFormatter();

  static const String _indent = '  ';

  /// Returns [source] with indentation, spacing and blank lines tidied.
  static String format(String source) {
    final lines = source.split('\n');
    final output = <String>[];
    var depth = 0;
    var inBlockComment = false;

    for (final raw in lines) {
      final trimmed = raw.replaceAll(RegExp(r'[ \t]+$'), '').trim();

      if (trimmed.isEmpty) {
        // One blank line at most, and never at the very start.
        if (output.isEmpty || output.last.isEmpty) continue;
        output.add('');
        continue;
      }

      // A line that closes a block is written one level out, then the closing
      // bracket itself takes the depth back down.
      final closesFirst =
          !inBlockComment &&
          (trimmed.startsWith('}') ||
              trimmed.startsWith(')') ||
              trimmed.startsWith(']'));
      final lineDepth = closesFirst ? (depth > 0 ? depth - 1 : 0) : depth;

      output.add('${_indent * lineDepth}$trimmed');

      final scan = _scan(trimmed, inBlockComment);
      inBlockComment = scan.inBlockComment;
      depth += scan.depthChange;
      if (depth < 0) depth = 0;
    }

    // A file ends with exactly one newline, and never with a blank line.
    while (output.isNotEmpty && output.last.isEmpty) {
      output.removeLast();
    }
    return '${output.join('\n')}\n';
  }

  /// Counts the brackets that change indentation, ignoring the ones inside
  /// strings and comments.
  static _BracketScan _scan(String line, bool inBlockComment) {
    var depthChange = 0;
    var index = 0;
    var blockComment = inBlockComment;
    String? quote; // the open string delimiter, if any

    while (index < line.length) {
      final rest = line.substring(index);

      if (blockComment) {
        final end = rest.indexOf('*/');
        if (end == -1) return _BracketScan(depthChange, true);
        index += end + 2;
        blockComment = false;
        continue;
      }

      final openQuote = quote;
      if (openQuote != null) {
        if (rest.startsWith('\\')) {
          index += 2;
          continue;
        }
        if (rest.startsWith(openQuote)) {
          index += openQuote.length;
          quote = null;
          continue;
        }
        index++;
        continue;
      }

      if (rest.startsWith('//')) break;
      if (rest.startsWith('/*')) {
        blockComment = true;
        index += 2;
        continue;
      }

      String? opened;
      for (final delimiter in const ["'''", '"""', "'", '"']) {
        if (rest.startsWith(delimiter)) {
          opened = delimiter;
          break;
        }
      }
      if (opened != null) {
        quote = opened;
        index += opened.length;
        continue;
      }

      final char = line[index];
      if (char == '{' || char == '[' || char == '(') depthChange++;
      if (char == '}' || char == ']' || char == ')') depthChange--;
      index++;
    }
    return _BracketScan(depthChange, blockComment);
  }
}

class _BracketScan {
  const _BracketScan(this.depthChange, this.inBlockComment);

  final int depthChange;
  final bool inBlockComment;
}
