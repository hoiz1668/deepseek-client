import 'package:deepchat/core/billing/billing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Оценка стоимости', () {
    test('off-peak: половина пикового тарифа', () {
      // Суббота — всегда off-peak.
      final at = DateTime.utc(2026, 12, 5, 12);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 1000000,
        cacheHitTokens: 0,
        cacheMissTokens: 1000000,
        model: 'deepseek-flash',
        at: at,
      );
      // 0.30 (вход) + 1.20 (выход), всё вдвое дешевле.
      expect(cost, closeTo(0.75, 1e-9));
    });

    test('пиковые часы: полный тариф', () {
      // Пятница, 02:00 UTC — пик.
      final at = DateTime.utc(2026, 12, 4, 2);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 1000000,
        cacheHitTokens: 0,
        cacheMissTokens: 1000000,
        model: 'deepseek-flash',
        at: at,
      );
      expect(cost, closeTo(1.50, 1e-9));
    });

    test('кэш входа считается дешевле', () {
      final at = DateTime.utc(2026, 12, 5, 12);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 0,
        cacheHitTokens: 1000000,
        cacheMissTokens: 0,
        model: 'deepseek-flash',
        at: at,
      );
      expect(cost, closeTo(0.003, 1e-9));
    });

    test('при наличии только cache hit остаток входа идёт как cache miss', () {
      final at = DateTime.utc(2026, 12, 5, 12);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 0,
        cacheHitTokens: 800000,
        cacheMissTokens: 0,
        model: 'deepseek-flash',
        at: at,
      );
      // 0.8M * 0.006 + 0.2M * 0.30, off-peak (x0.5)
      expect(
        cost,
        closeTo((800000 * 0.006 + 200000 * 0.30) / 1000000 * 0.5, 1e-9),
      );
    });

    test('неполная детализация cache-miss не занижает стоимость', () {
      final at = DateTime.utc(2026, 12, 5, 12);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 0,
        cacheHitTokens: 800000,
        cacheMissTokens: 100000,
        model: 'deepseek-flash',
        at: at,
      );
      expect(
        cost,
        closeTo((800000 * 0.006 + 200000 * 0.30) / 1000000 * 0.5, 1e-9),
      );
    });

    test('китайский праздник считается off-peak даже в будний пик', () {
      // 17 февраля 2026 — Spring Festival, вторник, 02:00 UTC.
      final at = DateTime.utc(2026, 2, 17, 2);
      final cost = estimateCostUsd(
        promptTokens: 1000000,
        completionTokens: 1000000,
        cacheHitTokens: 0,
        cacheMissTokens: 1000000,
        model: 'deepseek-flash',
        at: at,
      );
      expect(cost, closeTo(0.75, 1e-9));
    });
  });

  group('Форматирование', () {
    test('рубли с разделителями', () {
      final text = formatCost(
        usd: 0.01,
        code: 'RUB',
        rates: const {'USD': 1, 'RUB': 100},
      );
      expect(text, contains('₽'));
      expect(text, contains('1,00'));
    });

    test('токены группируются по три цифры', () {
      expect(formatTokens(1234567), '1 234 567');
    });
  });
}
