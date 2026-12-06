import 'dart:convert';
import 'dart:io';

import 'package:ownkey/core/update/github_roots.dart';
import 'package:ownkey/core/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
