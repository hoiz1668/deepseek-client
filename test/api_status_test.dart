import 'dart:async';

import 'package:ownkey/core/api/api_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 1, 1, 12);
  });

  ApiStatusController build({
    required http.Client Function() clientFactory,
    bool connected = true,
  }) {
    return ApiStatusController(
      clientFactory: clientFactory,
      hasNetwork: () async => connected,
      clock: () => now,
    );
  }

  test('быстрый ответ 200 — зелёный статус', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async {
        now = now.add(const Duration(milliseconds: 800));
        return http.Response('{}', 200);
      }),
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test', force: true);

    expect(controller.snapshot.health, ApiHealth.online);
    expect(controller.snapshot.reason, ApiStatusReason.healthy);
    expect(controller.snapshot.latency, const Duration(milliseconds: 800));
  });

  test('медленный ответ 200 — жёлтый статус', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async {
        now = now.add(const Duration(seconds: 6));
        return http.Response('{}', 200);
      }),
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test', force: true);

    expect(controller.snapshot.health, ApiHealth.degraded);
    expect(controller.snapshot.reason, ApiStatusReason.slowResponse);
  });

  test('429 и 503 — жёлтый статус', () async {
    for (final code in [429, 503]) {
      final controller = build(
        clientFactory: () => MockClient((_) async => http.Response('', code)),
      );
      addTearDown(controller.dispose);

      await controller.probe(apiKey: 'sk-test', force: true);

      expect(controller.snapshot.health, ApiHealth.degraded, reason: '$code');
    }
  });

  test('500 — красный статус', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('', 500)),
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test', force: true);

    expect(controller.snapshot.health, ApiHealth.offline);
    expect(controller.snapshot.reason, ApiStatusReason.serverError);
  });

  test('401 — красный статус с недействительным ключом', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('', 401)),
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test', force: true);

    expect(controller.snapshot.health, ApiHealth.offline);
    expect(controller.snapshot.reason, ApiStatusReason.invalidKey);
  });

  test('нет сети — серый статус и запрос не уходит', () async {
    var requests = 0;
    final controller = build(
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
      connected: false,
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test', force: true);

    expect(requests, 0);
    expect(controller.snapshot.health, ApiHealth.noNetwork);
    expect(controller.snapshot.reason, ApiStatusReason.noInternet);
  });

  test('повторный probe не чаще 30 секунд', () async {
    var requests = 0;
    final controller = build(
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(controller.dispose);

    await controller.probe(apiKey: 'sk-test');
    await controller.probe(apiKey: 'sk-test');
    expect(requests, 1);

    now = now.add(const Duration(seconds: 31));
    await controller.probe(apiKey: 'sk-test');
    expect(requests, 2);
  });

  test('пассивный TTFT обновляет статус', () {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(controller.dispose);

    controller.beginRequest();
    now = now.add(const Duration(seconds: 2));
    controller.firstToken();
    expect(controller.snapshot.health, ApiHealth.online);

    controller.beginRequest();
    now = now.add(const Duration(seconds: 6));
    controller.firstToken();
    expect(controller.snapshot.health, ApiHealth.degraded);
  });

  test('ошибка сети с подключением к интернету — красный статус', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(controller.dispose);

    controller.requestFailed(isNetwork: true);
    await Future<void>.delayed(
      ApiStatusController.failureConfirmationDelay +
          const Duration(milliseconds: 100),
    );

    expect(controller.snapshot.health, ApiHealth.offline);
    expect(controller.snapshot.reason, ApiStatusReason.connectionLost);
  });

  test('ошибка сети без интернета — серый статус', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
      connected: false,
    );
    addTearDown(controller.dispose);

    controller.requestFailed(isNetwork: true);
    await Future<void>.delayed(
      ApiStatusController.failureConfirmationDelay +
          const Duration(milliseconds: 100),
    );

    expect(controller.snapshot.health, ApiHealth.noNetwork);
  });

  test('4xx кроме 401/402/403/429 — API жив, индикатор зелёный', () async {
    for (final code in [400, 404, 413, 422]) {
      final controller = build(
        clientFactory: () => MockClient(
          (_) async => http.Response('', code),
        ),
      );
      addTearDown(controller.dispose);

      await controller.probe(apiKey: 'sk-test', force: true);

      expect(controller.snapshot.health, ApiHealth.online, reason: '$code');
    }
  });

  test('ошибка запроса 400 не красит индикатор', () async {
    final controller = build(
      clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(controller.dispose);

    controller.requestFailed(statusCode: 400);
    await Future<void>.delayed(
      ApiStatusController.failureConfirmationDelay +
          const Duration(milliseconds: 100),
    );

    expect(controller.snapshot.health, ApiHealth.online);
  });

  test('один таймаут probe не краснеет, второй — краснеет', () async {
    var calls = 0;
    final controller = ApiStatusController(
      clientFactory: () => MockClient((_) async {
        calls++;
        throw TimeoutException('probe timeout');
      }),
      hasNetwork: () async => true,
      clock: () => now,
      transientRetryDelay: const Duration(milliseconds: 40),
    );
    addTearDown(controller.dispose);
    // Ключ нужен, иначе автоматическая перепроверка не отправит запрос.
    controller.start(apiKey: 'sk-test');

    await controller.probe(apiKey: 'sk-test', force: true);
    expect(controller.snapshot.health, ApiHealth.unknown);
    expect(calls, 1);

    // Перепроверка запускается сама через transientRetryDelay.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(calls, 2);
    expect(controller.snapshot.health, ApiHealth.offline);
  });

  test('успешный запрос отменяет отложенную ошибку статуса', () async {
    final controller = ApiStatusController(
      clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
      hasNetwork: () async {
        // Медленная проверка сети: именно в этом окне раньше проскакивала
        // запоздавшая ошибка и красила индикатор после успеха.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return true;
      },
      clock: () => now,
    );
    addTearDown(controller.dispose);

    controller.requestFailed(isNetwork: true);
    await Future<void>.delayed(
      ApiStatusController.failureConfirmationDelay +
          const Duration(milliseconds: 50),
    );

    controller.beginRequest();
    controller.firstToken();

    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(controller.snapshot.health, ApiHealth.online);
  });
}
