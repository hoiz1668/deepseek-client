import 'package:ownkey/core/export/deepseek_importer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ZIP ограничен безопасным мобильным размером', () {
    expect(DeepSeekImporter.maxArchiveBytes, greaterThan(0));
    expect(
      DeepSeekImporter.maxArchiveBytes,
      lessThanOrEqualTo(512 * 1024 * 1024),
    );
  });

  test('распакованный архив может быть больше самого ZIP', () {
    expect(
      DeepSeekImporter.maxUncompressedBytes,
      greaterThan(DeepSeekImporter.maxArchiveBytes),
    );
  });
}
