import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../db/chat_repository.dart';
import '../models/models.dart';

/// Экспорт и импорт переписки. Формат — простой JSON и Markdown.
class ChatExportService {
  ChatExportService(this.repository);

  final ChatRepository repository;

  String conversationToMarkdown(
    Conversation conversation,
    List<ChatMessage> messages,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('# ${conversation.title}');
    buffer.writeln();
    buffer.writeln(
      '_Модель: ${conversation.model} · ${_formatDate(conversation.createdAt)}_',
    );
    buffer.writeln();

    for (final message in messages) {
      if (message.role == MessageRole.system) continue;
      if (message.content.trim().isEmpty) continue;

      buffer.writeln(message.role == MessageRole.user ? '## Вы' : '## DeepChat');
      buffer.writeln();
      if (message.attachments.isNotEmpty) {
        buffer.writeln(
          '_Вложения: ${message.attachments.map((a) => a.filename).join(', ')}_',
        );
        buffer.writeln();
      }
      buffer.writeln(message.content.trim());
      buffer.writeln();
      final usage = message.usage;
      if (usage != null && !usage.isEmpty) {
        buffer.writeln(
          '> ${usage.totalTokens} ток · '
          '${usage.costUsd.toStringAsFixed(6)} USD',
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
            {
              ...message.toDb(),
              if (!includeUsage) 'usage_json': null,
            },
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
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      encoding: utf8,
    );
    return file;
  }

  /// Импортирует JSON, созданный [exportAll]. Возвращает число диалогов.
  Future<int> importAll(File file) async {
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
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
        await repository.saveConversation(conversation);

        final messages = item['messages'];
        if (messages is List) {
          for (final row in messages) {
            if (row is! Map) continue;
            final message = ChatMessage.fromDb(row.cast<String, Object?>());
            await repository.saveMessage(message);
          }
        }
        imported++;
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

  String _safeFileName(String title) {
    final cleaned = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
        .replaceAll(RegExp(r'\s+'), '-')
        .trim();
    if (cleaned.isEmpty) return 'chat';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }
}
