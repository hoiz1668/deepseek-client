import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/api/chat_provider.dart';
import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:ownkey/core/api/provider_registry.dart';
import 'package:ownkey/core/db/app_database.dart';
import 'package:ownkey/core/db/chat_repository.dart';
import 'package:ownkey/core/models/models.dart';
import 'package:ownkey/core/storage/key_store.dart';
import 'package:ownkey/core/storage/settings_controller.dart';
import 'package:ownkey/features/chat/chat_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeKeyStore implements KeyStore {
  _FakeKeyStore(this.keys);

  final Map<String, String> keys;

  @override
  Future<String?> read() async => keys['deepseek'];

  @override
  Future<String?> readProvider(String providerId) async => keys[providerId];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements DeepSeekApi {
  ChatTurnRequest? request;
  ChatProvider? provider;
  int calls = 0;

  @override
  ChatSession startChat(ChatTurnRequest request, {ChatProvider? provider}) {
    calls++;
    this.request = request;
    this.provider = provider;
    return ChatSession(
      events: Stream<ChatEvent>.fromIterable([
        const ContentDelta('готово'),
        const ChatFinished(finishReason: 'stop'),
      ]),
      stop: () async {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettings extends ChangeNotifier implements SettingsController {
  _FakeSettings({this.toolsValue = false, this.systemPromptValue = ''});

  final bool toolsValue;
  final String systemPromptValue;

  @override
  String get model => 'deepseek-flash';
  @override
  bool get thinking => true;
  @override
  String get effort => 'high';
  @override
  int get maxTokens => 8192;
  @override
  bool get tools => toolsValue;
  @override
  String get systemPrompt => systemPromptValue;
  @override
  String get currency => 'RUB';
  @override
  Map<String, double> get rates => const {};
  @override
  bool get secretMode => false;
  @override
  bool get autonomousCodeRun => false;
  @override
  bool get allowWorkspacePackages => false;
  @override
  int get agentMaxSteps => 8;
  @override
  int get agentMaxTokens => 250000;
  @override
  double get agentMaxCostUsd => 0.25;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  sqfliteFfiInit();

  late Database db;
  late ChatRepository repository;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.createSchemaForTesting(db);
    repository = ChatRepository(AppDatabase.forTesting(db));
  });

  tearDown(() async {
    await db.close();
  });

  Conversation conversation({
    String id = 'or-chat',
    String title = 'OpenRouter',
    String providerId = 'openrouter',
    bool webSearch = false,
  }) => Conversation(
    id: id,
    title: title,
    titleAuto: false,
    model: 'deepseek-flash',
    providerId: providerId,
    thinking: true,
    effort: 'high',
    webSearch: webSearch,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  test('чат OpenRouter берёт ключ OpenRouter, а не ключ DeepSeek', () async {
    final repoConversation = conversation();
    await repository.saveConversation(repoConversation);
    final api = _FakeApi();
    final settings = _FakeSettings();
    final controller = ChatController(
      repository: repository,
      api: api,
      keyStore: _FakeKeyStore({
        'deepseek': 'sk-deepseek',
        'openrouter': 'sk-or',
      }),
      settings: settings,
      conversation: repoConversation,
      providers: ProviderRegistry.fromSettings(const AppSettings()),
    );
    addTearDown(controller.dispose);
    await controller.load();

    // Веб-поиск недоступен у OpenRouter — включение игнорируется.
    await controller.setWebSearch(true);
    expect(controller.conversation.webSearch, isFalse);

    final accepted = await controller.send('привет');
    expect(accepted, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(api.calls, 1);
    expect(api.request?.apiKey, 'sk-or');
    expect(api.request?.webSearch, isFalse);
    expect(api.provider?.id, 'openrouter');
    expect(
      api.provider?.resolveModel(api.request!.model),
      'deepseek/deepseek-chat',
    );
  });

  test('веб-поиск предупреждает модель об отключённых инструментах', () async {
    final repoConversation = conversation(
      id: 'search-chat',
      title: 'Search',
      providerId: 'deepseek',
      webSearch: true,
    );
    await repository.saveConversation(repoConversation);
    final api = _FakeApi();
    final settings = _FakeSettings(toolsValue: true, systemPromptValue: '');
    final controller = ChatController(
      repository: repository,
      api: api,
      keyStore: _FakeKeyStore({'deepseek': 'sk-deepseek'}),
      settings: settings,
      conversation: repoConversation,
      providers: ProviderRegistry.fromSettings(const AppSettings()),
    );
    addTearDown(controller.dispose);
    await controller.load();

    final accepted = await controller.send('сделай проект в Workspace');
    expect(accepted, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(api.calls, 1);
    expect(api.request?.webSearch, isTrue);
    expect(api.request?.tools, isEmpty);
    final system = api.request!.messages.first;
    expect(system['role'], 'system');
    final content = system['content'] as String;
    expect(content, contains('deepseek_web_search'));
    expect(content, contains('Workspace'));
    expect(content, contains('недоступны'));
    expect(content, contains('не выдумывай'));
  });

  test('отключённая инструкция не скрывает локальные инструменты', () async {
    final repoConversation = conversation(
      id: 'tools-chat',
      title: 'Tools',
      providerId: 'deepseek',
    );
    await repository.saveConversation(repoConversation);
    final api = _FakeApi();
    final settings = _FakeSettings(toolsValue: true, systemPromptValue: '');
    final controller = ChatController(
      repository: repository,
      api: api,
      keyStore: _FakeKeyStore({'deepseek': 'sk-deepseek'}),
      settings: settings,
      conversation: repoConversation,
      providers: ProviderRegistry.fromSettings(const AppSettings()),
    );
    addTearDown(controller.dispose);
    await controller.load();

    final accepted = await controller.send('привет');
    expect(accepted, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(api.request?.webSearch, isFalse);
    expect(
      api.request?.tools.any(
        (tool) => (tool['function'] as Map?)?['name'] == 'workspace_list',
      ),
      isTrue,
    );
    final system = api.request!.messages.first;
    expect(system['role'], 'system');
    expect(system['content'] as String, contains('workspace_list'));
  });

  test('без ключа выбранного провайдера запрос не уходит', () async {
    final repoConversation = conversation();
    await repository.saveConversation(repoConversation);
    final api = _FakeApi();
    final settings = _FakeSettings();
    final controller = ChatController(
      repository: repository,
      api: api,
      keyStore: _FakeKeyStore({'deepseek': 'sk-deepseek'}),
      settings: settings,
      conversation: repoConversation,
      providers: ProviderRegistry.fromSettings(const AppSettings()),
    );
    addTearDown(controller.dispose);
    await controller.load();

    final accepted = await controller.send('привет');
    expect(accepted, isFalse);
    expect(api.calls, 0);
    expect(controller.conversationError, isNotNull);
  });
}
