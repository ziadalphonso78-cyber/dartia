import 'package:dart_code_editor/services/dart_source_scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('maskDartSource', () {
    test('keeps the length and the newlines of the source', () {
      const source = "void main() {\n  print('hi {there}');\n  // a { note\n}\n";
      final masked = maskDartSource(source);
      expect(masked.length, source.length);
      expect(masked.split('\n').length, source.split('\n').length);
    });

    test('blanks strings and comments, and leaves code alone', () {
      const source = "void main() {\n  print('hi {there}');\n}\n";
      final masked = maskDartSource(source);
      expect(masked.contains('{there}'), isFalse);
      expect(masked.contains('main'), isTrue);
      expect(masked.contains('print'), isTrue);
    });

    test('blanks a block comment and a triple-quoted string', () {
      const source = "/* { */\nfinal s = '''{ not code }''';\n";
      final masked = maskDartSource(source);
      expect(masked.contains('{ not code }'), isFalse);
      expect(masked.contains('final s ='), isTrue);
    });

    test('leaves the braces of real code countable', () {
      const source = "void main() {\n  print('}');\n}\n";
      final offsets = codeBracketOffsets(source);
      // main(), print() and the block's two braces: six, and the brace inside
      // the string is not one of them.
      expect(offsets.length, 6);
      expect(offsets.where((offset) => source[offset] == '}').length, 1);
      expect(offsets.where((offset) => source[offset] == '{').length, 1);
    });
  });

  group('dartDirectives', () {
    test('reads an import with a prefix and a combinator', () {
      const source =
          "import 'dart:async';\n"
          "import 'module.dart' as m show greet;\n"
          '\n'
          'void main() {}\n';
      final directives = dartDirectives(source);
      expect(directives.length, 2);
      expect(directives.first.kind, DartDirectiveKind.import);
      expect(directives.first.uri, 'dart:async');
      expect(directives.first.isDart, isTrue);
      expect(directives.first.isLocal, isFalse);
      expect(directives.last.uri, 'module.dart');
      expect(directives.last.isLocal, isTrue);
      expect(directives.last.prefix, 'm');
      expect(directives.last.combinators, <String>['show greet']);
      expect(directives.last.line, 1);
    });

    test('tells a part from a part of', () {
      expect(dartDirectives("part 'a.dart';\n").single.kind,
          DartDirectiveKind.part);
      expect(dartDirectives("part 'a.dart';\n").single.uri, 'a.dart');
      expect(dartDirectives("part of 'b.dart';\n").single.kind,
          DartDirectiveKind.partOf);
      expect(dartDirectives("part of 'b.dart';\n").single.uri, 'b.dart');
    });

    test('reads a directive that runs over two lines', () {
      const source = "import 'dart:async'\n    show Timer;\nvoid main() {}\n";
      final directive = dartDirectives(source).single;
      expect(directive.line, 0);
      expect(directive.endLine, 1);
      expect(directive.uri, 'dart:async');
      expect(directive.combinators, <String>['show Timer']);
    });

    test('ignores a line that only looks like an import', () {
      const source = "void main() {\n  print('import 1.dart;');\n}\n";
      expect(dartDirectives(source), isEmpty);
    });
  });

  group('topLevelDeclarations', () {
    test('finds classes and functions, not locals', () {
      const source =
          "import 'dart:async';\n"
          '\n'
          'class A {\n'
          '  void m() {}\n'
          '}\n'
          '\n'
          'void main() {\n'
          '  final x = 1;\n'
          '  print(x);\n'
          '}\n';
      final names = topLevelDeclarations(source);
      expect(names.keys, containsAll(<String>['A', 'main']));
      expect(names.containsKey('x'), isFalse);
      expect(names.containsKey('m'), isFalse);
      expect(names['A'], 2);
    });

    test('finds a main with no return type', () {
      expect(declaresMain('main() {\n}\n'), isTrue);
      expect(declaresMain('void main(List<String> args) {\n}\n'), isTrue);
      expect(declaresMain('class A {}\n'), isFalse);
    });
  });
}
