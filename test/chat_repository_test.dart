import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/db/app_database.dart';
import 'package:ownkey/core/db/chat_repository.dart';
import 'package:ownkey/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _conversationId = 'db-chat';

Conversation _conversation({
  String id = _conversationId,
  String title = 'Chat',
  DateTime? updatedAt,
}) {
  final now = updatedAt ?? DateTime.utc(2026, 1, 1);
  return Conversation(
    id: id,
    title: title,
    titleAuto: false,
    model: 'deepseek-flash',
    thinking: true,
    effort: 'high',
    createdAt: now,
    updatedAt: now,
  );
}

ChatMessage _message(int seq, {String? conversationId}) {
  return ChatMessage(
    id: 'm$seq',
    conversationId: conversationId ?? _conversationId,
    seq: seq,
    role: seq.isEven ? MessageRole.user : MessageRole.assistant,
    createdAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: seq)),
    content: 'Сообщение $seq',
    parentId: seq == 0 ? null : 'm${seq - 1}',
  );
}

void main() {
  sqfliteFfiInit();

  late Database db;
  late AppDatabase appDb;
  late ChatRepository repository;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.createSchemaForTesting(db);
    appDb = AppDatabase.forTesting(db);
    repository = ChatRepository(appDb);
  });

  tearDown(() async {
    await db.close();
  });

  test('черновик сохраняется, читается и переживает перезапуск', () async {
    await repository.saveConversation(_conversation());
    await repository.saveDraft(_conversationId, 'неотправленный текст');

    expect(await repository.draft(_conversationId), 'неотправленный текст');
    expect(await repository.allDrafts(), {
      _conversationId: 'неотправленный текст',
    });

    // Новый экземпляр репозитория на той же БД — как после force-stop.
    final reopened = ChatRepository(AppDatabase.forTesting(db));
    final drafts = await reopened.allDrafts();
    expect(drafts[_conversationId], 'неотправленный текст');
  });

  test('чат с черновиком виден в истории, пустой — удаляется', () async {
    await repository.saveConversation(_conversation());
    await repository.saveDraft(_conversationId, 'черновик');

    final visible = await repository.conversations();
    expect(visible.map((c) => c.id), contains(_conversationId));
    expect(
      visible.firstWhere((c) => c.id == _conversationId).draft,
      'черновик',
    );

    await repository.deleteEmptyConversations();
    expect(
      (await repository.conversations()).map((c) => c.id),
      contains(_conversationId),
    );

    await repository.saveDraft(_conversationId, '');
    await repository.deleteEmptyConversations();
    expect(
      (await repository.conversations()).map((c) => c.id),
      isNot(contains(_conversationId)),
    );
  });

  test('поиск находит черновик без сообщений', () async {
    await repository.saveConversation(_conversation());
    await repository.saveDraft(_conversationId, 'уникальное слово черновика');

    final found = await repository.searchConversations('уникальное');
    expect(found.map((c) => c.id), contains(_conversationId));
  });

  test('миграция 10 → 11 добавляет draft_text', () async {
    final old = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(old.close);
    await old.execute('''
      CREATE TABLE conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        title_auto INTEGER NOT NULL DEFAULT 1,
        model TEXT NOT NULL,
        thinking INTEGER NOT NULL DEFAULT 1,
        effort TEXT NOT NULL DEFAULT 'high',
        web_search INTEGER NOT NULL DEFAULT 0,
        pinned INTEGER NOT NULL DEFAULT 0,
        preview TEXT NOT NULL DEFAULT '',
        current_message_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await AppDatabase.upgradeForTesting(old, 10, 11);
    final columns = await old.rawQuery('PRAGMA table_info(conversations)');
    expect(columns.map((row) => row['name']), contains('draft_text'));
  });

  test(
    'миграция 11 → 12 добавляет provider_id со значением deepseek',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(old.close);
      await old.execute('''
      CREATE TABLE conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        title_auto INTEGER NOT NULL DEFAULT 1,
        model TEXT NOT NULL,
        thinking INTEGER NOT NULL DEFAULT 1,
        effort TEXT NOT NULL DEFAULT 'high',
        web_search INTEGER NOT NULL DEFAULT 0,
        pinned INTEGER NOT NULL DEFAULT 0,
        preview TEXT NOT NULL DEFAULT '',
        draft_text TEXT NOT NULL DEFAULT '',
        current_message_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
      await old.insert('conversations', {
        'id': 'old-chat',
        'title': 'Old',
        'model': 'deepseek-flash',
        'created_at': 1,
        'updated_at': 1,
      });

      await AppDatabase.upgradeForTesting(old, 11, 12);
      final columns = await old.rawQuery('PRAGMA table_info(conversations)');
      expect(columns.map((row) => row['name']), contains('provider_id'));
      final rows = await old.query('conversations');
      expect(rows.single['provider_id'], 'deepseek');
    },
  );

  test('превью очищается от Markdown при записи и находится поиском', () async {
    await repository.saveConversation(_conversation());
    await repository.saveMessage(
      ChatMessage(
        id: 'preview-msg',
        conversationId: _conversationId,
        seq: 0,
        role: MessageRole.user,
        createdAt: DateTime.utc(2026, 1, 1),
        content: 'привет',
      ),
    );
    await repository.touchConversation(
      _conversationId,
      preview: '**важно** и `код` [ссылка](https://example.com)',
    );

    final stored = await repository.conversation(_conversationId);
    expect(stored?.preview, 'важно и код ссылка');
    expect(stored?.providerId, 'deepseek');

    final found = await repository.searchConversations('важно');
    expect(found.map((c) => c.id), contains(_conversationId));
  });

  test('страница старых сообщений: порядок и скорость на 5000 строк', () async {
    await repository.saveConversation(
      _conversation(updatedAt: DateTime.utc(2026, 1, 2)),
    );
    final batch = db.batch();
    for (var i = 0; i < 5000; i++) {
      batch.insert('messages', _message(i).toDb());
    }
    await batch.commit(noResult: true);

    final watch = Stopwatch()..start();
    final page = await repository.messagesBefore(
      _conversationId,
      5000,
      limit: 300,
    );
    watch.stop();
    // 5000 — верхняя граница seq; берём последние 300 из 0..4999.
    expect(page.length, 300);
    expect(page.first.seq, 4700);
    expect(page.last.seq, 4999);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    debugPrint('sqlite page 300 of 5000: ${watch.elapsedMilliseconds} ms');
  });

  test('общая статистика суммирует расход всех чатов и моделей', () async {
    await repository.saveConversation(_conversation());
    await repository.saveConversation(
      _conversation(id: 'db-chat-2', title: 'Second'),
    );
    Future<void> save(String conversationId, int seq, TokenUsage usage) async {
      await repository.saveMessage(
        ChatMessage(
          id: '$conversationId-$seq',
          conversationId: conversationId,
          seq: seq,
          role: MessageRole.assistant,
          createdAt: DateTime.utc(2026, 1, 1),
          usage: usage,
        ),
      );
    }

    await save(
      _conversationId,
      0,
      const TokenUsage(
        totalTokens: 100,
        promptTokens: 80,
        completionTokens: 20,
        costUsd: 0.001,
        model: 'deepseek-flash',
      ),
    );
    await save(
      'db-chat-2',
      0,
      const TokenUsage(
        totalTokens: 300,
        promptTokens: 200,
        completionTokens: 100,
        costUsd: 0.02,
        model: 'deepseek-v4-pro',
      ),
    );

    final usage = await repository.globalUsage();
    expect(usage.total.tokens, 400);
    expect(usage.total.responses, 2);
    expect(usage.total.costUsd, closeTo(0.021, 1e-9));
    expect(usage.chats, 2);
    expect(usage.byModel['deepseek-flash']?.tokens, 100);
    expect(usage.byModel['deepseek-v4-pro']?.tokens, 300);
  });
}
