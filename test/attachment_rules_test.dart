import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/files/attachment_rules.dart';

void main() {
  group('AttachmentRules', () {
    test('изображения ограничены 64 MiB', () {
      expect(
        AttachmentRules.validate(
          filename: 'photo.png',
          sizeBytes: AttachmentRules.imageMaxBytes,
        ),
        isNull,
      );
      expect(
        AttachmentRules.validate(
          filename: 'photo.png',
          sizeBytes: AttachmentRules.imageMaxBytes + 1,
        ),
        AttachmentProblem.tooLarge,
      );
    });

    test('документы ограничены 100 MiB', () {
      expect(
        AttachmentRules.validate(
          filename: 'report.pdf',
          sizeBytes: AttachmentRules.documentMaxBytes,
        ),
        isNull,
      );
      expect(
        AttachmentRules.validate(
          filename: 'report.pdf',
          sizeBytes: AttachmentRules.documentMaxBytes + 1,
        ),
        AttachmentProblem.tooLarge,
      );
    });

    test('текст и таблицы ограничены 32 MiB', () {
      expect(
        AttachmentRules.validate(
          filename: 'notes.md',
          sizeBytes: AttachmentRules.textMaxBytes,
        ),
        isNull,
      );
      expect(
        AttachmentRules.validate(
          filename: 'notes.md',
          sizeBytes: AttachmentRules.textMaxBytes + 1,
        ),
        AttachmentProblem.tooLarge,
      );
    });

    test('неподдерживаемые форматы отклоняются до upload', () {
      for (final name in ['app.apk', 'song.mp3', 'photo.bmp', 'noext']) {
        expect(
          AttachmentRules.validate(filename: name, sizeBytes: 10),
          AttachmentProblem.unsupportedType,
          reason: name,
        );
      }
    });

    test('имя файла ограничено 512 байтами UTF-8', () {
      final ascii = 'a' * 508 + '.txt';
      expect(ascii.length, 512);
      expect(AttachmentRules.validate(filename: ascii, sizeBytes: 10), isNull);
      expect(
        AttachmentRules.validate(filename: 'a' * 509 + '.txt', sizeBytes: 10),
        AttachmentProblem.nameTooLong,
      );
      // Кириллица занимает два байта: 257 символов — уже больше лимита.
      expect(
        AttachmentRules.validate(filename: 'ф' * 255 + '.txt', sizeBytes: 10),
        AttachmentProblem.nameTooLong,
      );
    });

    test('изображения проверяются по сигнатуре, MIME нормализуется', () {
      final png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0];
      final jpeg = [0xff, 0xd8, 0xff, 0xe0];
      expect(AttachmentRules.isImageContentValid('photo.png', png), isTrue);
      expect(AttachmentRules.isImageContentValid('photo.jpg', jpeg), isTrue);
      expect(AttachmentRules.isImageContentValid('photo.png', jpeg), isFalse);
      expect(AttachmentRules.isImageContentValid('payload.html', png), isFalse);
      expect(AttachmentRules.imageMimeFor('photo.PNG'), 'image/png');
      expect(AttachmentRules.detectImageMime([1, 2, 3]), isNull);
    });

    test('purpose и таймаут зависят от типа', () {
      expect(AttachmentRules.purposeFor('photo.jpg'), 'user_data');
      expect(
        AttachmentRules.purposeFor('photo.jpg', isImage: true),
        'user_data',
      );
      expect(
        AttachmentRules.purposeFor('report.pdf'),
        'rich_layout_recognition',
      );
      expect(AttachmentRules.purposeFor('notes.md'), 'user_data');

      expect(
        AttachmentRules.uploadTimeoutFor('report.pdf'),
        const Duration(seconds: 120),
      );
      expect(
        AttachmentRules.uploadTimeoutFor('photo.jpg'),
        const Duration(minutes: 10),
      );
    });

    test('размер форматируется для RU и EN', () {
      expect(formatAttachmentSize(32 * 1024 * 1024), '32 МБ');
      expect(
        formatAttachmentSize(32 * 1024 * 1024, languageCode: 'en'),
        '32 MB',
      );
      expect(formatAttachmentSize(1536, languageCode: 'en'), '1.5 KB');
    });
  });
}
