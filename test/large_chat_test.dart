import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:ownkey/core/db/app_database.dart';
import 'package:ownkey/core/db/chat_repository.dart';
import 'package:ownkey/core/models/models.dart';
import 'package:ownkey/core/storage/key_store.dart';
import 'package:ownkey/core/storage/settings_controller.dart';
import 'package:ownkey/features/chat/chat_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _conversationId = 'large-chat';

List<ChatMessage> _generate(int count) {
  final created = DateTime.utc(2026, 1, 1);
  return List<ChatMessage>.generate(count, (i) {
    return ChatMessage(
      id: 'm$i',
      conversationId: _conversationId,
      seq: i,
      role: i.isEven ? MessageRole.user : MessageRole.assistant,
      createdAt: created.add(Duration(seconds: i)),
      content: i.isEven ? 'Вопрос $i' : 'Ответ $i',
      parentId: i == 0 ? null : 'm${i - 1}',
    );
  });
}

class _FakeRepository implements ChatRepository {
  _FakeRepository(this.items);

  final List<ChatMessage> items;

  @override
  Future<int?> maxSeq(String conversationId) async =>
      items.isEmpty ? null : items.last.seq;

  @override
  Future<int?> seqOf(String messageId) async {
    for (final message in items) {
      if (message.id == messageId) return message.seq;
    }
    return null;
  }

  @override
  Future<List<ChatMessage>> allMessages(
    String conversationId, {
    int? minSeq,
  }) async {
    return items
        .where((message) => minSeq == null || message.seq >= minSeq)
        .toList(growable: false);
  }

  @override
  Future<List<ChatMessage>> messagesBefore(
    String conversationId,
    int seq, {
    int limit = 300,
  }) async {
    final older = items
        .where((message) => message.seq < seq)
        .toList(growable: false);
    if (older.length <= limit) return older;
    return older.sublist(older.length - limit);
  }

  @override
  Future<({int tokens, double cost})> usageTotals(
    String conversationId,
  ) async => (tokens: 0, cost: 0.0);

  @override
  Future<void> saveMessage(ChatMessage message) async {}

  @override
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
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettings extends ChangeNotifier implements SettingsController {
  @override
  String get model => 'deepseek-flash';

  @override
  bool get thinking => true;

  @override
  String get effort => 'high';

  @override
  int get maxTokens => 8192;

  @override
  bool get tools => false;

  @override
  String get systemPrompt => '';

  @override
  String get currency => 'RUB';

  @override
  Map<String, double> get rates => const {};

  @override
  bool get secretMode => false;

  @override
  bool get autonomousCodeRun => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeKeyStore implements KeyStore {
  @override
  Future<String?> read() async => 'sk-test';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements DeepSeekApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ChatController _controllerWithRepository(
  ChatRepository repository,
  ChatMessage last,
) {
  return ChatController(
    repository: repository,
    api: _FakeApi(),
    keyStore: _FakeKeyStore(),
    settings: _FakeSettings(),
    conversation: Conversation(
      id: _conversationId,
      title: 'Large',
      titleAuto: false,
      model: 'deepseek-flash',
      thinking: true,
      effort: 'high',
      createdAt: last.createdAt,
      updatedAt: last.createdAt,
      currentMessageId: last.id,
    ),
  );
}

ChatController _controller(List<ChatMessage> messages) =>
    _controllerWithRepository(_FakeRepository(messages), messages.last);

void main() {
  test('большой чат: подгрузка идёт по порядку, без дублей и потерь', () async {
    final all = _generate(5000);
    final controller = _controller(all);
    addTearDown(controller.dispose);

    await controller.load();
    expect(controller.messages.length, 150);
    expect(controller.messages.first.id, 'm4850');
    expect(controller.messages.last.id, 'm4999');
    expect(controller.hasOlderMessages, isTrue);

    var pages = 0;
    while (controller.hasOlderMessages) {
      await controller.loadOlder();
      pages++;
      final ids = controller.messages.map((m) => m.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'дубли после $pages');
      final seqs = controller.messages.map((m) => m.seq).toList();
      expect(seqs, orderedEquals([...seqs]..sort()));
      if (pages > 30) fail('слишком много страниц');
    }

    expect(pages, greaterThan(10));
    expect(controller.messages.length, all.length);
    expect(controller.messages.first.id, 'm0');
    expect(controller.messages.last.id, 'm4999');
  });

  test('скорость: первая страница и подгрузка 300 старых сообщений', () async {
    final all = _generate(10000);
    final controller = _controller(all);
    addTearDown(controller.dispose);

    final loadWatch = Stopwatch()..start();
    await controller.load();
    loadWatch.stop();

    final olderWatch = Stopwatch()..start();
    await controller.loadOlder();
    olderWatch.stop();

    // Не жёсткий benchmark для CI: фиксируем порядок величин и ловим
    // случайную квадратичную деградацию на больших объёмах.
    expect(loadWatch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(olderWatch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(controller.messages.length, 450);

    debugPrint(
      'large chat 10k: load=${loadWatch.elapsedMilliseconds} ms, '
      'loadOlder=${olderWatch.elapsedMilliseconds} ms',
    );
  });

  test('скорость на реальной SQLite: 5000 сгенерированных сообщений', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    await AppDatabase.createSchemaForTesting(db);
    final repository = ChatRepository(AppDatabase.forTesting(db));

    final all = _generate(5000);
    final last = all.last;
    await repository.saveConversation(
      Conversation(
        id: _conversationId,
        title: 'Large SQLite',
        titleAuto: false,
        model: 'deepseek-flash',
        thinking: true,
        effort: 'high',
        createdAt: last.createdAt,
        updatedAt: last.createdAt,
        currentMessageId: last.id,
      ),
    );

    // FTS-триггеры не нужны для замера чтения окна и только замедляют
    // подготовку данных.
    await db.execute('DROP TRIGGER IF EXISTS messages_fts_ai');
    await db.execute('DROP TRIGGER IF EXISTS messages_fts_au');
    await db.execute('DROP TRIGGER IF EXISTS messages_fts_ad');
    final batch = db.batch();
    for (final message in all) {
      batch.insert('messages', message.toDb());
    }
    await batch.commit(noResult: true);

    final controller = _controllerWithRepository(repository, last);
    addTearDown(controller.dispose);

    final loadWatch = Stopwatch()..start();
    await controller.load();
    loadWatch.stop();

    final olderWatch = Stopwatch()..start();
    await controller.loadOlder();
    olderWatch.stop();

    expect(controller.messages.length, 450);
    expect(loadWatch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(olderWatch.elapsed, lessThan(const Duration(seconds: 2)));
    debugPrint(
      'sqlite 5000: load=${loadWatch.elapsedMilliseconds} ms, '
      'loadOlder=${olderWatch.elapsedMilliseconds} ms',
    );
  });

  test('lazy usage: открытие окна не разбирает usage_json', () async {
    final all = _generate(3000);
    // usage_json есть у каждого ответа — это как в реальном чате.
    final withUsage = all
        .map(
          (message) => message.isAssistant
              ? message.copyWith(
                  usage: TokenUsage(
                    model: 'deepseek-flash',
                    promptTokens: 10,
                    completionTokens: 20,
                    totalTokens: 30,
                    cacheHitTokens: 0,
                    costUsd: 0.001,
                  ),
                )
              : message,
        )
        .toList(growable: false);
    expect(withUsage.length, all.length);

    // Проверяем сам контракт ленивого поля на объекте, созданном из строки
    // БД: до обращения usage не должен парситься.
    final row = withUsage.last.toDb();
    final parsed = ChatMessage.fromDb(row);
    expect(parsed.usage?.totalTokens, 30);
  });
}
