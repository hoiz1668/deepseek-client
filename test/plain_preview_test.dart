import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/text/plain_preview.dart';

void main() {
  group('plainPreview', () {
    test('убирает инлайн-выделения', () {
      expect(
        plainPreview('**Жирный** и *курсив* и ~~зачёркнутый~~'),
        'Жирный и курсив и зачёркнутый',
      );
      expect(plainPreview('___важно___'), 'важно');
      expect(plainPreview('snake_case_не_трогаем'), 'snake_case_не_трогаем');
    });

    test('убирает заголовки, списки, цитаты и горизонтальные линии', () {
      expect(
        plainPreview(
          '# Заголовок\n\n- пункт 1\n- пункт 2\n> цитата\n---\n1. шаг',
        ),
        'Заголовок пункт 1 пункт 2 цитата шаг',
      );
    });

    test('ссылки и картинки оставляют только текст', () {
      expect(
        plainPreview(
          'Ссылка [DeepSeek](https://deepseek.com) и ![фото](img.png)',
        ),
        'Ссылка DeepSeek и фото',
      );
    });

    test('код сворачивается, инлайн-код остаётся текстом', () {
      expect(
        plainPreview('Смотри `workspace_run` и **важно**'),
        'Смотри workspace_run и важно',
      );
      final fenced = plainPreview('```dart\nprint(1);\n```\nГотово');
      expect(fenced, contains('[код]'));
      expect(fenced, contains('Готово'));
      expect(fenced, isNot(contains('print')));
    });

    test('таблицы, HTML и LaTeX очищаются', () {
      expect(plainPreview('| A | B |\n|---|---|\n| 1 | 2 |'), 'A B 1 2');
      expect(plainPreview('<b>жирный</b><br>текст'), 'жирный текст');
      expect(plainPreview(r'Формула $E=mc^2$ готова'), 'Формула E=mc^2 готова');
    });

    test('схлопывает пробелы и обрезает по графемам', () {
      expect(plainPreview('  много\n\n   пробелов  '), 'много пробелов');
      expect(plainPreview('абвгд', maxLength: 3), 'абв…');
      expect(plainPreview('😀😀😀', maxLength: 2), '😀😀…');
      expect(plainPreview(''), '');
    });
  });
}
