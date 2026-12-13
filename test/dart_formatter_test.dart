import 'package:dart_code_editor/services/dart_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('indents the body of a block', () {
    const source = 'void main() {\nprint(1);\n}\n';
    expect(DartFormatter.format(source), 'void main() {\n  print(1);\n}\n');
  });

  test('nests by brace depth', () {
    const source = 'class A {\nvoid f() {\nprint(1);\n}\n}\n';
    expect(
      DartFormatter.format(source),
      'class A {\n  void f() {\n    print(1);\n  }\n}\n',
    );
  });

  test('a closing bracket goes back one level', () {
    const source = 'void main() {\n  if (true) {\n    print(1);\n    }\n}\n';
    expect(
      DartFormatter.format(source),
      'void main() {\n  if (true) {\n    print(1);\n  }\n}\n',
    );
  });

  test('removes trailing spaces and collapses blank runs', () {
    const source = 'void main() {   \n\n\n\n  print(1);\n\n\n}\n';
    // One blank line survives where there was a run of them, and the trailing
    // space after the brace is gone.
    expect(DartFormatter.format(source), 'void main() {\n\n  print(1);\n\n}\n');
  });

  test('ends with exactly one newline', () {
    expect(DartFormatter.format('void main() {}'), 'void main() {}\n');
    expect(DartFormatter.format('void main() {}\n\n\n'), 'void main() {}\n');
  });

  test('braces inside strings and comments do not change the indent', () {
    const source =
        'void main() {\n'
        "  print('{');\n"
        '  // }\n'
        '  print(1);\n'
        '}\n';
    expect(DartFormatter.format(source), source);
  });

  test('a block comment is not indented as code inside it', () {
    const source =
        'void main() {\n'
        '  /*\n'
        '  a comment\n'
        '  */\n'
        '  print(1);\n'
        '}\n';
    expect(DartFormatter.format(source), source);
  });

  test('formatting twice changes nothing', () {
    const source = 'class A {\nvoid f() {\nprint(1);\n}\n}\n';
    final once = DartFormatter.format(source);
    expect(DartFormatter.format(once), once);
  });

  test('an empty file stays empty', () {
    expect(DartFormatter.format(''), '\n');
  });
}
