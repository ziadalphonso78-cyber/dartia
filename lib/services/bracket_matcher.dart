/// Finds the bracket that belongs to the one at the caret.
///
/// The scan is deliberately small: it walks the text once, skipping string
/// literals and comments so a `{` inside a string does not count. Matching is
/// then a depth walk over that list, which is what an editor needs to paint the
/// pair.
library;

import 'dart_source_scan.dart' as scan;

const _openers = '{[(';
const _closers = '}])';

/// The offset of every bracket in [text] that is code, not text in a string or
/// a comment.
///
/// The scan itself lives in `dart_source_scan.dart`, next to the mask the
/// bundler and the linter use: the editor, the run and the checks all need the
/// same answer to "is this character code", so there is one place that knows
/// how to skip a string, a raw string and a block comment.
List<int> codeBracketOffsets(String text) => scan.codeBracketOffsets(text);

/// The two offsets to paint: the bracket at (or just before) [caret] and its
/// partner. Empty when the caret is not on a bracket or nothing matches.
Set<int> matchingBrackets(String text, int caret) {
  if (text.isEmpty) return const <int>{};
  final brackets = codeBracketOffsets(text);
  if (brackets.isEmpty) return const <int>{};

  for (final candidate in <int>[caret, caret - 1]) {
    if (candidate < 0 || candidate >= text.length) continue;
    final index = brackets.indexOf(candidate);
    if (index < 0) continue;
    final ch = text[candidate];
    final partner = _openers.contains(ch)
        ? _partnerForward(text, brackets, index, ch)
        : _partnerBackward(text, brackets, index, ch);
    if (partner != null) return <int>{candidate, partner};
  }
  return const <int>{};
}

int? _partnerForward(
  String text,
  List<int> brackets,
  int index,
  String opener,
) {
  final closer = _closers[_openers.indexOf(opener)];
  var depth = 0;
  for (var i = index; i < brackets.length; i++) {
    final ch = text[brackets[i]];
    if (ch == opener) {
      depth++;
    } else if (ch == closer) {
      depth--;
      if (depth == 0) return brackets[i];
    }
  }
  return null;
}

int? _partnerBackward(
  String text,
  List<int> brackets,
  int index,
  String closer,
) {
  final opener = _openers[_closers.indexOf(closer)];
  var depth = 0;
  for (var i = index; i >= 0; i--) {
    final ch = text[brackets[i]];
    if (ch == closer) {
      depth++;
    } else if (ch == opener) {
      depth--;
      if (depth == 0) return brackets[i];
    }
  }
  return null;
}

/// The block around [caret] that folding can close: the nearest opening brace
/// that has a matching closer after it.
///
/// Returns the offsets of the two braces and the line numbers they are on, or
/// null when the caret is not inside a block.
class FoldableBlock {
  const FoldableBlock({
    required this.openOffset,
    required this.closeOffset,
    required this.openLine,
    required this.closeLine,
  });

  final int openOffset;
  final int closeOffset;
  final int openLine;
  final int closeLine;

  /// How many whole lines disappear when this block is folded.
  int get hiddenLines => closeLine - openLine - 1;
}

FoldableBlock? foldableBlockAt(String text, int caret) {
  final brackets = codeBracketOffsets(text);
  var best = -1;
  for (var i = 0; i < brackets.length; i++) {
    if (text[brackets[i]] != '{') continue;
    final close = _partnerForward(text, brackets, i, '{');
    if (close == null) continue;
    final open = brackets[i];
    if (caret >= open && caret <= close) {
      // The innermost block wins: keep the last opening brace before the caret.
      if (best < 0 || open > brackets[best]) best = i;
    }
  }
  if (best < 0) return null;
  final open = brackets[best];
  final close = _partnerForward(text, brackets, best, '{')!;
  final openLine = '\n'.allMatches(text.substring(0, open)).length;
  final closeLine = '\n'.allMatches(text.substring(0, close)).length;
  if (closeLine <= openLine) return null;
  return FoldableBlock(
    openOffset: open,
    closeOffset: close,
    openLine: openLine,
    closeLine: closeLine,
  );
}
