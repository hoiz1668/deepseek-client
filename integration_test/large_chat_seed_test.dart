import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ownkey/app/app.dart';
import 'package:ownkey/app/app_services.dart';
import 'package:ownkey/core/models/models.dart';

const _conversationId = 'large-5000-device';

List<ChatMessage> _generate(int count) {
  final created = DateTime.utc(2026, 1, 1);
  return List<ChatMessage>.generate(count, (i) {
    return ChatMessage(
      id: 'dev$i',
      conversationId: _conversationId,
      seq: i,
      role: i.isEven ? MessageRole.user : MessageRole.assistant,
      createdAt: created.add(Duration(seconds: i)),
      content: i.isEven ? 'Вопрос $i' : 'Ответ $i',
      parentId: i == 0 ? null : 'dev${i - 1}',
    );
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('seed 5000-message chat and measure SQLCipher', (tester) async {
    final services = await AppServices.create();
    final repository = services.repository;
    // В debug-приложении могли остаться ручные тестовые чаты. Очищаем,
    // чтобы HomeScreen открыл именно большой чат.
    await repository.deleteAllConversations();

    final messages = _generate(5000);
    final last = messages.last;
    final conversation = Conversation(
      id: _conversationId,
      title: 'Large 5000 device',
      titleAuto: false,
      model: 'deepseek-flash',
      thinking: true,
      effort: 'high',
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
      currentMessageId: last.id,
    );

    final insertWatch = Stopwatch()..start();
    final inserted = await repository.importConversationIfAbsent(
      conversation,
      messages,
    );
    insertWatch.stop();

    final loadWatch = Stopwatch()..start();
    final window = await repository.allMessages(_conversationId, minSeq: 4850);
    loadWatch.stop();

    final olderWatch = Stopwatch()..start();
    final older = await repository.messagesBefore(
      _conversationId,
      4850,
      limit: 300,
    );
    olderWatch.stop();

    debugPrint(
      'DEVICE large chat: insert=${insertWatch.elapsedMilliseconds} ms, '
      'load150=${loadWatch.elapsedMilliseconds} ms, '
      'older300=${olderWatch.elapsedMilliseconds} ms',
    );

    expect(inserted, isTrue);
    expect(window.length, 150);
    expect(older.length, 300);
    expect(older.last.seq, 4849);

    // Дальше — настоящий UI на устройстве: тот же SQLCipher, тот же
    // рендер markdown и реальные жесты.
    await services.keyStore.write('sk-device-test');
    services.hasKey.value = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: const OwnkeyApp(),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final listFinder = find.byType(ListView);
    expect(listFinder, findsOneWidget);
    final list = tester.widget<ListView>(listFinder);
    final scroll = list.controller!;

    for (var i = 0; i < 4; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    final anchor = find.text('Вопрос 4850');
    expect(anchor, findsOneWidget);
    final beforeTop = tester.getTopLeft(anchor).dy;

    final uiLoadWatch = Stopwatch()..start();
    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    uiLoadWatch.stop();

    expect(
      tester.getTopLeft(anchor).dy,
      closeTo(beforeTop, 80),
      reason: 'видимое сообщение должно остаться на месте',
    );
    expect(scroll.offset, lessThan(scroll.position.maxScrollExtent));

    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    final jumpWatch = Stopwatch()..start();
    await tester.tap(find.byIcon(Icons.arrow_downward_rounded));
    // Смещение меняется синхронно в обработчике тапа, ещё до кадра.
    // Если бы работала animateTo, здесь был бы старый offset.
    final afterTap = scroll.offset;
    await tester.pump();
    jumpWatch.stop();

    expect(afterTap, lessThan(200));
    expect(scroll.offset, lessThan(200));
    debugPrint(
      'DEVICE UI: loadOlder+pump=${uiLoadWatch.elapsedMilliseconds} ms, '
      'longJumpTap=${jumpWatch.elapsedMilliseconds} ms, '
      'offsetAfterTap=$afterTap',
    );
  });
}
