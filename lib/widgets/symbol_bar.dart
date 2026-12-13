import 'package:material_ui/material_ui.dart';

/// The characters that are painful to reach on a phone keyboard, one tap away.
///
/// A phone keyboard hides braces, brackets, semicolons, quotes, the arrow, the
/// underscore and the dollar sign behind one or two layout switches, and Dart
/// code is made of them.
class SymbolBar extends StatelessWidget {
  const SymbolBar({
    super.key,
    required this.onInsert,
    required this.onSnippets,
  });

  final ValueChanged<String> onInsert;

  /// Opens the snippet list. A snippet is more than a character, so it is not
  /// one of [keys]: it needs its own button.
  final VoidCallback onSnippets;

  /// The label on the key, and the text it puts into the buffer. Tab inserts
  /// two spaces, which is what the editor's indentation uses.
  static const List<(String, String)> keys = [
    ('{', '{'),
    ('}', '}'),
    ('[', '['),
    (']', ']'),
    ('(', '('),
    (')', ')'),
    (';', ';'),
    ("'", "'"),
    ('"', '"'),
    ('=>', ' => '),
    ('_', '_'),
    ('\$', '\$'),
    ('Tab', '  '),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        itemCount: keys.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          if (index == keys.length) {
            return OutlinedButton.icon(
              onPressed: onSnippets,
              icon: const Icon(Icons.notes, size: 16),
              label: const Text('Snippets'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(42, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(fontSize: 12),
              ),
            );
          }
          final (label, text) = keys[index];
          return OutlinedButton(
            onPressed: () => onInsert(text),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(42, 34),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
            child: Text(label),
          );
        },
      ),
    );
  }
}
