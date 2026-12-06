import 'dart:convert';

import 'package:deepchat/core/storage/fx_rates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _FakeClient extends http.BaseClient {
  _FakeClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

http.StreamedResponse _json(Map<String, dynamic> body) {
  return http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
    200,
  );
}

void main() {
  group('парсеры курсов', () {
    test('open.er-api.com', () {
      final rates = parseErApiRates({
        'result': 'success',
        'rates': {'USD': 1.0, 'RUB': 95.5, 'CNY': 7.12, 'EUR': 0.92},
      });

      expect(rates, isNotNull);
      expect(rates!['RUB'], 95.5);
      expect(rates['USD'], 1.0);
    });

    test('currency-api (нижний регистр ключей)', () {
      final rates = parseCurrencyApiRates({
        'date': '2026-12-06',
        'usd': {'usd': 1, 'rub': 94.2, 'cny': 7.05, 'eur': 0.9},
      });

      expect(rates, isNotNull);
      expect(rates!['RUB'], 94.2);
      expect(rates['EUR'], 0.9);
    });

    test('Банк России пересчитывается в USD-базу', () {
      final rates = parseCbrRates({
        'Valute': {
          'USD': {'Nominal': 1, 'Value': 80.0},
          'EUR': {'Nominal': 1, 'Value': 88.0},
          'CNY': {'Nominal': 10, 'Value': 110.0},
        },
      });

      expect(rates, isNotNull);
      expect(rates!['USD'], 1.0);
      expect(rates['RUB'], 80.0);
      expect(rates['EUR'], closeTo(80 / 88, 0.0001));
      expect(rates['CNY'], closeTo(80 / 11, 0.0001));
    });

    test('неполные данные отбрасываются', () {
      expect(
        parseErApiRates({
          'rates': {'USD': 1},
        }),
        isNull,
      );
      expect(parseCurrencyApiRates({'usd': 'oops'}), isNull);
      expect(parseCbrRates({'Valute': {}}), isNull);
    });
  });

  group('fetchFxRates', () {
    test('переходит на следующее зеркало после ошибки', () async {
      var calls = 0;
      final result = await fetchFxRates(
        providers: const [
          FxProvider('broken', 'https://broken.test/rates', FxParser.erApi),
          FxProvider('mirror', 'https://mirror.test/rates', FxParser.erApi),
        ],
        clientFactory: () => _FakeClient((request) async {
          calls++;
          if (request.url.host == 'broken.test') {
            return http.StreamedResponse(const Stream.empty(), 503);
          }
          return _json({
            'rates': {'USD': 1, 'RUB': 91, 'CNY': 7, 'EUR': 0.9},
          });
        }),
      );

      expect(calls, 2);
      expect(result, isNotNull);
      expect(result!.source, 'mirror');
      expect(result.rates['RUB'], 91);
    });

    test('возвращает null, если все зеркала недоступны', () async {
      final result = await fetchFxRates(
        providers: const [
          FxProvider('broken', 'https://broken.test/rates', FxParser.erApi),
        ],
        clientFactory: () =>
            _FakeClient((_) async => throw http.ClientException('no network')),
      );

      expect(result, isNull);
    });
  });
}
