import 'package:deepchat/core/export/deepseek_importer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ZIP до 1 ГБ поддерживается', () {
    expect(
      DeepSeekImporter.maxArchiveBytes,
      greaterThanOrEqualTo(1024 * 1024 * 1024),
    );
  });

  test('распакованный архив может быть больше самого ZIP', () {
    expect(
      DeepSeekImporter.maxUncompressedBytes,
      greaterThan(DeepSeekImporter.maxArchiveBytes),
    );
  });
}
