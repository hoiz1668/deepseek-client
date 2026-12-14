import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ownkey/core/update/github_roots.dart';
import 'package:ownkey/core/update/update_controller.dart';
import 'package:ownkey/core/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUpdateService extends UpdateService {
  _FakeUpdateService(this.results);

  final List<UpdateCheckResult> results;
  final List<bool> forceFlags = [];

  @override
  Future<UpdateCheckResult> checkForUpdate({bool force = false}) async {
    forceFlags.add(force);
    if (results.isEmpty) return const UpdateCheckResult();
    return results.length == 1 ? results.first : results.removeAt(0);
  }
}

AppUpdate _update(String version) => AppUpdate(
  version: version,
  tag: 'v$version',
  notes: 'notes',
  apkUrl:
      'https://github.com/hoiz1668/deepseek-client/releases/download/v$version/ownkey.apk',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UpdateController', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'тихая проверка выставляет доступное обновление без диалога',
      () async {
        final service = _FakeUpdateService([
          UpdateCheckResult(update: _update('3.2.0')),
        ]);
        final controller = await UpdateController.load(service);

        await controller.checkSilently();

        expect(controller.available?.version, '3.2.0');
        expect(controller.hasUpdate, isTrue);
        expect(controller.lastError, isNull);
        expect(service.forceFlags, [false]);
      },
    );

    test('ошибка тихой проверки не роняет контроллер', () async {
      final service = _FakeUpdateService([
        const UpdateCheckResult(error: 'offline'),
      ]);
      final controller = await UpdateController.load(service);

      await controller.checkSilently();

      expect(controller.available, isNull);
      expect(controller.lastError, 'offline');
      expect(controller.checking, isFalse);
    });

    test('отклонённая версия скрывается и запоминается', () async {
      final service = _FakeUpdateService([
        UpdateCheckResult(update: _update('3.2.0')),
        UpdateCheckResult(update: _update('3.2.0')),
      ]);
      final controller = await UpdateController.load(service);
      await controller.checkSilently();
      await controller.dismiss('3.2.0');
      expect(controller.available, isNull);

      final reloaded = await UpdateController.load(service);
      await reloaded.checkSilently();
      expect(reloaded.available, isNull);
    });

    test('ручная проверка форсирует запрос и возвращает результат', () async {
      final service = _FakeUpdateService([
        UpdateCheckResult(update: _update('3.3.0')),
      ]);
      final controller = await UpdateController.load(service);

      final result = await controller.checkManually();

      expect(result.update?.version, '3.3.0');
      expect(controller.available?.version, '3.3.0');
      expect(service.forceFlags, [true]);
    });
  });
  group('Сравнение версий для обновлений', () {
    test('новая версия определяется', () {
      expect(UpdateService.isNewer(latest: 'v1.0.1', current: '1.0.0'), isTrue);
      expect(UpdateService.isNewer(latest: '1.2.0', current: '1.1.9'), isTrue);
      expect(UpdateService.isNewer(latest: '2.0', current: '1.9.9'), isTrue);
    });

    test('та же версия и старые релизы не считаются обновлением', () {
      expect(
        UpdateService.isNewer(latest: 'v1.0.0', current: '1.0.0'),
        isFalse,
      );
      expect(UpdateService.isNewer(latest: '0.9.9', current: '1.0.0'), isFalse);
    });

    test('мусорный тег игнорируется', () {
      expect(
        UpdateService.isNewer(latest: 'nightly', current: '1.0.0'),
        isFalse,
      );
      expect(UpdateService.isNewer(latest: '', current: '1.0.0'), isFalse);
    });
  });

  group('Проверка digest APK', () {
    test('совпадающий sha256 принимается, другой — отклоняется', () async {
      final dir = await Directory.systemTemp.createTemp('ownkey-digest-test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/update.apk');
      final bytes = utf8.encode('fake apk bytes');
      await file.writeAsBytes(bytes);
      final digest = 'sha256:${sha256.convert(bytes)}';
      expect(await UpdateService.fileMatchesDigest(file, digest), isTrue);
      expect(
        await UpdateService.fileMatchesDigest(
          file,
          'sha256:${List.filled(64, '0').join()}',
        ),
        isFalse,
      );
      expect(await UpdateService.fileMatchesDigest(file, null), isTrue);
      expect(await UpdateService.fileMatchesDigest(file, 'md5:abc'), isFalse);
    });
  });

  group('Адреса обновлений', () {
    test('разрешены только HTTPS-хосты GitHub', () {
      expect(
        UpdateService.isTrustedApkUrl(
          'https://github.com/hoiz1668/deepseek-client/releases/download/v1/ownkey.apk',
        ),
        isTrue,
      );
      expect(
        UpdateService.isTrustedApkUrl(
          'https://objects.githubusercontent.com/file.apk',
        ),
        isTrue,
      );
      expect(
        UpdateService.isTrustedApkUrl('http://github.com/file.apk'),
        isFalse,
      );
      expect(
        UpdateService.isTrustedApkUrl('https://evil.example/file.apk'),
        isFalse,
      );
      expect(
        UpdateService.isTrustedApkUrl(
          'https://github.com.evil.example/file.apk',
        ),
        isFalse,
      );
      expect(
        UpdateService.isTrustedApkUrl(
          'https://github.com/other/repo/releases/download/v1/file.apk',
        ),
        isFalse,
      );
    });
  });

  group('Корневые сертификаты GitHub', () {
    test('ISRG Root X1 разбирается и добавляется в контекст', () {
      final context = SecurityContext(withTrustedRoots: true);
      expect(
        () => context.setTrustedCertificatesBytes(utf8.encode(isrgRootX1Pem)),
        returnsNormally,
      );
    });
  });
}
