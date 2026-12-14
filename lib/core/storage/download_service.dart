import 'dart:convert';

import 'package:flutter/services.dart';

/// Сохранение файлов в «Загрузки/Ownkey» через нативный слой.
/// На Android 9 и ниже используется папка приложения.
class DownloadService {
  static const MethodChannel _channel = MethodChannel(
    'io.github.hoiz1668.ownkey/storage',
  );

  static const int maxContentBytes = 5 * 1024 * 1024;
  static const int maxFilenameChars = 120;

  /// Возвращает человекочитаемый путь, например `Загрузки/Ownkey/file.txt`.
  static Future<String> saveText({
    required String filename,
    required String content,
  }) async {
    final safe = filename
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\x00-\x1f]'), '_')
        .trim();
    final boundedName = safe.isEmpty || safe == '.' || safe == '..'
        ? 'file.txt'
        : (safe.length > maxFilenameChars
              ? safe.substring(0, maxFilenameChars)
              : safe);
    if (utf8.encode(content).length > maxContentBytes) {
      throw ArgumentError('Файл слишком большой для сохранения');
    }
    final path = await _channel.invokeMethod<String>('saveToDownloads', {
      'filename': boundedName,
      'content': content,
    });
    if (path == null || path.isEmpty) {
      throw Exception('Не удалось сохранить файл');
    }
    return path;
  }
}
