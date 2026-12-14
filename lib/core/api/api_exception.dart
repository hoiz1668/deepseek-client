import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_strings.dart';
import 'chat_provider.dart';
import 'provider_registry.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;

  /// Превращает ответ API в понятное человеку сообщение.
  ///
  /// [providerLabel] передаётся для сторонних провайдеров, чтобы ошибки
  /// говорили о провайдере, а не о DeepSeek. Без него тексты остаются
  /// прежними для официального API.
  factory ApiException.fromStatus(
    int statusCode,
    String body, {
    String? providerLabel,
  }) {
    String? detail;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          detail = err['message'] as String;
        } else if (err is String && err.isNotEmpty) {
          detail = err;
        } else if (decoded['message'] is String) {
          detail = decoded['message'] as String;
        }
      }
    } catch (_) {
      // тело может не быть JSON — не критично
    }

    final l10n = AppStrings.current;
    final message = switch (statusCode) {
      401 when providerLabel != null => l10n.t('error.providerUnauthorized', {
        'provider': providerLabel,
      }),
      404 when providerLabel != null => l10n.t(
        'error.providerModelUnavailable',
        {'provider': providerLabel},
      ),
      500 when providerLabel != null => l10n.t('error.providerServer', {
        'provider': providerLabel,
      }),
      503 when providerLabel != null => l10n.t('error.providerUnavailable', {
        'provider': providerLabel,
      }),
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
      debugPrint('Chat API $statusCode: $detail');
    }

    return ApiException(message, statusCode: statusCode);
  }
}

String? _providerLabel(ChatProvider provider) =>
    provider.id == ProviderRegistry.officialId ? null : provider.label;

/// Проверка ключа при онбординге и в настройках провайдеров.
///
/// Для большинства провайдеров это `GET /models`. Если профиль помечен
/// `ProviderValidation.chat` (у шлюза нет `/models`), отправляется короткий
/// пробный запрос с `max_tokens: 1`.
Future<void> validateApiKey(
  String apiKey, {
  http.Client? client,
  ChatProvider? provider,
}) async {
  final active = provider ?? ProviderRegistry.deepSeek;
  final httpClient = client ?? http.Client();
  final label = _providerLabel(active);
  try {
    if (active.validation == ProviderValidation.chat) {
      final response = await httpClient
          .post(
            active.chatUri(),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              ...active.authHeaders(apiKey),
            },
            body: jsonEncode({
              'model': active.resolveModel('deepseek-flash'),
              'messages': [
                {'role': 'user', 'content': 'ping'},
              ],
              'max_tokens': 1,
              'stream': false,
              if (active.capabilities.thinkingObject)
                'thinking': {'type': 'disabled'},
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException.fromStatus(
          response.statusCode,
          response.body,
          providerLabel: label,
        );
      }
      return;
    }

    final response = await httpClient
        .get(
          active.modelsUri(),
          headers: {
            'Accept': 'application/json',
            ...active.authHeaders(apiKey),
          },
        )
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw ApiException.fromStatus(
        response.statusCode,
        response.body,
        providerLabel: label,
      );
    }
  } finally {
    if (client == null) httpClient.close();
  }
}
