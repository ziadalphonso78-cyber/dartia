/// A ready-made piece of Dart, inserted where the caret is.
///
/// [body] uses `$0` for where the caret should land, and `${1:name}` for a
/// piece of text that is selected after insertion so it can be typed over.
class DartSnippet {
  const DartSnippet({required this.label, required this.body});

  final String label;
  final String body;
}

/// The snippets the editor offers, in the order it lists them.
///
/// They are deliberately short and Dart-specific: the point is not to write the
/// program, it is to stop typing `for (var i = 0; i < n; i++) {` on a phone
/// keyboard.
const List<DartSnippet> dartSnippets = [
  DartSnippet(label: 'main', body: 'void main() {\n  \$0\n}\n'),
  DartSnippet(label: 'class', body: 'class \${1:Name} {\n  \$0\n}\n'),
  DartSnippet(label: 'function', body: 'void \${1:name}() {\n  \$0\n}\n'),
  DartSnippet(label: 'if', body: 'if (\${1:condition}) {\n  \$0\n}\n'),
  DartSnippet(label: 'else', body: 'else {\n  \$0\n}\n'),
  DartSnippet(
    label: 'for',
    body: 'for (var i = 0; i < \${1:count}; i++) {\n  \$0\n}\n',
  ),
  DartSnippet(
    label: 'for in',
    body: 'for (final \${1:item} in \${2:items}) {\n  \$0\n}\n',
  ),
  DartSnippet(label: 'while', body: 'while (\${1:condition}) {\n  \$0\n}\n'),
  DartSnippet(
    label: 'try',
    body: 'try {\n  \$0\n} on \${1:Exception} catch (error) {\n  print(error);\n}\n',
  ),
  DartSnippet(
    label: 'switch',
    body: 'switch (\${1:value}) {\n  case \${2:one}:\n    \$0\n    break;\n}\n',
  ),
  DartSnippet(
    label: 'list',
    body: 'final \${1:items} = <\${2:String}>[\$0];\n',
  ),
  DartSnippet(
    label: 'map',
    body: 'final \${1:values} = <\${2:String}, \${3:int}>{\$0};\n',
  ),
];

/// What one snippet becomes when it is inserted.
class ExpandedSnippet {
  const ExpandedSnippet({
    required this.text,
    required this.caretOffset,
    this.selectionLength = 0,
  });

  final String text;

  /// Where the caret goes, counted from the start of [text].
  final int caretOffset;

  /// How much text after the caret is selected (the first placeholder), so the
  /// user can type over it.
  final int selectionLength;
}

/// Turns a snippet body into the text to insert and where to put the caret.
///
/// `$0` marks the caret; `${1:name}` marks a placeholder, which is selected so
/// typing replaces it. Anything else is inserted as it stands.
ExpandedSnippet expandSnippet(String body) {
  final buffer = StringBuffer();
  var caret = -1;
  var selectionLength = 0;
  var selectedFirst = false;
  var i = 0;
  while (i < body.length) {
    if (body.startsWith(r'$0', i)) {
      if (caret < 0 && !selectedFirst) caret = buffer.length;
      i += 2;
      continue;
    }
    if (body.startsWith(r'${', i)) {
      final close = body.indexOf('}', i);
      if (close > i) {
        final inner = body.substring(i + 2, close);
        final colon = inner.indexOf(':');
        if (colon > 0) {
          final placeholderIndex = inner.substring(0, colon);
          final content = inner.substring(colon + 1);
          if (placeholderIndex == '1' && !selectedFirst) {
            caret = buffer.length;
            selectionLength = content.length;
            selectedFirst = true;
          }
          buffer.write(content);
          i = close + 1;
          continue;
        }
      }
    }
    buffer.write(body[i]);
    i++;
  }
  final text = buffer.toString();
  return ExpandedSnippet(
    text: text,
    caretOffset: caret < 0 ? text.length : caret,
    selectionLength: selectionLength,
  );
}
