import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/background/background_run_coordinator.dart';
import 'package:ownkey/core/background/notifications.dart';
import 'package:ownkey/l10n/app_strings.dart';

class _FakeNotifications implements BackgroundNotifications {
  final List<String> calls = [];
  final List<Map<String, Object?>> results = [];
  String? pendingId;
  bool permission = true;
  void Function(String conversationId)? _onTap;

  @override
  set onNotificationTap(void Function(String conversationId)? handler) {
    _onTap = handler;
  }

  void simulateTap(String id) => _onTap?.call(id);

  @override
  Future<void> init() async {}

  @override
  Future<void> startForeground({
    required String title,
    required String text,
    String? conversationId,
    String? kind,
  }) async {
    calls.add('start:$conversationId:$text');
  }

  @override
  Future<void> stopForeground() async {
    calls.add('stop');
  }

  @override
  Future<void> showResult({
    required int resultId,
    required String conversationId,
    required String title,
    required String body,
    required bool notify,
  }) async {
    if (!notify) return;
    results.add({
      'resultId': resultId,
      'conversationId': conversationId,
      'title': title,
      'body': body,
    });
  }

  @override
  Future<void> cancelResult(int resultId) async {
    calls.add('cancelResult:$resultId');
  }

  @override
  Future<bool> hasNotificationPermission() async => permission;

  @override
  Future<void> requestNotificationPermission() async {
    calls.add('requestPermission');
  }

  @override
  Future<String?> takePendingConversationId() async {
    final id = pendingId;
    pendingId = null;
    return id;
  }
}

void main() {
  test(
    'begin/complete: сервис стартует один раз, дубль retry игнорируется',
    () async {
      final notifications = _FakeNotifications();
      final coordinator = BackgroundRunCoordinator(
        notifications: notifications,
      );
      coordinator.appInForeground = true;

      await coordinator.begin(conversationId: 'c1', title: 'Чат');
      await coordinator.begin(conversationId: 'c1', title: 'Чат');
      expect(
        notifications.calls.where((c) => c.startsWith('start:c1')).length,
        1,
      );

      await coordinator.complete(
        conversationId: 'c1',
        title: 'Чат',
        preview: 'Готово',
      );
      await coordinator.complete(
        conversationId: 'c1',
        title: 'Чат',
        preview: 'Готово',
      );
      expect(notifications.calls.where((c) => c == 'stop').length, 1);
      expect(notifications.results, isEmpty);
    },
  );

  test('в фоне приходит уведомление о готовом ответе', () async {
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.appInForeground = false;

    await coordinator.begin(conversationId: 'c1', title: 'Чат');
    await coordinator.complete(
      conversationId: 'c1',
      title: 'Чат',
      preview: '**Готовый** ответ',
    );

    expect(notifications.results, hasLength(1));
    expect(notifications.results.single['conversationId'], 'c1');
    expect(notifications.results.single['title'], 'Ответ готов');
    expect(notifications.results.single['body'], 'Готовый ответ');
  });

  test('ошибка в фоне даёт уведомление об ошибке', () async {
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.appInForeground = false;

    await coordinator.begin(conversationId: 'c1', title: 'Чат');
    await coordinator.fail(
      conversationId: 'c1',
      title: 'Чат',
      error: 'Нет сети',
    );

    expect(notifications.results.single['title'], 'Не удалось получить ответ');
    expect(notifications.results.single['body'], 'Нет сети');
  });

  test('notifyOnComplete=false подавляет уведомление о результате', () async {
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.configure(backgroundWork: true, notifyOnComplete: false);
    coordinator.appInForeground = false;

    await coordinator.begin(conversationId: 'c1', title: 'Чат');
    await coordinator.complete(
      conversationId: 'c1',
      title: 'Чат',
      preview: 'ok',
    );

    expect(notifications.results, isEmpty);
  });

  test('backgroundWork=false не запускает foreground-сервис', () async {
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.configure(backgroundWork: false, notifyOnComplete: true);

    await coordinator.begin(conversationId: 'c1', title: 'Чат');
    expect(notifications.calls, isEmpty);
  });

  test('cancel останавливает сервис без уведомления', () async {
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.appInForeground = false;

    await coordinator.begin(conversationId: 'c1', title: 'Чат');
    await coordinator.cancel(conversationId: 'c1');

    expect(notifications.calls.last, 'stop');
    expect(notifications.results, isEmpty);
  });

  test(
    'тап по уведомлению и холодный старт выставляют pendingConversationId',
    () async {
      final notifications = _FakeNotifications()..pendingId = 'cold-chat';
      final coordinator = BackgroundRunCoordinator(
        notifications: notifications,
      );
      await coordinator.init();
      expect(coordinator.pendingConversationId.value, 'cold-chat');

      notifications.simulateTap('tap-chat');
      expect(coordinator.pendingConversationId.value, 'tap-chat');
    },
  );

  test('workspace получает свои заголовки уведомлений', () async {
    AppStrings.current = const AppStrings(Locale('ru'));
    final notifications = _FakeNotifications();
    final coordinator = BackgroundRunCoordinator(notifications: notifications);
    coordinator.appInForeground = false;

    await coordinator.begin(
      conversationId: 'workspace:main.py',
      title: 'main.py',
      kind: BackgroundRunKind.workspace,
    );
    await coordinator.complete(
      conversationId: 'workspace:main.py',
      title: 'main.py',
    );

    expect(notifications.results.single['title'], 'Скрипт завершён');
  });
}
