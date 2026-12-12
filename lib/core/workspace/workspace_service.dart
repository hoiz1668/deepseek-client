import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Файл или папка внутри рабочей области Ownkey.
class WorkspaceEntry {
  const WorkspaceEntry({
    required this.path,
    required this.isDirectory,
    required this.size,
    required this.modifiedAt,
  });

  /// Путь относительно корня рабочей области, всегда через `/`.
  final String path;
  final bool isDirectory;
  final int size;
  final DateTime modifiedAt;
}

class WorkspaceException implements Exception {
  const WorkspaceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Приватная файловая песочница приложения для кода и заметок.
///
/// Все операции принимают путь относительно корня. Абсолютные пути,
/// `..`, симлинки и пустые имена наружу не выпускаются — это не даёт
/// агенту или пользователю выйти за пределы рабочей области.
class WorkspaceService {
  WorkspaceService({Directory? root}) : _rootOverride = root;

  static const int maxReadChars = 512 * 1024;
  static const int maxWriteChars = 1024 * 1024;
  static const int maxEntries = 5000;
  static const int maxNameChars = 120;

  final Directory? _rootOverride;
  Directory? _cachedRoot;

  Future<Directory> root() async {
    final cached = _cachedRoot;
    if (cached != null && await cached.exists()) return cached;
    final resolved = _rootOverride;
    if (resolved != null) {
      await resolved.create(recursive: true);
      return _cachedRoot = resolved;
    }
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'ownkey_workspace'));
    await directory.create(recursive: true);
    return _cachedRoot = directory;
  }

  Future<List<WorkspaceEntry>> list() async {
    final directory = await root();
    final result = <WorkspaceEntry>[];
    if (!await directory.exists()) return result;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (result.length >= maxEntries) break;
      if (entity is! File) continue;
      final relative = _relative(directory, entity.path);
      if (relative == null) continue;
      try {
        final stat = await entity.stat();
        result.add(
          WorkspaceEntry(
            path: relative,
            isDirectory: false,
            size: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      } catch (_) {
        // Файл мог исчезнуть между list и stat.
      }
    }
    result.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return result;
  }

  Future<String> readText(String relativePath) async {
    final file = await _file(relativePath);
    if (!await file.exists()) {
      throw WorkspaceException('Файл не найден: $relativePath');
    }
    final size = await file.length();
    if (size > maxReadChars) {
      throw WorkspaceException(
        'Файл слишком большой для редактора: '
        '${(size / 1024).round()} КБ.',
      );
    }
    final bytes = await file.readAsBytes();
    if (!_looksLikeText(bytes)) {
      throw WorkspaceException('Это не текстовый файл.');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<WorkspaceEntry> writeText(String relativePath, String content) async {
    if (content.length > maxWriteChars) {
      throw const WorkspaceException('Файл слишком большой: максимум 1 МБ.');
    }
    final file = await _file(relativePath, createParents: true);
    await _ensureNotLink(file);
    await file.writeAsString(content, flush: true);
    final stat = await file.stat();
    return WorkspaceEntry(
      path: _cleanPath(relativePath),
      isDirectory: false,
      size: stat.size,
      modifiedAt: stat.modified,
    );
  }

  Future<void> delete(String relativePath) async {
    final file = await _file(relativePath);
    if (!await file.exists()) return;
    await _ensureNotLink(file);
    await file.delete();
    await _deleteEmptyParents(file.parent);
  }

  Future<void> rename(String from, String to) async {
    final source = await _file(from);
    final target = await _file(to, createParents: true);
    if (!await source.exists()) {
      throw WorkspaceException('Файл не найден: $from');
    }
    if (await target.exists()) {
      throw WorkspaceException('Файл уже существует: $to');
    }
    await _ensureNotLink(source);
    await source.rename(target.path);
  }

  Future<List<({String path, int line, String text})>> search(
    String query,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final lower = trimmed.toLowerCase();
    final matches = <({String path, int line, String text})>[];
    for (final entry in await list()) {
      if (matches.length >= 200) break;
      if (entry.size > maxReadChars) continue;
      final file = await _file(entry.path);
      try {
        final content = await file.readAsString();
        final lines = content.split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].toLowerCase().contains(lower)) {
            matches.add((path: entry.path, line: i + 1, text: lines[i]));
            if (matches.length >= 200) break;
          }
        }
      } catch (_) {
        // Бинарные и повреждённые файлы пропускаем.
      }
    }
    return matches;
  }

  String _cleanPath(String input) {
    final normalized = input.replaceAll('\\', '/').trim();
    if (normalized.isEmpty) {
      throw const WorkspaceException('Укажите имя файла.');
    }
    if (normalized.startsWith('/') ||
        RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
      throw const WorkspaceException('Абсолютные пути запрещены.');
    }
    final segments = <String>[];
    for (final raw in normalized.split('/')) {
      final segment = raw.trim();
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        throw const WorkspaceException('Выход за пределы workspace запрещён.');
      }
      if (segment.contains('\u0000')) {
        throw const WorkspaceException('Недопустимое имя файла.');
      }
      if (segment.length > maxNameChars) {
        throw const WorkspaceException('Слишком длинное имя файла.');
      }
      segments.add(segment);
    }
    if (segments.isEmpty) {
      throw const WorkspaceException('Укажите имя файла.');
    }
    return segments.join('/');
  }

  Future<File> _file(String relativePath, {bool createParents = false}) async {
    final rootDirectory = await root();
    final cleaned = _cleanPath(relativePath);
    final segments = cleaned.split('/');
    final path = p.joinAll([rootDirectory.path, ...segments]);
    if (!p.isWithin(rootDirectory.path, path)) {
      throw const WorkspaceException('Выход за пределы workspace запрещён.');
    }
    final file = File(path);
    await _ensureSafeParents(rootDirectory, file);
    if (createParents) {
      await file.parent.create(recursive: true);
      await _ensureSafeParents(rootDirectory, file);
    }
    return file;
  }

  Future<void> _ensureSafeParents(Directory rootDirectory, File file) async {
    var parent = file.parent;
    while (p.isWithin(rootDirectory.path, parent.path) &&
        parent.path != rootDirectory.path) {
      if (await Link(parent.path).exists()) {
        throw const WorkspaceException('Симлинки в workspace запрещены.');
      }
      parent = parent.parent;
    }
  }

  Future<void> _ensureNotLink(FileSystemEntity entity) async {
    if (await Link(entity.path).exists()) {
      throw const WorkspaceException('Симлинки в workspace запрещены.');
    }
  }

  Future<void> _deleteEmptyParents(Directory directory) async {
    final rootDirectory = await root();
    var current = directory;
    while (p.isWithin(rootDirectory.path, current.path) &&
        current.path != rootDirectory.path) {
      try {
        final children = await current.list(followLinks: false).isEmpty;
        if (!children) return;
        await current.delete();
      } catch (_) {
        return;
      }
      current = current.parent;
    }
  }

  bool _looksLikeText(List<int> bytes) {
    if (bytes.isEmpty) return true;
    final sample = bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes;
    for (final byte in sample) {
      if (byte == 0) return false;
    }
    return true;
  }

  String? _relative(Directory base, String absolute) {
    final normalized = p.normalize(absolute);
    if (!p.isWithin(base.path, normalized)) return null;
    return p.relative(normalized, from: base.path).replaceAll('\\', '/');
  }
}
