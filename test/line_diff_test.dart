import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/text/line_diff.dart';

void main() {
  test('diff показывает удалённые и добавленные строки', () {
    final diff = lineDiff('a\nb\nc', 'a\nB\nc');
    expect(diff.map((line) => '${line.kind.name}:${line.text}'), [
      'context:a',
      'removed:b',
      'added:B',
      'context:c',
    ]);
  });

  test('одинаковый текст не содержит изменений', () {
    final diff = lineDiff('same\ntext', 'same\ntext');
    expect(diff.every((line) => line.kind == DiffKind.context), isTrue);
  });

  test('большой файл не строит гигантский diff', () {
    final oldText = List.generate(1000, (i) => 'old $i').join('\n');
    final newText = List.generate(1000, (i) => 'new $i').join('\n');
    final diff = lineDiff(oldText, newText);
    expect(diff.length, lessThanOrEqualTo(800));
  });
}
