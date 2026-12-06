import 'dart:math' as math;

import '../../l10n/app_strings.dart';

/// Тарифы DeepSeek в долларах за 1M токенов в часы пик.
/// В остальное время цена вдвое ниже (off-peak).
class ModelPrice {
  const ModelPrice({
    required this.cacheHit,
    required this.cacheMiss,
    required this.output,
  });

  final double cacheHit;
  final double cacheMiss;
  final double output;
}

/// Версия тарифной таблицы. Меняйте вместе с [kModelPrices], чтобы в
/// будущем можно было показывать пользователю, по какой версии считалась
/// оценка, и не смешивать несопоставимые периоды.
const String kPricingVersion = '2026-12-05';

const Map<String, ModelPrice> kModelPrices = {
  'deepseek-flash': ModelPrice(cacheHit: 0.006, cacheMiss: 0.30, output: 1.20),
  'deepseek-v4-pro': ModelPrice(cacheHit: 0.044, cacheMiss: 1.32, output: 3.96),
};

ModelPrice? priceForModel(String model) => kModelPrices[model];

bool isKnownModel(String model) => kModelPrices.containsKey(model);

/// Официальные выходные Китая на 2026 год. В эти дни DeepSeek считает
/// все часы off-peak, даже если день недели будний.
const Set<String> _offPeakHolidays2026 = {
  '2026-01-01',
  '2026-01-02',
  '2026-01-03',
  '2026-02-15',
  '2026-02-16',
  '2026-02-17',
  '2026-02-18',
  '2026-02-19',
  '2026-02-20',
  '2026-02-21',
  '2026-02-22',
  '2026-02-23',
  '2026-04-04',
  '2026-04-05',
  '2026-04-06',
  '2026-05-01',
  '2026-05-02',
  '2026-05-03',
  '2026-05-04',
  '2026-05-05',
  '2026-06-19',
  '2026-06-20',
  '2026-06-21',
  '2026-09-25',
  '2026-09-26',
  '2026-09-27',
  '2026-10-01',
  '2026-10-02',
  '2026-10-03',
  '2026-10-04',
  '2026-10-05',
  '2026-10-06',
  '2026-10-07',
};

String _dateKey(DateTime utc) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year}-${two(utc.month)}-${two(utc.day)}';
}

/// Пиковые часы по документации: 01:00–04:00 и 06:00–10:00 UTC,
/// понедельник–пятница, кроме официальных праздников Китая.
bool isPeakHour(DateTime time) {
  final utc = time.toUtc();
  if (utc.weekday > DateTime.friday) return false;
  if (_offPeakHolidays2026.contains(_dateKey(utc))) return false;
  final hour = utc.hour;
  return (hour >= 1 && hour < 4) || (hour >= 6 && hour < 10);
}

/// Оценка стоимости запроса в долларах.
double estimateCostUsd({
  required int promptTokens,
  required int completionTokens,
  required int cacheHitTokens,
  required int cacheMissTokens,
  required String model,
  required DateTime at,
}) {
  // Неизвестная модель — явный fallback на flash. Оценка всё равно
  // помечается как приблизительная в UI, но не притворяемся, что знаем
  // тариф произвольной модели.
  final price = priceForModel(model) ?? kModelPrices['deepseek-flash']!;
  final factor = isPeakHour(at) ? 1.0 : 0.5;

  final input = promptTokens < 0 ? 0 : promptTokens;
  var hit = cacheHitTokens < 0 ? 0 : cacheHitTokens;
  if (hit > input) hit = input;

  // API декларирует prompt_tokens = cache_hit + cache_miss, но совместимые
  // прокси иногда отдают только часть детализации. Считаем весь вход ровно
  // один раз: остаток после cache-hit тарифицируется как cache-miss.
  final explicitMiss = cacheMissTokens < 0 ? 0 : cacheMissTokens;
  final miss = input > hit ? input - hit : explicitMiss;

  final completion = completionTokens < 0 ? 0 : completionTokens;

  return (hit * price.cacheHit +
          miss * price.cacheMiss +
          completion * price.output) /
      1000000 *
      factor;
}

class CurrencyInfo {
  const CurrencyInfo(this.code, this.symbol);

  final String code;
  final String symbol;
}

const List<CurrencyInfo> kCurrencies = [
  CurrencyInfo('RUB', '₽'),
  CurrencyInfo('USD', '\$'),
  CurrencyInfo('CNY', '¥'),
  CurrencyInfo('EUR', '€'),
];

/// Запасные курсы на случай, если сеть недоступна.
const Map<String, double> kFallbackRates = {
  'USD': 1.0,
  'RUB': 95.0,
  'CNY': 7.1,
  'EUR': 0.92,
};

double rateFor(String code, Map<String, double> rates) =>
    rates[code] ?? kFallbackRates[code] ?? 1.0;

String symbolFor(String code) {
  for (final currency in kCurrencies) {
    if (currency.code == code) return currency.symbol;
  }
  return code;
}

String formatNumber(double value, int decimals) {
  final english = AppStrings.current.locale.languageCode == 'en';
  final fixed = value.abs().toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final integer = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < integer.length; i++) {
    if (i > 0 && (integer.length - i) % 3 == 0) {
      buffer.write(english ? ',' : ' ');
    }
    buffer.write(integer[i]);
  }
  final grouped = buffer.toString();
  final sign = value < 0 ? '−' : '';
  final decimal = english ? '.' : ',';
  return parts.length == 1
      ? '$sign$grouped'
      : '$sign$grouped$decimal${parts[1]}';
}

/// «1 234,56 ₽» — стоимость в валюте пользователя.
String formatCost({
  required double usd,
  required String code,
  required Map<String, double> rates,
}) {
  final value = usd * rateFor(code, rates);
  if (value == 0) return '0 ${symbolFor(code)}';
  if (value >= 100) return '${formatNumber(value, 1)} ${symbolFor(code)}';
  if (value >= 1) return '${formatNumber(value, 2)} ${symbolFor(code)}';
  if (value >= 0.01) return '${formatNumber(value, 4)} ${symbolFor(code)}';
  final rounded = math.max(value, 0.00001);
  return '${formatNumber(rounded, 5)} ${symbolFor(code)}';
}

String formatTokens(int tokens) => formatNumber(tokens.toDouble(), 0);
