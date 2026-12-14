import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_file_policy.dart';

/// Удаляет локальные файлы вложений, которыми владеет приложение.
/// Файлы, выбранные пользователем вне sandbox-а приложения, не трогаем.
class AttachmentFileCleaner {
  AttachmentFileCleaner._();

  static Future<void> deletePaths(Iterable<String> paths) async {
    final roots = await _allowedRoots();
    if (roots.isEmpty) return;

    for (final raw in paths) {
      if (raw.trim().isEmpty) continue;
      try {
        final type = await FileSystemEntity.type(raw, followLinks: false);
        if (type != FileSystemEntityType.file) continue;
        final file = File(raw);
        if (!await file.exists()) continue;
        final target = await file.resolveSymbolicLinks();
        String? root;
        for (final value in roots) {
          if (p.isWithin(value, target)) {
            root = value;
            break;
          }
        }
        if (root == null) continue;

        await file.delete();
        await _removeEmptyParents(file.parent, root);
      } catch (_) {
        // Удаление вложения не должно ломать удаление чата.
      }
    }
  }

  static Future<List<String>> _allowedRoots() async {
    final roots = <String>[];
    try {
      final documents = await getApplicationDocumentsDirectory();
      final imported = Directory(
        p.join(documents.path, LocalFilePolicy.importedImagesDir),
      );
      if (await imported.exists()) {
        roots.add(await imported.resolveSymbolicLinks());
      }
    } catch (_) {}
    // Общий temp-корень намеренно не добавляем: удалять можно только
    // управляемые вложения в imported_images, иначе очистка чата могла бы
    // затронуть экспорт/сессии/кэш приложения.
    return roots;
  }

  static Future<void> _removeEmptyParents(
    Directory directory,
    String root,
  ) async {
    var current = directory;
    while (p.isWithin(root, current.path)) {
      try {
        if (await current.list().isEmpty) {
          await current.delete();
          current = current.parent;
        } else {
          return;
        }
      } catch (_) {
        return;
      }
    }
  }
}
