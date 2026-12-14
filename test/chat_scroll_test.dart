import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/app_services.dart';
import 'package:ownkey/app/theme.dart';
import 'package:ownkey/core/api/api_status.dart';
import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:ownkey/core/db/chat_repository.dart';
import 'package:ownkey/core/export/chat_export.dart';
import 'package:ownkey/core/export/deepseek_importer.dart';
import 'package:ownkey/core/models/models.dart';
import 'package:ownkey/core/storage/key_store.dart';
import 'package:ownkey/core/storage/settings_controller.dart';
import 'package:ownkey/core/update/update_controller.dart';
import 'package:ownkey/core/update/update_service.dart';
import 'package:ownkey/core/voice/tts_service.dart';
import 'package:ownkey/core/voice/voice_service.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';
import 'package:ownkey/features/chat/chat_controller.dart';
import 'package:ownkey/features/chat/chat_screen.dart';
import 'package:ownkey/l10n/app_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _conversationId = 'scroll-chat';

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
  bool get haptics => false;

  @override
  bool get sounds => false;

  @override
  bool get secretMode => false;

  @override
  bool get autonomousCodeRun => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTts extends ChangeNotifier implements TtsService {
  @override
  bool isSpeaking(String id) => false;

  @override
  Future<void> toggle(String id, String text) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeVoice implements VoiceService {
  @override
  Future<void> stop() async {}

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

class _FakeApiStatus extends ChangeNotifier implements ApiStatusController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUpdates implements UpdateService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeExporter implements ChatExportService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImporter implements DeepSeekImporter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<
  ({ChatController controller, AppServices services, List<ChatMessage> all})
>
_pumpChat(WidgetTester tester, {int count = 400}) async {
  final all = _generate(count);
  final repository = _FakeRepository(all);
  final settings = _FakeSettings();
  final tts = _FakeTts();
  SharedPreferences.setMockInitialValues({});
  final updates = _FakeUpdates();
  final updateController = await UpdateController.load(updates);
  final services = AppServices(
    repository: repository,
    keyStore: _FakeKeyStore(),
    api: _FakeApi(),
    apiStatus: _FakeApiStatus(),
    settings: settings,
    hasKey: ValueNotifier(true),
    updates: updates,
    updateController: updateController,
    tts: tts,
    voice: _FakeVoice(),
    exporter: _FakeExporter(),
    deepSeekImporter: _FakeImporter(),
    workspace: WorkspaceService(),
  );
  final last = all.last;
  final controller = ChatController(
    repository: repository,
    api: _FakeApi(),
    keyStore: _FakeKeyStore(),
    settings: settings,
    conversation: Conversation(
      id: _conversationId,
      title: 'Scroll',
      titleAuto: false,
      model: 'deepseek-flash',
      thinking: true,
      effort: 'high',
      createdAt: last.createdAt,
      updatedAt: last.createdAt,
      currentMessageId: last.id,
    ),
  );
  await controller.load();
  addTearDown(controller.dispose);
  addTearDown(settings.dispose);
  addTearDown(tts.dispose);

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ru'),
      localizationsDelegates: const [
        AppStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppStrings.supportedLocales,
      theme: AppTheme.dark,
      builder: (context, child) {
        AppStrings.current = context.l10n;
        return child ?? const SizedBox.shrink();
      },
      home: Scaffold(
        body: ChatScreen(controller: controller, services: services),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (controller: controller, services: services, all: all);
}

Future<void> _jumpToTop(WidgetTester tester, ScrollController scroll) async {
  // maxScrollExtent у ListView.builder уточняется по мере раскладки.
  for (var i = 0; i < 3; i++) {
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('«Загрузить ещё» сохраняет видимое сообщение на месте', (
    tester,
  ) async {
    await _pumpChat(tester);
    final list = tester.widget<ListView>(find.byType(ListView));
    final scroll = list.controller!;

    // В перевёрнутом списке верх — это максимальный offset.
    await _jumpToTop(tester, scroll);

    // Верхнее сообщение загруженного окна (400 - 150 = 250).
    final anchor = find.text('Вопрос 250');
    expect(anchor, findsOneWidget);
    final beforeTop = tester.getTopLeft(anchor).dy;

    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle();

    expect(
      scroll.offset,
      lessThan(scroll.position.maxScrollExtent),
      reason: 'после подгрузки не должны показывать начало новой страницы',
    );
    expect(
      tester.getTopLeft(anchor).dy,
      closeTo(beforeTop, 80),
      reason: 'сообщение под пальцем должно остаться примерно на том же месте',
    );
  });

  testWidgets('дальний переход вниз выполняется сразу, без анимации', (
    tester,
  ) async {
    await _pumpChat(tester);
    final list = tester.widget<ListView>(find.byType(ListView));
    final scroll = list.controller!;

    // Уходим в начало большого чата.
    await _jumpToTop(tester, scroll);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_downward_rounded));
    await tester.pump();

    // После одного кадра анимация прошла бы только несколько процентов
    // пути. Требуем почти полный переход: значит, сработал jumpTo.
    expect(scroll.offset, lessThan(200));
  });
}
