import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Источники курсов валют. Порядок важен: при сбое первого пробуем
/// следующий. Это зеркала разных провайдеров, поэтому блокировка одного
/// домена не оставляет приложение без курса.
enum FxParser { erApi, currencyApi, cbr }

class FxProvider {
  const FxProvider(this.name, this.url, this.parser);

  final String name;
  final String url;
  final FxParser parser;
}

const List<FxProvider> kFxProviders = [
  FxProvider(
    'open.er-api.com',
    'https://open.er-api.com/v6/latest/USD',
    FxParser.erApi,
  ),
  FxProvider(
    'currency-api · Cloudflare',
    'https://latest.currency-api.pages.dev/v1/currencies/usd.json',
    FxParser.currencyApi,
  ),
  FxProvider(
    'currency-api · jsDelivr',
    'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json',
    FxParser.currencyApi,
  ),
  FxProvider(
    'Банк России',
    'https://www.cbr-xml-daily.ru/daily_json.js',
    FxParser.cbr,
  ),
];

class FxRates {
  const FxRates(this.rates, this.source);

  /// Курсы относительно USD: `{'USD': 1.0, 'RUB': 95.0, ...}`.
  final Map<String, double> rates;

  /// Понятное имя источника, например `open.er-api.com`.
  final String source;
}

const List<String> _trackedCodes = ['RUB', 'CNY', 'EUR'];

/// Пробует провайдеров по очереди и возвращает первый успешный результат.
Future<FxRates?> fetchFxRates({
  http.Client Function()? clientFactory,
  Duration timeout = const Duration(seconds: 10),
  List<FxProvider> providers = kFxProviders,
}) async {
  final factory = clientFactory ?? http.Client.new;
  final client = factory();
  try {
    for (final provider in providers) {
      try {
        final response = await client
            .get(Uri.parse(provider.url))
            .timeout(timeout);
        if (response.statusCode != 200) continue;
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) continue;
        final rates = switch (provider.parser) {
          FxParser.erApi => parseErApiRates(decoded),
          FxParser.currencyApi => parseCurrencyApiRates(decoded),
          FxParser.cbr => parseCbrRates(decoded),
        };
        if (rates != null) return FxRates(rates, provider.name);
      } catch (_) {
        // Сеть/JSON/таймаут — просто пробуем следующее зеркало.
      }
    }
    return null;
  } finally {
    client.close();
  }
}

/// `open.er-api.com/v6/latest/USD` → `{"rates": {"RUB": 95, ...}}`.
Map<String, double>? parseErApiRates(Map<String, dynamic> json) {
  final raw = json['rates'];
  if (raw is! Map) return null;
  return _pickRates((code) => raw[code]);
}

/// `currency-api` → `{"usd": {"rub": 95, "cny": 7.1, ...}}`.
Map<String, double>? parseCurrencyApiRates(Map<String, dynamic> json) {
  final raw = json['usd'];
  if (raw is! Map) return null;
  return _pickRates((code) => raw[code.toLowerCase()]);
}

/// `cbr-xml-daily.ru` отдаёт стоимость валюты в рублях за номинал.
/// Пересчитываем всё в курсы относительно USD.
Map<String, double>? parseCbrRates(Map<String, dynamic> json) {
  final raw = json['Valute'];
  if (raw is! Map) return null;

  double? rubPerUnit(String code) {
    final entry = raw[code];
    if (entry is! Map) return null;
    final value = entry['Value'];
    final nominal = entry['Nominal'];
    if (value is! num || nominal is! num || nominal == 0) return null;
    return value.toDouble() / nominal.toDouble();
  }

  final usdRub = rubPerUnit('USD');
  if (usdRub == null || usdRub <= 0) return null;

  final rates = <String, double>{'USD': 1.0, 'RUB': usdRub};
  for (final code in ['EUR', 'CNY']) {
    final rub = rubPerUnit(code);
    if (rub == null || rub <= 0) return null;
    // Курс «сколько единиц валюты за 1 USD».
    rates[code] = usdRub / rub;
  }
  return rates;
}

Map<String, double>? _pickRates(num? Function(String code) get) {
  final rates = <String, double>{'USD': 1.0};
  for (final code in _trackedCodes) {
    final raw = get(code);
    if (raw is! num || raw <= 0 || !raw.isFinite) return null;
    rates[code] = raw.toDouble();
  }
  return rates;
}
