import 'package:deepchat/core/api/api_status.dart';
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
}
