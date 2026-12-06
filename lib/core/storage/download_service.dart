import 'package:flutter/services.dart';

/// Сохранение файлов в «Загрузки/Ownkey» через нативный слой.
/// На Android 9 и ниже используется папка приложения.
class DownloadService {
  static const MethodChannel _channel = MethodChannel(
    'io.github.hoiz1668.ownkey/storage',
  );

  /// Возвращает человекочитаемый путь, например `Загрузки/Ownkey/file.txt`.
  static Future<String> saveText({
    required String filename,
    required String content,
  }) async {
    final path = await _channel.invokeMethod<String>('saveToDownloads', {
      'filename': filename,
      'content': content,
    });
    if (path == null || path.isEmpty) {
      throw Exception('Не удалось сохранить файл');
    }
    return path;
  }
}
