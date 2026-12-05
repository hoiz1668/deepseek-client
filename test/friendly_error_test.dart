import 'package:deepchat/core/errors/friendly_error.dart';
import 'package:deepchat/core/errors/import_exception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ошибка размера архива показывается с реальным размером', () {
    const message =
        'ZIP весит 312 МБ, а поддерживается до 1 ГБ. '
        'Импортируйте архив меньшего размера.';

    expect(friendlyError(const ImportTooLargeException(message)), message);
  });

  test('обычная FormatException про размер остаётся обезличенной', () {
    expect(
      friendlyError(const FormatException('Файл слишком большой')),
      'Файл слишком большой. Уменьшите его и повторите.',
    );
  });
}
