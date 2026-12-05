import 'package:deepchat/core/update/update_service.dart';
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
      expect(UpdateService.isNewer(latest: 'nightly', current: '1.0.0'), isFalse);
      expect(UpdateService.isNewer(latest: '', current: '1.0.0'), isFalse);
    });
  });
}
