import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../l10n/app_strings.dart';
import '../db/chat_repository.dart';
import '../errors/import_exception.dart';
import '../models/models.dart';
import '../text/plain_preview.dart';
import 'message_tree_sanitizer.dart';

typedef ImportProgressCallback = void Function(
  int done,
  int total,
  String label,
);

class DeepSeekImportResult {
  const DeepSeekImportResult({
    required this.conversations,
    required this.messages,
    required this.images,
    this.skipped = 0,
  });

  final int conversations;
  final int messages;
  final int images;
  final int skipped;
}

/// Импорт официального экспорта DeepSeek (`deepseek_data-*.zip`,
/// `export_format_version: 3`) с сохранением дерева веток и картинок.
class DeepSeekImporter {
  DeepSeekImporter(this.repository);

  /// Ограничения защищают от zip-бомб и переполнения диска, но допускают
  /// большие официальные экспорты DeepSeek с фотографиями.
  ///
  /// `maxArchiveBytes` совпадает с обещанием интерфейса: «ZIP DeepSeek
  /// (до 1 ГБ)». Лимит распакованного объёма выше, потому что текст в ZIP
  /// сжимается в разы, а картинки — почти нет.
  static const int maxArchiveBytes = 1024 * 1024 * 1024;
  static const int maxUncompressedBytes = 2 * 1024 * 1024 * 1024;
  static const int maxArchiveEntries = 50000;
  static const int maxEntryBytes = 128 * 1024 * 1024;
  static const int maxJsonBytes = 64 * 1024 * 1024;
  static const int maxEntryNameChars = 2048;
  static const int maxTotalNameChars = 8 * 1024 * 1024;

  final ChatRepository repository;

  Future<DeepSeekImportResult> importZip(
    File file, {
    ImportProgressCallback? onProgress,
  }) async {
    onProgress?.call(0, 0, AppStrings.current.t('import.reading'));
    final fileLength = await file.length();
    if (fileLength > maxArchiveBytes) {
      throw ImportTooLargeException(
        AppStrings.current.t('import.zipTooLarge', {
          'size': _formatBytes(fileLength),
          'max': _formatBytes(maxArchiveBytes),
        }),
      );
    }
    // Читаем только центральный каталог ZIP: так размеры известны до
    // распаковки, а пользователь получает точную причину отказа.
    final validationError = await compute(_validateArchiveWorker, file.path);
    if (validationError != null) {
      throw ImportTooLargeException(validationError);
    }

    final temporary = await getTemporaryDirectory();
    await temporary.create(recursive: true);
    // createTemp создаёт каталог с непредсказуемым суффиксом и не следует по
    // заранее подложенному symlink’у с предсказуемым именем.
    final staging = await temporary.createTemp('deepseek-import-');

    try {
      onProgress?.call(0, 0, AppStrings.current.t('import.extracting'));
      // Распаковка и CRC-проверка ZIP выполняются в отдельном изоляте:
      // большой экспорт не блокирует UI-поток.
      final extracted = await compute(_extractArchive, {
        'path': file.path,
        'staging': staging.path,
      });

      final entries = <String, String>{};
      for (final item in extracted) {
        final name = item['name'];
        final path = item['path'];
        if (name is String && path is String) entries[name] = path;
      }

      final manifestPath = entries['manifest.json'];
      if (manifestPath == null) {
        throw FormatException(AppStrings.current.t('import.noManifest'));
      }
      final manifestFile = File(manifestPath);
      final manifestLength = await manifestFile.length();
      if (manifestLength > maxJsonBytes) {
        throw ImportTooLargeException(
          AppStrings.current.t('import.manifestTooLarge', {
            'size': _formatBytes(manifestLength),
          }),
        );
      }
      final manifestJson = await compute(_readJsonFile, manifestPath);
      if (manifestJson is! Map || manifestJson['export_format_version'] != 3) {
        throw FormatException(AppStrings.current.t('import.unknownVersion'));
      }

      final imageRoot = await _imageRoot();
      var conversations = 0;
      var messages = 0;
      var images = 0;
      var skipped = 0;

      final sessionEntries = entries.entries
          .where(
            (entry) =>
                entry.key.startsWith('chat_sessions/') &&
                entry.key.endsWith('.json') &&
                !entry.key.contains('_files/'),
          )
          .toList();
      final total = sessionEntries.length;
      var done = 0;

      for (final entry in sessionEntries) {
        try {
          final sessionFile = File(entry.value);
          final sessionLength = await sessionFile.length();
          if (sessionLength > maxJsonBytes) {
            throw ImportTooLargeException(
              AppStrings.current.t('import.jsonTooLarge', {
                'size': _formatBytes(sessionLength),
              }),
            );
          }
          final session = await compute(_readJsonFile, entry.value);
          if (session is! Map<String, dynamic>) continue;
          final title = (session['title'] as String?)?.trim();
          onProgress?.call(
            done,
            total,
            title == null || title.isEmpty
                ? AppStrings.current.t('import.dialogN', {
                    'n': done + 1,
                    'total': total,
                  })
                : AppStrings.current.t('import.dialogNamed', {'title': title}),
          );
          final result = await _importSession(session, entries, imageRoot);
          if (result.messages > 0) {
            conversations++;
            messages += result.messages;
            images += result.images;
          } else {
            skipped++;
          }
        } catch (_) {
          // Повреждённый диалог пропускаем, остальные импортируем.
          skipped++;
        }
        done++;
        onProgress?.call(
          done,
          total,
          AppStrings.current.t('import.doneN', {'done': done, 'total': total}),
        );
        // Даём интерфейсу перерисовать прогресс.
        await Future<void>.delayed(Duration.zero);
      }

      return DeepSeekImportResult(
        conversations: conversations,
        messages: messages,
        images: images,
        skipped: skipped,
      );
    } finally {
      try {
        await staging.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Проверяет размеры по центральному каталогу ZIP, не распаковывая файлы.
  static void _validateArchive(String path) {
    _preflightZipDirectory(path);
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      if (archive.length > maxArchiveEntries) {
        throw ImportTooLargeException(
          AppStrings.current.t('import.tooManyEntries', {
            'count': archive.length,
            'max': maxArchiveEntries,
          }),
        );
      }

      var totalUncompressed = 0;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        if (entry.name.length > maxEntryNameChars) {
          throw const FormatException('Слишком длинное имя файла в архиве');
        }
        totalUncompressed += entry.size;
        if (entry.size > maxEntryBytes) {
          throw ImportTooLargeException(
            AppStrings.current.t('import.entryTooLarge', {
              'name': _shortName(entry.name),
              'size': _formatBytes(entry.size),
              'max': _formatBytes(maxEntryBytes),
            }),
          );
        }
        if (totalUncompressed > maxUncompressedBytes) {
          throw ImportTooLargeException(
            AppStrings.current.t('import.totalTooLarge', {
              'size': _formatBytes(totalUncompressed),
              'max': _formatBytes(maxUncompressedBytes),
            }),
          );
        }
      }
    } finally {
      input.closeSync();
    }
  }

  /// Разбирает только EOCD и central directory до создания `Archive`:
  /// защищает от ZIP с десятками тысяч длинных имён, которые иначе
  /// аллоцируются в память до проверки `maxArchiveEntries`.
  static void _preflightZipDirectory(String path) {
    final raf = File(path).openSync(mode: FileMode.read);
    try {
      final length = raf.lengthSync();
      if (length < 22) {
        throw const FormatException('Повреждённый ZIP');
      }
      final tailSize = length > 22 + 65535 ? 22 + 65535 : length;
      raf.setPositionSync(length - tailSize);
      final tail = Uint8List.fromList(raf.readSync(tailSize));
      final data = ByteData.sublistView(tail);
      var eocd = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (data.getUint32(i, Endian.little) == 0x06054b50) {
          eocd = i;
          break;
        }
      }
      if (eocd < 0) throw const FormatException('Повреждённый ZIP');
      final entries = data.getUint16(eocd + 10, Endian.little);
      final directorySize = data.getUint32(eocd + 12, Endian.little);
      final directoryOffset = data.getUint32(eocd + 16, Endian.little);
      if (entries == 0xffff ||
          directorySize == 0xffffffff ||
          directoryOffset == 0xffffffff) {
        throw const FormatException('ZIP64 не поддерживается');
      }
      if (entries > maxArchiveEntries) {
        throw ImportTooLargeException(
          AppStrings.current.t('import.tooManyEntries', {
            'count': entries,
            'max': maxArchiveEntries,
          }),
        );
      }
      if (directoryOffset + directorySize > length) {
        throw const FormatException('Повреждённый ZIP');
      }
      raf.setPositionSync(directoryOffset);
      final directory = Uint8List.fromList(raf.readSync(directorySize));
      final dirData = ByteData.sublistView(directory);
      var position = 0;
      var totalNames = 0;
      var totalDeclared = 0;
      for (var index = 0; index < entries; index++) {
        if (position + 46 > directory.length ||
            dirData.getUint32(position, Endian.little) != 0x02014b50) {
          throw const FormatException('Повреждённый ZIP');
        }
        final uncompressed = dirData.getUint32(position + 24, Endian.little);
        final nameLength = dirData.getUint16(position + 28, Endian.little);
        final extraLength = dirData.getUint16(position + 30, Endian.little);
        final commentLength = dirData.getUint16(position + 32, Endian.little);
        if (nameLength == 0 || nameLength > maxEntryNameChars) {
          throw const FormatException('Слишком длинное имя файла в архиве');
        }
        totalNames += nameLength;
        if (totalNames > maxTotalNameChars) {
          throw const FormatException('Слишком много имён файлов в архиве');
        }
        if (uncompressed > maxEntryBytes) {
          throw ImportTooLargeException(
            AppStrings.current.t('import.entryTooLarge', {
              'name': AppStrings.current.t('import.unnamedFile'),
              'size': _formatBytes(uncompressed),
              'max': _formatBytes(maxEntryBytes),
            }),
          );
        }
        totalDeclared += uncompressed;
        if (totalDeclared > maxUncompressedBytes) {
          throw ImportTooLargeException(
            AppStrings.current.t('import.totalTooLarge', {
              'size': _formatBytes(totalDeclared),
              'max': _formatBytes(maxUncompressedBytes),
            }),
          );
        }
        position += 46 + nameLength + extraLength + commentLength;
        if (position > directory.length) {
          throw const FormatException('Повреждённый ZIP');
        }
      }
    } finally {
      raf.closeSync();
    }
  }

  static String _preview(String text) => plainPreview(text);

  static String _shortName(String value) {
    final name = p.basename(value);
    if (name.isEmpty) return AppStrings.current.t('import.unnamedFile');
    return name.length > 60 ? '${name.substring(0, 60)}…' : name;
  }

  static String _formatBytes(int bytes) {
    const megabyte = 1024 * 1024;
    const gigabyte = 1024 * megabyte;
    final useGigabytes = bytes >= gigabyte;
    final value = bytes / (useGigabytes ? gigabyte : megabyte);
    var text = value.toStringAsFixed(value >= 100 ? 0 : 1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
    if (AppStrings.current.locale.languageCode != 'en') {
      text = text.replaceAll('.', ',');
    }
    final english = AppStrings.current.locale.languageCode == 'en';
    final unit = useGigabytes
        ? (english ? 'GB' : 'ГБ')
        : (english ? 'MB' : 'МБ');
    return '$text $unit';
  }

  Future<Directory> _imageRoot() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/imported_images');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<({int messages, int images})> _importSession(
    Map<String, dynamic> session,
    Map<String, String> entries,
    Directory imageRoot,
  ) async {
    final sessionId = (session['id'] as String? ?? '').trim();
    if (sessionId.isEmpty)
      throw FormatException(AppStrings.current.t('import.noId'));

    // Повторный импорт не должен молча перезаписывать уже существующий
    // диалог (ID приходят из архива и не являются доверенными).
    if (await repository.conversation('imp_$sessionId') != null) {
      return (messages: 0, images: 0);
    }

    final rawMessages = session['messages'];
    if (rawMessages is! List) {
      throw FormatException(AppStrings.current.t('import.noMessages'));
    }

    final now = DateTime.now();
    final inserted = _parseDate(session['inserted_at']) ?? now;
    final updated = _parseDate(session['updated_at']) ?? inserted;

    var images = 0;
    final imported = <ChatMessage>[];
    // Идентификатор сессии приходит из ZIP и может содержать `../` или
    // абсолютный путь. В путь попадает только безопасный сегмент.
    final safeSessionId =
        '${_safeSegment(sessionId, fallback: 'session')}_${_shortHash(sessionId)}';
    final sessionDir = Directory(p.join(imageRoot.path, safeSessionId));
    final createdSessionDir = !await sessionDir.exists();
    if (createdSessionDir) await sessionDir.create(recursive: true);

    try {
      var index = 0;
      for (final raw in rawMessages) {
        if (raw is! Map<String, dynamic>) continue;
        final rawId = raw['id'];
        if (rawId == null) continue;

        final fragments = (raw['fragments'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();

        final isUser = (raw['role'] as String? ?? '') == 'USER';
        final content = <String>[];
        final reasoning = <String>[];
        final attachments = <Attachment>[];

        for (final fragment in fragments) {
          final type = fragment['type'] as String? ?? '';
          switch (type) {
            case 'REQUEST':
            case 'RESPONSE':
            case 'TEMPLATE_RESPONSE':
              final value = (fragment['content'] as String? ?? '').trim();
              if (value.isNotEmpty) content.add(value);
            case 'THINK':
              final value = (fragment['content'] as String? ?? '').trim();
              if (value.isNotEmpty) reasoning.add(value);
            case 'FILE':
              final files = fragment['files'];
              if (files is! List) break;
              for (final item in files) {
                if (item is! Map<String, dynamic>) continue;
                final attachment = await _attachment(item, entries, sessionDir);
                if (attachment == null) continue;
                if (attachment.isImage) images++;
                attachments.add(attachment);
              }
          }
        }

        final status = _status(raw['status'] as String? ?? 'FINISHED');
        final parentId = raw['parent_id'];
        final message = ChatMessage(
          id: 'imp_${sessionId}_$rawId',
          conversationId: 'imp_$sessionId',
          seq: index++,
          role: isUser ? MessageRole.user : MessageRole.assistant,
          content: content.join('\n\n'),
          reasoning: reasoning.join('\n\n'),
          attachments: attachments,
          blocksJson: isUser ? null : _toolBlocks(fragments, '$rawId'),
          status: status,
          error: status == MessageStatus.error
              ? AppStrings.current.t('import.importedError')
              : null,
          parentId: parentId == null ? null : 'imp_${sessionId}_$parentId',
          createdAt: _parseDate(raw['inserted_at']) ?? now,
        );
        imported.add(message);
      }

      final sanitized = sanitizeMessageTree(imported);
      imported
        ..clear()
        ..addAll(sanitized);

      if (imported.isEmpty) {
        throw FormatException(AppStrings.current.t('import.emptyDialog'));
      }

      final currentRaw = session['current_message_id'];
      var currentId = currentRaw == null
          ? null
          : 'imp_${sessionId}_$currentRaw';
      if (currentId == null || imported.every((m) => m.id != currentId)) {
        currentId = imported.last.id;
      }

      Map<String, dynamic> rawLast = const {};
      for (final raw in rawMessages) {
        if (raw is Map<String, dynamic> && raw['role'] == 'ASSISTANT') {
          rawLast = raw;
        }
      }

      final byId = {for (final message in imported) message.id: message};
      final path = <ChatMessage>[];
      final seen = <String>{};
      var cursor = currentId as String?;
      while (cursor != null && seen.add(cursor)) {
        final message = byId[cursor];
        if (message == null) break;
        path.add(message);
        cursor = message.parentId;
      }
      final previewMessage = path.lastWhere(
        (m) => m.content.trim().isNotEmpty,
        orElse: () => imported.last,
      );

      final conversation = Conversation(
        id: 'imp_$sessionId',
        title: (session['title'] as String?)?.trim().isNotEmpty == true
            ? (session['title'] as String).trim()
            : AppStrings.current.t('import.importedChat'),
        titleAuto: false,
        model: 'deepseek-flash',
        thinking: rawLast['thinking_enabled'] == true,
        effort: 'high',
        webSearch: rawLast['search_enabled'] == true,
        pinned: session['pinned'] == true,
        preview: _preview(previewMessage.content),
        currentMessageId: currentId,
        createdAt: inserted,
        updatedAt: updated,
      );

      final stored = await repository.importConversationIfAbsent(
        conversation,
        imported,
      );
      if (!stored) {
        if (createdSessionDir) await sessionDir.delete(recursive: true);
        return (messages: 0, images: 0);
      }

      return (messages: imported.length, images: images);
    } catch (_) {
      // Не оставляем скопированные изображения после неудачного импорта
      // и не удаляем чужой/ранее существовавший каталог.
      if (createdSessionDir) {
        try {
          await sessionDir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<Attachment?> _attachment(
    Map<String, dynamic> item,
    Map<String, String> entries,
    Directory sessionDir,
  ) async {
    final fileName = (item['file_name'] as String? ?? 'file').trim();
    final fileId = (item['id'] as String? ?? '').trim();
    final isImage = item['is_image'] == true;
    final size = item['file_size'] as int? ?? 0;

    if (!isImage) {
      // Оригинала нет — оставляем метку, в запрос она не пойдёт.
      return Attachment(filename: fileName, fileId: '', bytes: size);
    }

    final exportPath = item['export_path'] as String?;
    if (exportPath == null) return null;
    final stagedPath = entries[exportPath];
    if (stagedPath == null) return null;

    final safeName = _safeFileName(fileName);
    final safeFileId = _safeSegment(
      fileId.isEmpty ? 'img' : fileId,
      fallback: 'img',
    );
    final path = p.normalize(
      p.join(sessionDir.path, '${safeFileId}_${_shortHash(fileId)}_$safeName'),
    );
    if (!p.isWithin(sessionDir.path, path)) return null;

    final file = await File(stagedPath).copy(path);
    final length = await file.length();

    return Attachment(
      fileId: '',
      filename: fileName,
      bytes: length,
      isImage: true,
      localPath: path,
    );
  }

  /// Оставляет только безопасный сегмент имени: буквы, цифры, точка, дефис
  /// и подчёркивание. Точки в начале/конце и последовательности `..`
  /// удаляются, чтобы сегмент не мог стать `.` или `..`.
  static String _safeSegment(String value, {required String fallback}) {
    var cleaned = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    cleaned = cleaned.replaceAll(RegExp(r'\.{2,}'), '_');
    cleaned = cleaned.replaceAll(RegExp(r'^[._]+|[._]+$'), '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return fallback;
    }
    return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
  }

  static String _safeFileName(String value) {
    var cleaned = value.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'file';
    }
    return cleaned.length > 120 ? cleaned.substring(0, 120) : cleaned;
  }

  /// Стабильный криптографический короткий хеш (SHA-256) для различения
  /// сессий/файлов, которые после санитизации получили одинаковое имя.
  static String _shortHash(String value) {
    final digest = sha256.convert(utf8.encode(value)).toString();
    return digest.substring(0, 16);
  }

  String? _toolBlocks(List<Map<String, dynamic>> fragments, String messageId) {
    final calls = <Map<String, dynamic>>[];
    var index = 0;

    for (final fragment in fragments) {
      final type = fragment['type'] as String? ?? '';
      final id = 'imp-$messageId-${index++}';
      switch (type) {
        case 'TOOL_SEARCH':
          final results = (fragment['results'] as List? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'search',
            'action': {
              'type': 'search',
              'queries': fragment['queries'] ?? const [],
            },
            'status': 'completed',
            'sources': [
              for (final result in results)
                {
                  'url': result['url'],
                  'title': result['title'],
                  'snippet': result['snippet'],
                  'site_name': result['site_name'],
                  'site_icon': result['site_icon'],
                },
            ],
          });
        case 'TOOL_OPEN':
          final url = fragment['url'] as String?;
          if (url == null || url.isEmpty) break;
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'deep_search',
            'action': {'type': 'open_page', 'url': url},
            'status': 'completed',
            'page': {'url': url, 'title': fragment['title']},
          });
        case 'TOOL_FIND':
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'deep_search',
            'action': {
              'type': 'find_in_page',
              'url': '',
              'pattern': fragment['pattern'] ?? '',
            },
            'status': 'completed',
          });
        case 'READ_LINK':
          final results = fragment['results'];
          if (results is! List) break;
          for (final result in results.whereType<Map<String, dynamic>>()) {
            final url = result['url'] as String?;
            if (url == null || url.isEmpty) continue;
            calls.add({
              'index': calls.length,
              'id': '$id-${calls.length}',
              'type': 'deepseek_read_url',
              'kind': 'read_link',
              'action': {'type': 'read_link', 'url': url},
              'status': 'completed',
              'page': {'url': url, 'title': result['title']},
            });
          }
      }
    }

    if (calls.isEmpty) return null;
    return jsonEncode([
      {'index': 0, 'reasoning_content': '', 'calls': calls},
    ]);
  }

  MessageStatus _status(String value) {
    return switch (value) {
      'FINISHED' => MessageStatus.done,
      'INCOMPLETE' || 'WIP' => MessageStatus.cancelled,
      'CONTENT_FILTER' ||
      'FAILED' ||
      'TIMEOUT' ||
      'CONTEXT_LENGTH_EXCEEDED' => MessageStatus.error,
      _ => MessageStatus.done,
    };
  }

  DateTime? _parseDate(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value)?.toLocal();
  }
}

/// Читает и разбирает JSON в фоновом изоляте, чтобы большой диалог не
/// блокировал UI-поток.
Object? _readJsonFile(String path) => jsonDecode(File(path).readAsStringSync());

/// Возвращает null при успехе или локализованный текст ошибки.
String? _validateArchiveWorker(String path) {
  try {
    DeepSeekImporter._validateArchive(path);
    return null;
  } on ImportTooLargeException catch (error) {
    return error.message;
  }
}

/// Выполняется в фоновом изоляте. Возвращает только имена и пути уже
/// распакованных файлов, не передавая байты обратно через isolate boundary.
List<Map<String, Object?>> _extractArchive(Map<String, Object?> args) {
  final path = args['path'] as String;
  final staging = args['staging'] as String;
  final input = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(input, verify: true);
    if (archive.length > DeepSeekImporter.maxArchiveEntries) {
      throw const FormatException('Слишком много файлов в архиве');
    }
    var index = 0;
    var written = 0;
    var declared = 0;
    final result = <Map<String, Object?>>[];
    for (final entry in archive) {
      if (!entry.isFile) continue;
      if (entry.name.length > DeepSeekImporter.maxEntryNameChars ||
          entry.size > DeepSeekImporter.maxEntryBytes) {
        throw const FormatException('Файл в архиве слишком большой');
      }
      declared += entry.size;
      if (declared > DeepSeekImporter.maxUncompressedBytes) {
        throw const FormatException('Архив слишком большой');
      }
      final outputPath = p.join(staging, 'entry_${index++}');
      // Пишем сразу на диск и освобождаем распакованный буфер: иначе
      // экспорт на сотни мегабайт мог бы съесть всю память телефона.
      final output = OutputFileStream(outputPath);
      try {
        entry.writeContent(output, freeMemory: true);
      } finally {
        output.closeSync();
      }
      final actual = File(outputPath).lengthSync();
      written += actual;
      if (actual > DeepSeekImporter.maxEntryBytes ||
          written > DeepSeekImporter.maxUncompressedBytes) {
        try {
          File(outputPath).deleteSync();
        } catch (_) {}
        throw const FormatException('Архив слишком большой после распаковки');
      }
      result.add({'name': entry.name, 'path': outputPath});
    }
    return result;
  } finally {
    input.closeSync();
  }
}
