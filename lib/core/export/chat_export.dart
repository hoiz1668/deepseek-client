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
import '../storage/local_file_policy.dart';
import 'message_tree_sanitizer.dart';

/// Экспорт и импорт переписки. Формат — простой JSON и Markdown.
class ChatExportService {
  ChatExportService(this.repository);

  /// Верхняя граница JSON-экспорта. Файл читается целиком, поэтому без
  /// лимита большой/специально сформированный документ может вызвать OOM.
  static const int maxImportBytes = 256 * 1024 * 1024;

  final ChatRepository repository;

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
    final file = File('${directory.path}/$name.md');
    await file.writeAsString(
      conversationToMarkdown(conversation, messages),
      encoding: utf8,
    );
    return file;
  }

  /// Экспорт всей истории в один JSON-файл (без ключа и настроек).
  Future<File> exportAll({bool includeUsage = true}) async {
    final conversations = await repository.conversations();
    final items = <Map<String, dynamic>>[];

    for (final conversation in conversations) {
      final messages = await repository.allMessages(conversation.id);
      items.add({
        'conversation': conversation.toDb(),
        'messages': [
          for (final message in messages)
            {...message.toDb(), if (!includeUsage) 'usage_json': null},
        ],
      });
    }

    final data = {
      'app': 'DeepChat',
      'format': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'conversations': items,
    };

    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '-');
    final file = File('${directory.path}/deepchat-export-$stamp.json');
    final encoded = await compute(_encodeExportJson, data);
    await file.writeAsString(encoded, encoding: utf8);
    return file;
  }

  /// Импортирует JSON, созданный [exportAll]. Возвращает число диалогов.
  Future<int> importAll(File file) async {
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
      throw const FormatException('Это не файл экспорта DeepChat');
    }

    var imported = 0;
    for (final item in decoded['conversations'] as List) {
      if (item is! Map) continue;
      try {
        final conversationRow = item['conversation'];
        if (conversationRow is! Map) continue;
        final conversation = Conversation.fromDb(
          conversationRow.cast<String, Object?>(),
        );

        final parsedMessages = <ChatMessage>[];
        final messages = item['messages'];
        if (messages is List) {
          for (final row in messages) {
            if (row is! Map) continue;
            final message = ChatMessage.fromDb(row.cast<String, Object?>());
            // Не позволяем импорту подмешать сообщение в другой диалог.
            if (message.conversationId != conversation.id) continue;

            // Экспорт не является доверенным источником: не позволяем ему
            // ссылаться на произвольные файлы устройства. Сохраняем только
            // изображения из управляемого каталога imported_images.
            final attachments = <Attachment>[];
            for (final attachment in message.attachments) {
              final safePath = await LocalFilePolicy.safeImportedImage(
                attachment.localPath,
              );
              attachments.add(
                Attachment(
                  fileId: attachment.fileId,
                  filename: attachment.filename,
                  mime: attachment.mime,
                  bytes: attachment.bytes,
                  isImage: attachment.isImage,
                  localPath: safePath,
                ),
              );
            }
            final safeBlocks =
                ChatMessage.tryParseServerToolCalls(message.blocksJson) == null
                ? ''
                : message.blocksJson;
            parsedMessages.add(
              message.copyWith(
                attachments: attachments,
                blocksJson: safeBlocks,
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
      } catch (_) {
        // Пропускаем повреждённую запись, остальные импортируем.
      }
    }
    return imported;
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  static String _encodeExportJson(Map<String, dynamic> data) =>
      const JsonEncoder.withIndent('  ').convert(data);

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
