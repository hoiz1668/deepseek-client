import 'package:ownkey/core/export/deepseek_importer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ZIP принимается до 1 ГБ — как обещает интерфейс', () {
    // Надпись в приложении: «ZIP DeepSeek (до 1 ГБ)». Лимит кода обязан
    // совпадать с ней, иначе пользователь получает отказ на файле, который
    // интерфейс разрешает.
    expect(DeepSeekImporter.maxArchiveBytes, 1024 * 1024 * 1024);
  });

  test('распакованный архив может быть больше самого ZIP', () {
    expect(
      DeepSeekImporter.maxUncompressedBytes,
      greaterThan(DeepSeekImporter.maxArchiveBytes),
    );
  });

  test('распакованный объём ограничен, чтобы ZIP-бомба не съела диск', () {
    expect(
      DeepSeekImporter.maxUncompressedBytes,
      lessThanOrEqualTo(4 * 1024 * 1024 * 1024),
    );
  });
}
