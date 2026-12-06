import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/text/input_text.dart';

void main() {
  test('zero-width space считается пустым вводом', () {
    expect(isBlankText('\u200B\u200B\u200B'), isTrue);
    expect(isBlankText(' \n\t '), isTrue);
    expect(isBlankText('\uFEFF'), isTrue);
  });

  test('обычный текст не считается пустым', () {
    expect(isBlankText('тест'), isFalse);
    expect(isBlankText(' \u200Bтест '), isFalse);
  });

  test('stripInvisibleFormatting убирает форматные символы', () {
    expect(stripInvisibleFormatting('a\u200Bb\uFEFFc'), 'abc');
  });
}
