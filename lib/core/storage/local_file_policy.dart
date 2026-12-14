import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Политика доступа к локальным файлам, которые приложение может читать
/// и автоматически отправлять в API без явного выбора пользователя.
///
/// Импортированные чаты не должны иметь возможность ссылаться на
/// произвольные файлы устройства (например, на SQLite-базу приложения).
class LocalFilePolicy {
  LocalFilePolicy._();

  static const String importedImagesDir = 'imported_images';
  static const int maxAutoUploadBytes = 20 * 1024 * 1024;

  static String? _cachedRoot;

  static Future<String?> _importedRoot() async {
    final cached = _cachedRoot;
    if (cached != null) return cached;
    final documents = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(documents.path, importedImagesDir));
    if (!await root.exists()) return null;
    final resolved = await root.resolveSymbolicLinks();
    _cachedRoot = resolved;
    return resolved;
  }

  /// Копирует выбранный пользователем файл в управляемый каталог
  /// `imported_images/picked/...`, чтобы вложения можно было безопасно
  /// удалять при очистке чата, не давая cleaner доступ ко всему temp.
  static Future<String?> storePickedFile(
    String sourcePath,
    String filename,
  ) async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(documents.path, importedImagesDir));
      await root.create(recursive: true);
      final dir = await root.createTemp('picked_');
      var safeName = filename
          .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
          .trim();
      if (safeName.isEmpty || safeName == '.' || safeName == '..') {
        safeName = 'file';
      }
      if (safeName.length > 120) {
        safeName = safeName.substring(safeName.length - 120);
      }
      final destination = await File(sourcePath).copy(
        p.join(dir.path, safeName),
      );
      return destination.path;
    } catch (_) {
      return null;
    }
  }

  /// Лежит ли файл уже в управляемом каталоге вложений.
  static Future<bool> isManagedPath(String path) async {
    try {
      final rootReal = await _importedRoot();
      if (rootReal == null) return false;
      final target = await File(path).resolveSymbolicLinks();
      return p.isWithin(rootReal, target);
    } catch (_) {
      return false;
    }
  }

  static const Set<String> _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.heic',
    '.heif',
  };

  /// Возвращает канонический путь, если [path] указывает на существующий
  /// файл изображения внутри `imported_images`. Во всех остальных случаях —
  /// null.
  static Future<String?> safeImportedImage(String? path) async {
    if (path == null || path.trim().isEmpty) return null;

    try {
      final rootReal = await _importedRoot();
      if (rootReal == null) return null;

      final file = File(path);
      if (!await file.exists()) return null;

      final type = await FileSystemEntity.type(path, followLinks: true);
      if (type != FileSystemEntityType.file) return null;

      final targetReal = await file.resolveSymbolicLinks();
      if (!p.isWithin(rootReal, targetReal)) return null;

      final size = await file.length();
      if (size <= 0 || size > maxAutoUploadBytes) return null;

      final extension = p.extension(targetReal).toLowerCase();
      if (!_imageExtensions.contains(extension)) return null;

      return targetReal;
    } catch (_) {
      return null;
    }
  }
}
