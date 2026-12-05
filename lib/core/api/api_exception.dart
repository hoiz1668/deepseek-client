import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;

  /// Превращает ответ API в понятное человеку сообщение.
  factory ApiException.fromStatus(int statusCode, String body) {
    String? detail;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          detail = err['message'] as String;
        } else if (decoded['message'] is String) {
          detail = decoded['message'] as String;
        }
      }
    } catch (_) {
      // тело может быть не JSON — не критично
    }

    final message = switch (statusCode) {
      400 =>
        'DeepSeek отклонил запрос. Проверьте параметры и попробуйте снова.',
      401 => 'Неверный API-ключ. Проверьте ключ и попробуйте снова.',
      402 => 'Недостаточно средств на балансе DeepSeek. Пополните баланс на platform.deepseek.com.',
      403 => 'Доступ запрещён. Проверьте права ключа в аккаунте DeepSeek.',
      404 => 'Сервис DeepSeek изменился или временно недоступен. Проверьте обновления приложения.',
      413 => 'Файл слишком большой для DeepSeek. Уменьшите файл и повторите.',
      422 => 'DeepSeek не принял параметры запроса. Начните новый чат; если ошибка повторится, сообщите разработчику.',
      429 => 'Слишком много запросов. Подождите немного и повторите.',
      500 => 'Ошибка на стороне DeepSeek. Попробуйте ещё раз.',
      503 => 'Сервер DeepSeek перегружен. Попробуйте позже.',
      _ => 'Ошибка DeepSeek (код $statusCode). Попробуйте ещё раз.',
    };

    if (kDebugMode && detail != null && detail.isNotEmpty) {
      debugPrint('DeepSeek API $statusCode: $detail');
    }

    return ApiException(message, statusCode: statusCode);
  }
}

/// Проверка ключа при онбординге.
Future<void> validateApiKey(String apiKey, {http.Client? client}) async {
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .get(
          Uri.parse('https://api.deepseek.com/models'),
          headers: {'Authorization': 'Bearer $apiKey'},
        )
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw ApiException.fromStatus(response.statusCode, response.body);
    }
  } finally {
    if (client == null) httpClient.close();
  }
}
