import 'package:flutter/services.dart';

/// Платформенный мост к foreground-сервису и системным уведомлениям.
abstract class BackgroundNotifications {
  Future<void> init();

  Future<void> startForeground({
    required String title,
    required String text,
    String? conversationId,
    String? kind,
  });

  Future<void> stopForeground();

  Future<void> showResult({
    required int resultId,
    required String conversationId,
    required String title,
    required String body,
    required bool notify,
  });

  Future<void> cancelResult(int resultId);

  Future<bool> hasNotificationPermission();

  Future<void> requestNotificationPermission();

  Future<String?> takePendingConversationId();

  set onNotificationTap(void Function(String conversationId)? handler);
}

class MethodChannelBackgroundNotifications implements BackgroundNotifications {
  MethodChannelBackgroundNotifications({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('io.github.hoiz1668.ownkey/background') {
    _channel.setMethodCallHandler(_handleCall);
  }

  final MethodChannel _channel;
  void Function(String conversationId)? _onTap;

  @override
  set onNotificationTap(void Function(String conversationId)? handler) {
    _onTap = handler;
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    if (call.method == 'onNotificationTap') {
      final args = call.arguments;
      final id = args is Map ? args['conversationId'] as String? : null;
      if (id != null && id.isNotEmpty) _onTap?.call(id);
    }
    return null;
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (_) {
      // На платформах без нативного моста (тесты/desktop) просто тихо
      // пропускаем: чат продолжает работать без уведомлений.
      return null;
    }
  }

  @override
  Future<void> init() async {}

  @override
  Future<void> startForeground({
    required String title,
    required String text,
    String? conversationId,
    String? kind,
  }) async {
    await _invoke<bool>('startForeground', {
      'title': title,
      'text': text,
      'conversationId': conversationId,
      'kind': kind,
    });
  }

  @override
  Future<void> stopForeground() async {
    await _invoke<bool>('stopForeground');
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
    await _invoke<bool>('showResult', {
      'resultId': resultId,
      'conversationId': conversationId,
      'title': title,
      'body': body,
      'notify': true,
    });
  }

  @override
  Future<void> cancelResult(int resultId) async {
    await _invoke<bool>('cancelResult', {'resultId': resultId});
  }

  @override
  Future<bool> hasNotificationPermission() async {
    final result = await _invoke<bool>('hasNotificationPermission');
    return result ?? true;
  }

  @override
  Future<void> requestNotificationPermission() async {
    await _invoke<bool>('requestNotificationPermission');
  }

  @override
  Future<String?> takePendingConversationId() async {
    return _invoke<String>('getPendingConversationId');
  }
}
