/// A single suggestion shown in the autocomplete popup.
class Suggestion {
  const Suggestion(this.label, this.insertText, {this.detail = ''});

  final String label;
  final String insertText;
  final String detail;
}

/// Lightweight, on-device autocomplete: static Dart snippets/keywords plus
/// identifiers scanned from the current file. This is intentionally not a
/// full language server — see the README for how to swap in a real one
/// (e.g. talking to the Dart analysis server over a backend) later.
class AutocompleteService {
  static const List<Suggestion> _staticSuggestions = [
    Suggestion('void main()', 'void main() {\n  \n}', detail: 'entry point'),
    Suggestion(
      'class',
      'class ClassName {\n  \n}',
      detail: 'class declaration',
    ),
    Suggestion('if', 'if (condition) {\n  \n}', detail: 'statement'),
    Suggestion(
      'ifelse',
      'if (condition) {\n  \n} else {\n  \n}',
      detail: 'statement',
    ),
    Suggestion(
      'for',
      'for (var i = 0; i < length; i++) {\n  \n}',
      detail: 'loop',
    ),
    Suggestion('forEach', 'for (final item in items) {\n  \n}', detail: 'loop'),
    Suggestion('while', 'while (condition) {\n  \n}', detail: 'loop'),
    Suggestion(
      'switch',
      'switch (value) {\n  case _:\n    break;\n}',
      detail: 'statement',
    ),
    Suggestion(
      'try',
      'try {\n  \n} catch (e) {\n  \n}',
      detail: 'error handling',
    ),
    Suggestion('print', 'print();', detail: 'stdout'),
    Suggestion(
      'Future',
      'Future<void> function() async {\n  \n}',
      detail: 'async function',
    ),
    Suggestion('import', "import 'package:';", detail: 'directive'),
    Suggestion(
      'StatelessWidget',
      'class Name extends StatelessWidget {\n  const Name({super.key});\n\n  @override\n  Widget build(BuildContext context) {\n    return Placeholder();\n  }\n}',
      detail: 'Flutter widget',
    ),
    Suggestion(
      'StatefulWidget',
      'class Name extends StatefulWidget {\n  const Name({super.key});\n\n  @override\n  State<Name> createState() => _NameState();\n}\n\nclass _NameState extends State<Name> {\n  @override\n  Widget build(BuildContext context) {\n    return Placeholder();\n  }\n}',
      detail: 'Flutter widget',
    ),
  ];

  /// Returns suggestions matching [prefix] (case-insensitive, prefix match),
  /// merging static snippets with identifiers already used in [source].
  List<Suggestion> suggestionsFor(String prefix, String source) {
    if (prefix.isEmpty) return const [];
    final lower = prefix.toLowerCase();

    final results = <Suggestion>[
      ..._staticSuggestions.where(
        (s) => s.label.toLowerCase().startsWith(lower),
      ),
    ];

    final identifierPattern = RegExp(r'\b[A-Za-z_][A-Za-z0-9_]*\b');
    final seen = <String>{for (final s in results) s.label};
    for (final match in identifierPattern.allMatches(source)) {
      final word = match.group(0)!;
      if (word.length > prefix.length &&
          word.toLowerCase().startsWith(lower) &&
          seen.add(word)) {
        results.add(Suggestion(word, word, detail: 'used in file'));
      }
    }

    return results.take(20).toList();
  }
}
