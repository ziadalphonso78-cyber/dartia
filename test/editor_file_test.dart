import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dart_code_editor/models/editor_file.dart';

void main() {
  late EditorFile file;

  tearDown(() => file.dispose());

  test('a freshly opened file is not dirty', () {
    file = EditorFile(name: 'notes.dart', content: 'void main() {}\n');
    expect(file.isDirty.value, isFalse);
  });

  test('moving the cursor does not mark the file dirty', () {
    file = EditorFile(name: 'notes.dart', content: 'void main() {}\n');

    file.controller.selection = const TextSelection.collapsed(offset: 5);

    expect(
      file.isDirty.value,
      isFalse,
      reason: 'selection changes are not edits',
    );
  });

  test('moving the cursor after a save does not bring the dot back', () {
    file = EditorFile(name: 'notes.dart', content: 'abc');
    file.controller.text = 'abcd';
    file.markSaved('abcd');
    expect(file.isDirty.value, isFalse);

    file.controller.selection = const TextSelection.collapsed(offset: 2);

    expect(file.isDirty.value, isFalse);
  });

  test('editing marks the file dirty', () {
    file = EditorFile(name: 'notes.dart', content: 'abc');

    file.controller.text = 'abcd';

    expect(file.isDirty.value, isTrue);
  });

  test('undoing back to the saved text clears the dirty flag', () {
    file = EditorFile(name: 'notes.dart', content: 'abc');
    file.controller.text = 'abcd';
    expect(file.isDirty.value, isTrue);

    file.controller.text = 'abc';

    expect(file.isDirty.value, isFalse);
  });

  test('markSaved records the text that was written', () {
    file = EditorFile(name: 'notes.dart', content: 'abc');
    file.controller.text = 'abcd';

    file.markSaved('abcd');

    expect(file.isDirty.value, isFalse);
    file.controller.text = 'abcde';
    expect(file.isDirty.value, isTrue);
  });

  test('text typed during a save keeps the file dirty', () {
    file = EditorFile(name: 'notes.dart', content: 'abc');
    file.controller.text = 'abcd';

    // The save wrote "abc" and the user kept typing before it finished.
    file.markSaved('abc');

    expect(file.isDirty.value, isTrue);
  });

  test('the dirty notifier fires once per state change, not per keystroke', () {
    file = EditorFile(name: 'notes.dart', content: '');
    var notifications = 0;
    file.isDirty.addListener(() => notifications++);

    file.controller.text = 'a';
    file.controller.text = 'ab';
    file.controller.text = 'abc';

    expect(notifications, 1);
    expect(file.isDirty.value, isTrue);
  });
}
