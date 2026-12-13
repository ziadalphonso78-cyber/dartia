import 'package:dart_code_editor/services/bracket_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('matchingBrackets', () {
    test('pairs the bracket before the caret with its partner', () {
      const text = 'void main() {}';
      // The caret is between the '(' and the ')': the pair is 9 and 10.
      expect(matchingBrackets(text, 11), {9, 10});
    });

    test('pairs a closer with the opener before it', () {
      const text = 'foo(a, b)';
      expect(matchingBrackets(text, 8), {3, 8});
    });

    test('nested brackets match their own level', () {
      const text = '{ [ () ] }';
      expect(matchingBrackets(text, 0), {0, 9});
      expect(matchingBrackets(text, 2), {2, 7});
      expect(matchingBrackets(text, 4), {4, 5});
    });

    test('ignores brackets inside strings and comments', () {
      const text = "var s = '{';\n// }\nvar t = 1;";
      // The '{' at 9 is inside a string, the '}' in the comment is skipped, so
      // neither has a partner.
      expect(matchingBrackets(text, 10), isEmpty);
      expect(matchingBrackets(text, 16), isEmpty);
    });

    test('an unbalanced bracket has no partner', () {
      expect(matchingBrackets('foo(', 4), isEmpty);
    });

    test('nothing to match in plain text', () {
      expect(matchingBrackets('just words', 4), isEmpty);
    });
  });

  group('foldableBlockAt', () {
    test('finds the block the caret is inside', () {
      const text = 'void main() {\n  print(1);\n  print(2);\n}\n';
      final block = foldableBlockAt(text, 20);
      expect(block, isNotNull);
      expect(block!.openLine, 0);
      expect(block.closeLine, 3);
      expect(block.hiddenLines, 2);
    });

    test('takes the innermost block', () {
      const text = 'void main() {\n  if (true) {\n    print(1);\n  }\n}\n';
      final block = foldableBlockAt(text, 35);
      expect(block!.openLine, 1);
      expect(block.closeLine, 3);
    });

    test('a one-line block has nothing to hide', () {
      expect(foldableBlockAt('void main() {}\n', 12), isNull);
    });

    test('the caret outside any block finds nothing', () {
      expect(foldableBlockAt('int a = 1;\n', 4), isNull);
    });
  });
}
