import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_strings.dart';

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

    final l10n = AppStrings.current;
    final message = switch (statusCode) {
      400 => l10n.t('error.badRequest'),
      401 => l10n.t('error.unauthorized'),
      402 => l10n.t('error.payment'),
      403 => l10n.t('error.forbidden'),
      404 => l10n.t('error.notFound'),
      413 => l10n.t('error.tooLarge'),
      422 => l10n.t('error.unprocessable'),
      429 => l10n.t('error.rateLimit'),
      500 => l10n.t('error.server'),
      503 => l10n.t('error.unavailable'),
      _ => l10n.t('error.unknown', {'code': statusCode}),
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
