import 'dart:convert';

import '../models/models.dart';
import 'app_database.dart';

class ChatRepository {
  ChatRepository(this._db);

  final AppDatabase _db;

  // --- conversations ---

  Future<List<Conversation>> conversations() async {
    final rows = await _db.db.query(
      'conversations',
      orderBy: 'pinned DESC, updated_at DESC',
    );
    return rows.map(Conversation.fromDb).toList();
  }

  Future<Conversation?> conversation(String id) async {
    final rows = await _db.db.query(
      'conversations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Conversation.fromDb(rows.first);
  }

  Future<void> saveConversation(Conversation conversation) async {
    final values = conversation.toDb();
    final updated = await _db.db.update(
      'conversations',
      values,
      where: 'id = ?',
      whereArgs: [conversation.id],
    );
    if (updated == 0) {
      await _db.db.insert('conversations', values);
    }
  }

  Future<void> touchConversation(
    String id, {
    String? preview,
    String? title,
    bool? titleAuto,
    String? model,
    bool? thinking,
    String? effort,
    bool? webSearch,
    String? currentMessageId,
  }) async {
    final values = <String, Object?>{
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (preview != null) values['preview'] = preview;
    if (title != null) values['title'] = title;
    if (titleAuto != null) values['title_auto'] = titleAuto ? 1 : 0;
    if (model != null) values['model'] = model;
    if (thinking != null) values['thinking'] = thinking ? 1 : 0;
    if (effort != null) values['effort'] = effort;
    if (webSearch != null) values['web_search'] = webSearch ? 1 : 0;
    if (currentMessageId != null) {
      values['current_message_id'] = currentMessageId;
    }
    await _db.db.update(
      'conversations',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteConversation(String id) async {
    await _db.db.transaction((txn) async {
      await txn.delete(
        'messages',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete('conversations', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> deleteAllConversations() async {
    await _db.db.transaction((txn) async {
      await txn.delete('messages');
      await txn.delete('conversations');
    });
  }

  Future<List<String>> attachmentPathsForConversation(
    String conversationId,
  ) async {
    final rows = await _db.db.query(
      'messages',
      columns: ['attachments_json'],
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
    );
    return _attachmentPaths(rows);
  }

  Future<List<String>> allAttachmentPaths() async {
    final rows = await _db.db.query('messages', columns: ['attachments_json']);
    return _attachmentPaths(rows);
  }

  List<String> _attachmentPaths(List<Map<String, Object?>> rows) {
    final paths = <String>{};
    for (final row in rows) {
      final raw = row['attachments_json'] as String?;
      if (raw == null || raw.isEmpty) continue;
      try {
        final list = jsonDecode(raw);
        if (list is! List) continue;
        for (final item in list) {
          if (item is Map) {
            final path = item['local_path'];
            if (path is String && path.isNotEmpty) paths.add(path);
          }
        }
      } catch (_) {
        // Повреждённый attachments_json не должен мешать удалению чата.
      }
    }
    return paths.toList();
  }

  // --- messages ---

  Future<List<ChatMessage>> messages(String conversationId) async {
    final rows = await _db.db.query(
      'messages',
      where: 'conversation_id = ? AND active = 1',
      whereArgs: [conversationId],
      orderBy: 'seq ASC',
    );
    return rows.map(ChatMessage.fromDb).toList();
  }

  /// Все сообщения, включая неактивные ветки.
  Future<List<ChatMessage>> allMessages(String conversationId) async {
    final rows = await _db.db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'seq ASC, variant ASC',
    );
    return rows.map(ChatMessage.fromDb).toList();
  }

  Future<void> setActive(String messageId, bool active) async {
    await _db.db.update(
      'messages',
      {'active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  Future<int> maxVariant(String conversationId, int seq) async {
    final rows = await _db.db.rawQuery(
      'SELECT MAX(variant) AS v FROM messages WHERE conversation_id = ? AND seq = ?',
      [conversationId, seq],
    );
    return (rows.first['v'] as int?) ?? 0;
  }

  /// Поиск по названию, превью и содержимому сообщений.
  Future<List<Conversation>> searchConversations(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return conversations();
    final escaped = trimmed
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '\\%')
        .replaceAll('_', '\\_');
    final like = '%$escaped%';

    // Сначала пробуем FTS5. Если SQLCipher собран без FTS5, таблицы нет
    // или запрос синтаксически некорректен — ниже сработает LIKE-fallback.
    try {
      final match = _ftsMatch(trimmed);
      if (match != null) {
        final rows = await _db.db.rawQuery(
          'SELECT DISTINCT c.* FROM conversations c '
          "WHERE c.title LIKE ? ESCAPE '\\' "
          "OR c.preview LIKE ? ESCAPE '\\' "
          'OR c.id IN ('
          'SELECT conversation_id FROM messages_fts '
          'WHERE messages_fts MATCH ?'
          ') '
          'OR c.id IN ('
          'SELECT conversation_id FROM conversations_fts '
          'WHERE conversations_fts MATCH ?'
          ') '
          'ORDER BY c.pinned DESC, c.updated_at DESC',
          [like, like, match, match],
        );
        if (rows.isNotEmpty) {
          return rows.map(Conversation.fromDb).toList();
        }
      }
    } catch (_) {
      // fallback ниже
    }

    final rows = await _db.db.rawQuery(
      "SELECT DISTINCT c.* FROM conversations c "
      'LEFT JOIN messages m ON m.conversation_id = c.id '
      "WHERE c.title LIKE ? ESCAPE '\\' "
      "OR c.preview LIKE ? ESCAPE '\\' "
      "OR m.content LIKE ? ESCAPE '\\' "
      'ORDER BY c.pinned DESC, c.updated_at DESC',
      [like, like, like],
    );
    return rows.map(Conversation.fromDb).toList();
  }

  String? _ftsMatch(String query) {
    final terms = query
        .replaceAll(RegExp(r'[^\wА-Яа-яЁё]'), ' ')
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .map((term) => '$term*')
        .toList();
    if (terms.isEmpty) return null;
    return terms.join(' AND ');
  }

  Future<void> saveMessage(ChatMessage message) async {
    final values = message.toDb();
    // UPDATE вместо INSERT OR REPLACE: REPLACE может не вызвать DELETE-
    // триггер FTS и оставить старую запись индекса. UPDATE также позволяет
    // триггеру пропускать промежуточные draft-состояния `streaming`.
    final updated = await _db.db.update(
      'messages',
      values,
      where: 'id = ?',
      whereArgs: [message.id],
    );
    if (updated == 0) {
      // Проверяем диалог в той же транзакции, что и INSERT: иначе
      // параллельное удаление чата может оставить «осиротевшее» сообщение.
      await _db.db.transaction((txn) async {
        final conversation = await txn.query(
          'conversations',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [message.conversationId],
          limit: 1,
        );
        if (conversation.isEmpty) return;
        await txn.insert('messages', values);
      });
    }
  }

  /// Безопасный импорт: вставляет диалог и сообщения одной транзакцией,
  /// только если ни один из ID ещё не занят. Ничего не перезаписывает.
  Future<bool> importConversationIfAbsent(
    Conversation conversation,
    List<ChatMessage> messages,
  ) async {
    return _db.db.transaction((txn) async {
      final existingConversation = await txn.query(
        'conversations',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [conversation.id],
        limit: 1,
      );
      if (existingConversation.isNotEmpty) return false;

      for (final message in messages) {
        final existingMessage = await txn.query(
          'messages',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [message.id],
          limit: 1,
        );
        if (existingMessage.isNotEmpty) return false;
      }

      await txn.insert('conversations', conversation.toDb());
      for (final message in messages) {
        await txn.insert('messages', message.toDb());
      }
      return true;
    });
  }

  Future<void> deleteMessage(String id) async {
    await _db.db.delete('messages', where: 'id = ?', whereArgs: [id]);
  }

  /// Удаляет сообщения с seq >= указанного — используется при редактировании
  /// и перегенерации ответа.
  Future<void> deleteMessagesFrom(String conversationId, int seq) async {
    await _db.db.delete(
      'messages',
      where: 'conversation_id = ? AND seq >= ?',
      whereArgs: [conversationId, seq],
    );
  }

  Future<int> nextSeq(String conversationId) async {
    final rows = await _db.db.rawQuery(
      'SELECT MAX(seq) AS max_seq FROM messages WHERE conversation_id = ?',
      [conversationId],
    );
    final value = rows.first['max_seq'] as int?;
    return (value ?? -1) + 1;
  }
}
