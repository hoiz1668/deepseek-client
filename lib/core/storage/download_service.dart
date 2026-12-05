import 'package:flutter/services.dart';

/// Сохранение файлов в «Загрузки/DeepChat» через нативный слой.
/// На Android 9 и ниже используется папка приложения.
class DownloadService {
  static const MethodChannel _channel = MethodChannel(
    'ai.deepchat.app/storage',
  );

  /// Возвращает человекочитаемый путь, например `Загрузки/DeepChat/file.txt`.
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
