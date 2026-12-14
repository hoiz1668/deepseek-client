import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../text/plain_preview.dart';
import 'app_database.dart';

/// Суммарный расход по одной модели или по всей истории.
class UsageBreakdown {
  const UsageBreakdown({
    this.tokens = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cacheHitTokens = 0,
    this.costUsd = 0,
    this.responses = 0,
  });

  final int tokens;
  final int promptTokens;
  final int completionTokens;
  final int cacheHitTokens;
  final double costUsd;
  final int responses;

  bool get isEmpty => responses == 0;
}

/// Общий расход за всё время: по всем чатам и моделям.
class GlobalUsage {
  const GlobalUsage({
    this.total = const UsageBreakdown(),
    this.chats = 0,
    this.byModel = const {},
  });

  final UsageBreakdown total;

  /// Сколько чатов содержит хотя бы один оплаченный ответ.
  final int chats;

  /// Разбивка по моделям, ключ — реальный id модели.
  final Map<String, UsageBreakdown> byModel;

  bool get isEmpty => total.isEmpty;

  GlobalUsage withChats(int value) =>
      GlobalUsage(total: total, chats: value, byModel: byModel);
}

class ChatRepository {
  ChatRepository(this._db);

  final AppDatabase _db;

  // --- conversations ---

  Future<List<Conversation>> conversations() async {
    // Пустые черновики без текста не показываем в истории: запись остаётся
    // в БД (нужна для сохранения первого сообщения), но появляется в
    // списке вместе с первым сообщением или непустым черновиком.
    final rows = await _db.db.rawQuery(
      'SELECT c.* FROM conversations c '
      'WHERE EXISTS ('
      'SELECT 1 FROM messages m WHERE m.conversation_id = c.id'
      ') OR COALESCE(c.draft_text, \'\') <> \'\' '
      'ORDER BY c.pinned DESC, c.updated_at DESC',
    );
    return rows.map(Conversation.fromDb).toList();
  }

  /// Удаляет пустые черновики, оставшиеся от предыдущих запусков/падений.
  Future<void> deleteEmptyConversations() async {
    await _db.db.delete(
      'conversations',
      where:
          'NOT EXISTS ('
          'SELECT 1 FROM messages m WHERE m.conversation_id = conversations.id'
          ') AND COALESCE(draft_text, \'\') = \'\'',
    );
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

  /// Сохраняет неотправленный текст. Не трогает `updated_at`, чтобы
  /// история не переставлялась при каждом нажатии клавиши.
  Future<void> saveDraft(String conversationId, String text) async {
    await _db.db.update(
      'conversations',
      {'draft_text': text},
      where: 'id = ?',
      whereArgs: [conversationId],
    );
  }

  Future<String?> draft(String conversationId) async {
    final rows = await _db.db.query(
      'conversations',
      columns: ['draft_text'],
      where: 'id = ?',
      whereArgs: [conversationId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['draft_text'] as String? ?? '';
  }

  /// Все непустые черновики — для восстановления после перезапуска.
  Future<Map<String, String>> allDrafts() async {
    final rows = await _db.db.query(
      'conversations',
      columns: ['id', 'draft_text'],
      where: "COALESCE(draft_text, '') <> ''",
    );
    return {
      for (final row in rows)
        row['id'] as String: row['draft_text'] as String? ?? '',
    };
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
    if (preview != null) values['preview'] = plainPreview(preview);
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

  /// Страница путей вложений для удаления всей истории без загрузки
  /// attachments_json всех сообщений сразу.
  Future<({int afterRowid, List<String> paths})> attachmentPathsPage(
    int afterRowid, {
    int limit = 500,
  }) async {
    final rows = await _db.db.rawQuery(
      'SELECT rowid AS rowid, attachments_json FROM messages '
      'WHERE rowid > ? ORDER BY rowid ASC LIMIT ?',
      [afterRowid, limit],
    );
    final next = rows.isEmpty ? afterRowid : rows.last['rowid'] as int;
    return (afterRowid: next, paths: _attachmentPaths(rows));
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
  ///
  /// [minSeq] позволяет загрузить только хвост диалога: это основной способ
  /// не держать в памяти всю историю большого чата.
  Future<List<ChatMessage>> allMessages(
    String conversationId, {
    int? minSeq,
  }) async {
    final rows = await _db.db.query(
      'messages',
      where: minSeq == null
          ? 'conversation_id = ?'
          : 'conversation_id = ? AND seq >= ?',
      whereArgs: minSeq == null ? [conversationId] : [conversationId, minSeq],
      orderBy: 'seq ASC, variant ASC',
    );
    return rows.map(ChatMessage.fromDb).toList();
  }

  /// Сообщения старше [seq] — для кнопки «загрузить ещё» в длинном чате.
  Future<List<ChatMessage>> messagesBefore(
    String conversationId,
    int seq, {
    int limit = 300,
  }) async {
    final rows = await _db.db.query(
      'messages',
      where: 'conversation_id = ? AND seq < ?',
      whereArgs: [conversationId, seq],
      orderBy: 'seq DESC, variant DESC',
      limit: limit,
    );
    return rows.reversed.map(ChatMessage.fromDb).toList();
  }

  Future<int?> maxSeq(String conversationId) async {
    final rows = await _db.db.rawQuery(
      'SELECT MAX(seq) AS max_seq FROM messages WHERE conversation_id = ?',
      [conversationId],
    );
    return rows.first['max_seq'] as int?;
  }

  Future<int?> seqOf(String messageId) async {
    final rows = await _db.db.query(
      'messages',
      columns: ['seq'],
      where: 'id = ?',
      whereArgs: [messageId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['seq'] as int?;
  }

  /// Полный путь от листа до корня через `parent_id`.
  ///
  /// Нужен только на момент формирования запроса к API: UI хранит лишь
  /// последнее окно сообщений, а API должен получить контекст всей ветки.
  /// `UNION` вместо `UNION ALL` защищает от зацикленного `parent_id`.
  Future<List<ChatMessage>> messagePath(
    String conversationId,
    String leafId, {
    int? maxChars,
  }) async {
    final budget = maxChars ?? (1 << 60);
    final rows = await _db.db.rawQuery(
      '''
      WITH RECURSIVE path(
        id, conversation_id, seq, role, content, reasoning, status, error,
        attachments_json, blocks_json, citations_json, usage_json, variant,
        active, tool_calls_json, tool_results_json, parent_id, created_at,
        depth, chars
      ) AS (
        SELECT
          id, conversation_id, seq, role, content, reasoning, status, error,
          attachments_json, blocks_json, citations_json, usage_json, variant,
          active, tool_calls_json, tool_results_json, parent_id, created_at,
          0,
          length(COALESCE(content, '')) + length(COALESCE(reasoning, '')) +
          length(COALESCE(blocks_json, '')) +
          length(COALESCE(tool_calls_json, '')) +
          length(COALESCE(tool_results_json, ''))
        FROM messages
        WHERE id = ? AND conversation_id = ?
        UNION ALL
        SELECT
          m.id, m.conversation_id, m.seq, m.role, m.content, m.reasoning,
          m.status, m.error, m.attachments_json, m.blocks_json,
          m.citations_json, m.usage_json, m.variant, m.active,
          m.tool_calls_json, m.tool_results_json, m.parent_id, m.created_at,
          p.depth + 1,
          p.chars + length(COALESCE(m.content, '')) +
          length(COALESCE(m.reasoning, '')) +
          length(COALESCE(m.blocks_json, '')) +
          length(COALESCE(m.tool_calls_json, '')) +
          length(COALESCE(m.tool_results_json, ''))
        FROM messages m
        JOIN path p ON m.id = p.parent_id
        WHERE m.conversation_id = ? AND p.depth < 5000
          AND p.chars < ?
      )
      SELECT
        id, conversation_id, seq, role, content, reasoning, status, error,
        attachments_json, blocks_json, citations_json, usage_json, variant,
        active, tool_calls_json, tool_results_json, parent_id, created_at
      FROM path ORDER BY seq ASC
      ''',
      [leafId, conversationId, conversationId, budget],
    );
    return rows.map(ChatMessage.fromDb).toList();
  }

  /// Суммарный расход без создания объектов на каждое сообщение.
  Future<({int tokens, double cost})> usageTotals(String conversationId) async {
    // Читаем только колонку usage_json: разбор JSON уводим в изолят, иначе
    // на длинном чате (тысячи сообщений) UI-поток замирает при открытии.
    final rows = await _db.db.query(
      'messages',
      columns: ['usage_json'],
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
    );
    final raw = <String>[
      for (final row in rows)
        if (row['usage_json'] case final String value when value.isNotEmpty)
          value,
    ];
    if (raw.isEmpty) return (tokens: 0, cost: 0.0);
    return compute(_sumUsageTotals, raw);
  }

  /// Общий расход по всей истории. Разбор usage_json уводим в изолят:
  /// на больших архивах это тысячи строк, и UI-поток не должен ждать.
  Future<GlobalUsage> globalUsage() async {
    final rows = await _db.db.query(
      'messages',
      columns: ['usage_json'],
      where: "COALESCE(usage_json, '') <> ''",
    );
    final raw = <String>[
      for (final row in rows)
        if (row['usage_json'] case final String value when value.isNotEmpty)
          value,
    ];
    final chatsRows = await _db.db.rawQuery(
      "SELECT COUNT(DISTINCT conversation_id) AS chats FROM messages "
      "WHERE COALESCE(usage_json, '') <> ''",
    );
    final chats = chatsRows.first['chats'] as int? ?? 0;
    if (raw.isEmpty) return GlobalUsage(chats: chats);
    final usage = await compute(_sumGlobalUsage, raw);
    return usage.withChats(chats);
  }

  static GlobalUsage _sumGlobalUsage(List<String> raw) {
    var total = const UsageBreakdown();
    final byModel = <String, UsageBreakdown>{};
    for (final value in raw) {
      try {
        final usage = TokenUsage.tryParse(jsonDecode(value));
        if (usage == null) continue;
        total = _addUsage(total, usage);
        final model = usage.model.isEmpty ? 'unknown' : usage.model;
        byModel[model] = _addUsage(
          byModel[model] ?? const UsageBreakdown(),
          usage,
        );
      } catch (_) {
        // Повреждённая строка не должна ломать счётчик.
      }
    }
    return GlobalUsage(total: total, byModel: byModel);
  }

  static UsageBreakdown _addUsage(UsageBreakdown sum, TokenUsage usage) {
    return UsageBreakdown(
      tokens: sum.tokens + usage.totalTokens,
      promptTokens: sum.promptTokens + usage.promptTokens,
      completionTokens: sum.completionTokens + usage.completionTokens,
      cacheHitTokens: sum.cacheHitTokens + usage.cacheHitTokens,
      costUsd: sum.costUsd + usage.costUsd,
      responses: sum.responses + 1,
    );
  }

  static ({int tokens, double cost}) _sumUsageTotals(List<String> raw) {
    var tokens = 0;
    var cost = 0.0;
    for (final value in raw) {
      try {
        final usage = TokenUsage.tryParse(jsonDecode(value));
        if (usage == null) continue;
        tokens += usage.totalTokens;
        cost += usage.costUsd;
      } catch (_) {
        // Повреждённая строка не должна ломать счётчик.
      }
    }
    return (tokens: tokens, cost: cost);
  }

  /// Только usage-поля без тяжёлого содержимого — для панели расхода.
  Future<List<ChatMessage>> usageMessages(String conversationId) async {
    final rows = await _db.db.query(
      'messages',
      columns: [
        'id',
        'conversation_id',
        'seq',
        'role',
        'created_at',
        'usage_json',
      ],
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
          'WHERE (EXISTS ('
          'SELECT 1 FROM messages m WHERE m.conversation_id = c.id'
          ") OR COALESCE(c.draft_text, '') <> '') AND ("
          "c.title LIKE ? ESCAPE '\\' "
          "OR c.preview LIKE ? ESCAPE '\\' "
          "OR c.draft_text LIKE ? ESCAPE '\\' "
          'OR c.id IN ('
          'SELECT conversation_id FROM messages_fts '
          'WHERE messages_fts MATCH ?'
          ') '
          'OR c.id IN ('
          'SELECT conversation_id FROM conversations_fts '
          'WHERE conversations_fts MATCH ?'
          ')'
          ') '
          'ORDER BY c.pinned DESC, c.updated_at DESC '
          'LIMIT 200',
          [like, like, like, match, match],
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
      'WHERE (EXISTS ('
      'SELECT 1 FROM messages e WHERE e.conversation_id = c.id'
      ") OR COALESCE(c.draft_text, '') <> '') AND ("
      "c.title LIKE ? ESCAPE '\\' "
      "OR c.preview LIKE ? ESCAPE '\\' "
      "OR c.draft_text LIKE ? ESCAPE '\\' "
      "OR m.content LIKE ? ESCAPE '\\'"
      ') '
      'ORDER BY c.pinned DESC, c.updated_at DESC '
      'LIMIT 200',
      [like, like, like, like],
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

      // Проверяем занятые ID пачками, а не отдельным SELECT на сообщение.
      const chunkSize = 500;
      for (var start = 0; start < messages.length; start += chunkSize) {
        final end = start + chunkSize < messages.length
            ? start + chunkSize
            : messages.length;
        final ids = [for (var i = start; i < end; i++) messages[i].id];
        final placeholders = List.filled(ids.length, '?').join(',');
        final existing = await txn.rawQuery(
          'SELECT id FROM messages WHERE id IN ($placeholders)',
          ids,
        );
        if (existing.isNotEmpty) return false;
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
