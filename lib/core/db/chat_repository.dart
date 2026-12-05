import 'package:sqflite/sqflite.dart';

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
    await _db.db.insert(
      'conversations',
      conversation.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> touchConversation(
    String id, {
    String? preview,
    String? title,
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
      await txn.delete('messages', where: 'conversation_id = ?', whereArgs: [id]);
      await txn.delete('conversations', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> deleteAllConversations() async {
    await _db.db.transaction((txn) async {
      await txn.delete('messages');
      await txn.delete('conversations');
    });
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

  Future<void> saveMessage(ChatMessage message) async {
    await _db.db.insert(
      'messages',
      message.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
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
