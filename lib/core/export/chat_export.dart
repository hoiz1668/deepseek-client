import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/app_strings.dart';
import '../billing/billing.dart';
import '../db/chat_repository.dart';
import '../errors/import_exception.dart';
import '../models/model_names.dart';
import '../models/models.dart';
import 'message_tree_sanitizer.dart';

/// Экспорт и импорт переписки. Формат — простой JSON и Markdown.
class ChatExportService {
  ChatExportService(this.repository);

  /// Верхняя граница JSON-импорта. Файл читается целиком, поэтому без
  /// лимита большой/специально сформированный документ может вызвать OOM.
  static const int maxImportBytes = 64 * 1024 * 1024;
  static const int maxImportConversations = 2000;
  static const int maxImportMessages = 200000;
  static const int maxImportAttachments = 50000;

  static const Set<String> _allowedModels = {
    'deepseek-flash',
    'deepseek-v4-pro',
  };
  static const Set<String> _allowedEfforts = {'low', 'high', 'max'};

  static const String _exportPrefix = 'ownkey-export-';
  static const String _sharePrefix = 'ownkey-share-';
  static const String _importPrefix = 'ownkey-import-';

  final ChatRepository repository;

  Future<void> cleanupExports() => ChatExportService.cleanupTempFiles();

  /// Удаляет временные экспорты, оставшиеся после шаринга/сбоя.
  static Future<void> cleanupTempFiles() async {
    try {
      final directory = await getTemporaryDirectory();
      await for (final entity in directory.list()) {
        final name = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last;
        if (entity is File &&
            (name.startsWith(_exportPrefix) ||
                name.startsWith(_sharePrefix) ||
                name.startsWith(_importPrefix))) {
          try {
            await entity.delete();
          } catch (_) {}
        } else if (entity is Directory &&
            name.startsWith('deepseek-import-')) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {
      // Очистка кэша не должна ломать запуск/удаление истории.
    }
  }

  String conversationToMarkdown(
    Conversation conversation,
    List<ChatMessage> messages,
  ) {
    final l10n = AppStrings.current;
    final buffer = StringBuffer();
    buffer.writeln('# ${conversation.title}');
    buffer.writeln();
    buffer.writeln(
      '_${l10n.t('export.model', {'model': modelDisplayName(conversation.model), 'date': _formatDate(conversation.createdAt)})}_',
    );
    buffer.writeln();

    for (final message in messages) {
      if (message.role == MessageRole.system) continue;
      if (message.content.trim().isEmpty) continue;

      buffer.writeln(
        message.role == MessageRole.user
            ? '## ${l10n.t('export.you')}'
            : '## ${l10n.t('export.assistant')}',
      );
      buffer.writeln();
      if (message.attachments.isNotEmpty) {
        buffer.writeln(
          '_${l10n.t('export.attachments', {'names': message.attachments.map((a) => a.filename).join(', ')})}_',
        );
        buffer.writeln();
      }
      buffer.writeln(message.content.trim());
      buffer.writeln();
      final usage = message.usage;
      if (usage != null && !usage.isEmpty) {
        buffer.writeln(
          l10n.t('export.usage', {
            'tokens': usage.totalTokens,
            'tokensLabel': l10n.plural('chat.tokens', usage.totalTokens),
            'cost': formatNumber(usage.costUsd, 6),
          }),
        );
        buffer.writeln();
      }
    }
    return buffer.toString();
  }

  Future<File> writeMarkdown(
    Conversation conversation,
    List<ChatMessage> messages,
  ) async {
    final directory = await getTemporaryDirectory();
    final name = _safeFileName(conversation.title);
    final file = File('${directory.path}/$_sharePrefix$name.md');
    await file.writeAsString(
      conversationToMarkdown(conversation, messages),
      encoding: utf8,
    );
    return file;
  }

  /// Экспорт всей истории в один JSON-файл (без ключа и настроек).
  ///
  /// Файл пишется потоково: на пике в памяти находится один диалог, а не
  /// суммарная история всех чатов.
  Future<File> exportAll({bool includeUsage = true}) async {
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '-');
    final file = File('${directory.path}/$_exportPrefix$stamp.json');
    final sink = file.openWrite();
    var succeeded = false;
    try {
      sink.write('{\n  "app": "Ownkey Chat",\n  "format": 1,\n');
      sink.write(
        '  "exported_at": "${DateTime.now().toUtc().toIso8601String()}",\n',
      );
      sink.write('  "conversations": [');

      final conversations = await repository.conversations();
      var first = true;
      for (final conversation in conversations) {
        final messages = await repository.allMessages(conversation.id);
        final item = {
          'conversation': conversation.toDb(),
          'messages': [
            for (final message in messages)
              _exportMessageRow(message, includeUsage: includeUsage),
          ],
        };
        final encoded = await compute(_encodeExportItem, item);
        if (!first) sink.write(',');
        sink.write('\n$encoded');
        first = false;
      }
      sink.write('\n  ]\n}\n');
      succeeded = true;
    } finally {
      await sink.flush();
      await sink.close();
      if (!succeeded) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
    return file;
  }

  /// Импортирует JSON, созданный [exportAll]. Возвращает число диалогов.
  ///
  /// [allowedProviderIds] ограничивает `provider_id` известными локальными
  /// провайдерами; неизвестные значения из недоверенного файла заменяются
  /// на официальный DeepSeek.
  Future<int> importAll(
    File file, {
    Set<String>? allowedProviderIds,
  }) async {
    final length = await file.length();
    if (length > maxImportBytes) {
      final l10n = AppStrings.current;
      throw ImportTooLargeException(
        l10n.t('import.jsonLimit', {
          'size': _formatBytes(length),
          'max': _formatBytes(maxImportBytes),
        }),
      );
    }

    // Чтение и jsonDecode выполняются в фоновом изоляте: большой JSON
    // больше не блокирует UI-поток.
    final decoded = await compute(_readExportJson, file.path);
    if (decoded is! Map || decoded['conversations'] is! List) {
      throw const FormatException('Это не файл экспорта Ownkey Chat');
    }
    final conversations = decoded['conversations'] as List;
    if (conversations.length > maxImportConversations) {
      throw ImportTooLargeException(
        AppStrings.current.t('import.tooManyItems'),
      );
    }
    final allowedProviders = allowedProviderIds ?? const {'deepseek'};

    var imported = 0;
    var totalMessages = 0;
    var totalAttachments = 0;
    for (final item in conversations) {
      if (item is! Map) continue;
      try {
        final conversationRow = item['conversation'];
        if (conversationRow is! Map) continue;
        final rawConversation = Conversation.fromDb(
          conversationRow.cast<String, Object?>(),
        );
        final conversation = rawConversation.copyWith(
          model: _allowedModels.contains(rawConversation.model)
              ? rawConversation.model
              : 'deepseek-flash',
          effort: _allowedEfforts.contains(rawConversation.effort)
              ? rawConversation.effort
              : 'high',
          providerId: allowedProviders.contains(rawConversation.providerId)
              ? rawConversation.providerId
              : 'deepseek',
        );

        final parsedMessages = <ChatMessage>[];
        final messages = item['messages'];
        if (messages is List) {
          for (final row in messages) {
            if (row is! Map) continue;
            if (++totalMessages > maxImportMessages) {
              throw ImportTooLargeException(
                AppStrings.current.t('import.tooManyItems'),
              );
            }
            final message = ChatMessage.fromDb(row.cast<String, Object?>());
            // Не позволяем импорту подмешать сообщение в другой диалог.
            if (message.conversationId != rawConversation.id) continue;

            // Экспорт не является доверенным источником: не позволяем ему
            // ссылаться на произвольные файлы или переиспользовать чужие
            // imported-изображения. Оставляем только метаданные вложения;
            // локальный файл будет выбран/загружен пользователем заново.
            final attachments = <Attachment>[];
            for (final attachment in message.attachments) {
              if (++totalAttachments > maxImportAttachments) {
                throw ImportTooLargeException(
                  AppStrings.current.t('import.tooManyItems'),
                );
              }
              attachments.add(
                Attachment(
                  // file_id из другого аккаунта/экспорта не должен
                  // отправляться в API. Локальные изображения будут
                  // загружены заново при первом использовании.
                  fileId: '',
                  filename: attachment.filename,
                  mime: attachment.mime,
                  bytes: attachment.bytes,
                  isImage: attachment.isImage,
                  localPath: null,
                ),
              );
            }
            // JSON-экспорт — недоверенный источник. Не переносим
            // tool-calls/results, серверные блоки, цитаты и ошибки: иначе они
            // будут отправлены в API или показаны как доверенные при
            // следующем сообщении.
            parsedMessages.add(
              message.copyWith(
                attachments: attachments,
                blocksJson: '',
                toolCallsJson: '',
                toolResultsJson: '',
                clearCitationsJson: true,
                clearError: true,
              ),
            );
          }
        }

        final sanitizedMessages = sanitizeMessageTree(parsedMessages);
        if (sanitizedMessages.isEmpty) continue;

        // Ничего не перезаписываем: при конфликте ID диалог пропускается.
        final inserted = await repository.importConversationIfAbsent(
          conversation,
          sanitizedMessages,
        );
        if (inserted) imported++;
      } on ImportTooLargeException {
        rethrow;
      } catch (_) {
        // Пропускаем повреждённую запись, остальные импортируем.
      }
    }
    return imported;
  }

  static Map<String, Object?> _exportMessageRow(
    ChatMessage message, {
    required bool includeUsage,
  }) {
    final row = <String, Object?>{
      ...message.toDb(),
      if (!includeUsage) 'usage_json': null,
    };
    // Локальные абсолютные пути не должны утекать вместе с экспортом.
    final raw = row['attachments_json'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is List) {
          for (final item in parsed) {
            if (item is Map) item.remove('local_path');
          }
          row['attachments_json'] = jsonEncode(parsed);
        } else {
          // Некорректный/подменённый attachments_json мог содержать
          // абсолютные пути — не экспортируем его сырым.
          row['attachments_json'] = null;
        }
      } catch (_) {
        // Повреждённый JSON не должен ломать весь экспорт, но и пути из
        // недоверенной строки не должны утечь в файл.
        row['attachments_json'] = null;
      }
    }
    return row;
  }

  static String _encodeExportItem(Map<String, dynamic> item) =>
      const JsonEncoder.withIndent('  ').convert(item);

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  static Object? _readExportJson(String path) =>
      jsonDecode(File(path).readAsStringSync());

  static String _formatBytes(int bytes) {
    const megabyte = 1024 * 1024;
    final value = bytes / megabyte;
    var text = value.toStringAsFixed(value >= 100 ? 0 : 1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
    if (AppStrings.current.locale.languageCode != 'en') {
      text = text.replaceAll('.', ',');
    }
    return '$text ${AppStrings.current.locale.languageCode == 'en' ? 'MB' : 'МБ'}';
  }

  String _safeFileName(String title) {
    final cleaned = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
        .replaceAll(RegExp(r'\s+'), '-')
        .trim();
    if (cleaned.isEmpty) return 'chat';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }
}
