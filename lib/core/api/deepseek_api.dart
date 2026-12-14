import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_strings.dart';
import '../models/models.dart';
import '../files/attachment_rules.dart';
import 'api_exception.dart';
import 'chat_provider.dart';
import 'provider_registry.dart';

sealed class ChatEvent {
  const ChatEvent();
}

class ReasoningDelta extends ChatEvent {
  const ReasoningDelta(this.text);
  final String text;
}

class ContentDelta extends ChatEvent {
  const ContentDelta(this.text);
  final String text;
}

/// Серверный tool начал шаг: поиск, открытие страницы или чтение ссылки.
class ToolStepStarted extends ChatEvent {
  const ToolStepStarted(this.call);
  final Map<String, dynamic> call;
}

/// Шаг завершён — пришли источники, страница или ошибка.
class ToolStepCompleted extends ChatEvent {
  const ToolStepCompleted(this.call);
  final Map<String, dynamic> call;
}

class ChatFinished extends ChatEvent {
  const ChatFinished({
    this.finishReason,
    this.usage,
    this.blocksJson,
    this.citationsJson,
    this.toolCalls,
  });

  final String? finishReason;
  final TokenUsage? usage;

  /// Сырые `server_tool_calls` из финального чанка.
  final String? blocksJson;

  /// Сырые `annotations` с цитатами.
  final String? citationsJson;

  /// Вызовы клиентских функций, которые запросила модель.
  final List<Map<String, dynamic>>? toolCalls;
}

class ChatFailed extends ChatEvent {
  const ChatFailed(
    this.message, {
    this.retryable = false,
    this.statusCode,
    this.isNetwork = false,
    this.isTimeout = false,
  });
  final String message;

  /// true, если сбой транспортный и запрос имеет смысл повторить:
  /// сервер не успел ничего сгенерировать.
  final bool retryable;

  /// HTTP-код, если сервер успел ответить.
  final int? statusCode;

  /// Сеть оборвалась (SocketException, ClientException и т.п.).
  final bool isNetwork;

  /// Запрос не получил ответа за отведённое время.
  final bool isTimeout;
}

class ChatTurnRequest {
  const ChatTurnRequest({
    required this.apiKey,
    required this.model,
    required this.messages,
    this.thinking = true,
    this.effort = 'high',
    this.webSearch = false,
    this.tools = const [],
    this.maxTokens = 8192,
  });

  final String apiKey;
  final String model;
  final List<Map<String, dynamic>> messages;
  final bool thinking;
  final String effort;
  final bool webSearch;

  /// Описание клиентских функций, доступных модели.
  final List<Map<String, dynamic>> tools;
  final int maxTokens;
}

class ChatSession {
  ChatSession({required this.events, required Future<void> Function() stop})
    : _stop = stop;

  final Stream<ChatEvent> events;
  final Future<void> Function() _stop;

  Future<void> stop() => _stop();
}

class DeepSeekApi {
  DeepSeekApi({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  static const String baseUrl = 'https://api.deepseek.com';

  static const ChatProvider officialProvider = ProviderRegistry.deepSeek;

  final http.Client Function() _clientFactory;
  http.Client? _client;

  http.Client _httpClient() => _client ??= _clientFactory();

  /// Закрывает общий HTTP-клиент. Вызывать при завершении работы сервиса.
  void close() {
    _client?.close();
    _client = null;
  }

  Future<void> validateKey(String apiKey, {ChatProvider? provider}) =>
      validateApiKey(apiKey, client: _httpClient(), provider: provider);

  /// Возвращает список id моделей провайдера через `GET /models`.
  Future<List<String>> fetchModels({
    required String apiKey,
    ChatProvider? provider,
  }) async {
    final active = provider ?? officialProvider;
    final response = await _httpClient()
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
        providerLabel: active.id == ProviderRegistry.officialId
            ? null
            : active.label,
      );
    }
    final decoded = jsonDecode(response.body);
    final rawList = decoded is Map
        ? (decoded['data'] ?? decoded['models'])
        : decoded;
    if (rawList is! List) return const [];
    final ids = <String>[];
    for (final item in rawList) {
      if (item is String && item.trim().isNotEmpty) {
        ids.add(item.trim());
      } else if (item is Map && item['id'] is String) {
        final id = (item['id'] as String).trim();
        if (id.isNotEmpty) ids.add(id);
      }
    }
    ids.sort();
    return ids;
  }

  /// Список моделей провайдера, содержащих `deepseek` (регистронезависимо).
  Future<List<String>> fetchDeepSeekModels({
    required String apiKey,
    ChatProvider? provider,
  }) async {
    final all = await fetchModels(apiKey: apiKey, provider: provider);
    return all
        .where((id) => id.toLowerCase().contains('deepseek'))
        .toList(growable: false);
  }

  ChatSession startChat(ChatTurnRequest request, {ChatProvider? provider}) {
    final activeProvider = provider ?? officialProvider;
    final client = _httpClient();
    final controller = StreamController<ChatEvent>();
    final abort = Completer<void>();
    StreamIterator<String>? iterator;
    var disposed = false;

    void emit(ChatEvent event) {
      if (!disposed && !controller.isClosed) controller.add(event);
    }

    Future<void> dispose() async {
      if (disposed) return;
      disposed = true;
      // Обрываем запрос ещё до получения заголовков. Без этого Stop/уход
      // из чата оставлял TCP-соединение жить до 30-секундного таймаута.
      if (!abort.isCompleted) abort.complete();
      // Отменяем именно этот поток, а не общий HTTP-клиент: иначе
      // остановка одного чата ломала бы параллельные запросы.
      final active = iterator;
      iterator = null;
      if (active != null) {
        try {
          await active.cancel();
        } catch (_) {}
      }
      if (!controller.isClosed) await controller.close();
    }

    Future<void> run() async {
      try {
        final httpRequest = http.AbortableRequest(
          'POST',
          activeProvider.chatUri(),
          abortTrigger: abort.future,
        );
        httpRequest.headers.addAll({
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
          ...activeProvider.authHeaders(request.apiKey),
        });
        final payload = _payload(request, activeProvider);
        if (kDebugMode) {
          debugPrint(
            'Chat request provider=${activeProvider.id} model=${payload['model']} '
            'thinking=${payload['thinking']} reasoning=${payload['reasoning']} '
            'reasoning_effort=${payload['reasoning_effort']} '
            'enable_thinking=${payload['enable_thinking']}',
          );
        }
        // Сериализация полной истории может занимать десятки миллисекунд
        // на 1M контекста — уводим её с UI-изолята.
        httpRequest.body = await compute(_encodeMap, payload);

        final response = await client
            .send(httpRequest)
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          final body = await response.stream.bytesToString();
          throw ApiException.fromStatus(
            response.statusCode,
            body,
            providerLabel: activeProvider.id == ProviderRegistry.officialId
                ? null
                : activeProvider.label,
          );
        }

        String? finishReason;
        TokenUsage? usage;
        String? blocksJson;
        String? citationsJson;
        var sawTerminator = false;
        final toolBuffer = <int, Map<String, dynamic>>{};
        final lines = response.stream
            // Не позволяем соединению «висеть» без данных бесконечно.
            .timeout(const Duration(seconds: 90))
            .transform(utf8.decoder)
            .transform(const LineSplitter());

        final localIterator = StreamIterator<String>(lines);
        iterator = localIterator;
        while (await localIterator.moveNext()) {
          final line = localIterator.current;
          if (disposed) break;
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data.isEmpty) continue;
          if (data == '[DONE]') {
            sawTerminator = true;
            break;
          }

          final Map<String, dynamic> chunk;
          try {
            chunk = jsonDecode(data) as Map<String, dynamic>;
          } catch (_) {
            continue;
          }

          final choices = chunk['choices'];
          if (choices is List && choices.isNotEmpty) {
            final choice = choices.first as Map<String, dynamic>;

            // Прогресс серверных tools приходит отдельным полем рядом с delta.
            // Это возможно только у официального DeepSeek: сторонние
            // OpenAI-совместимые шлюзы такое поле не отдают.
            if (activeProvider.capabilities.serverTools) {
              final toolEvent = choice['server_tool_event'];
              if (toolEvent is Map<String, dynamic>) {
                final call = toolEvent['call'];
                if (call is Map<String, dynamic>) {
                  switch (toolEvent['type']) {
                    case 'call_started':
                      emit(ToolStepStarted(call));
                    case 'call_completed':
                      emit(ToolStepCompleted(call));
                  }
                }
              }
            }

            final delta = choice['delta'];
            if (delta is Map<String, dynamic>) {
              // DeepSeek отдаёт reasoning_content, OpenRouter/RouterAI и
              // часть совместимых шлюзов — reasoning. Проверяем оба поля
              // независимо: пустой reasoning_content не должен затирать
              // непустой reasoning.
              final reasoningContent = delta['reasoning_content'];
              if (reasoningContent is String && reasoningContent.isNotEmpty) {
                emit(ReasoningDelta(reasoningContent));
              }
              final reasoning = delta['reasoning'];
              if (reasoning is String && reasoning.isNotEmpty) {
                emit(ReasoningDelta(reasoning));
              }
              final content = delta['content'];
              if (content is String && content.isNotEmpty) {
                emit(ContentDelta(content));
              }
              final toolCalls = delta['tool_calls'];
              if (toolCalls is List) {
                for (final raw in toolCalls) {
                  if (raw is! Map) continue;
                  final index = raw['index'] as int? ?? toolBuffer.length;
                  final entry = toolBuffer.putIfAbsent(
                    index,
                    () => {'id': '', 'name': '', 'arguments': ''},
                  );
                  final id = raw['id'];
                  if (id is String && id.isNotEmpty) entry['id'] = id;
                  final function = raw['function'];
                  if (function is Map) {
                    final name = function['name'];
                    if (name is String && name.isNotEmpty) {
                      entry['name'] = name;
                    }
                    final arguments = function['arguments'];
                    if (arguments is String) {
                      entry['arguments'] =
                          (entry['arguments'] as String) + arguments;
                    }
                  }
                }
              }
              if (activeProvider.capabilities.serverTools) {
                // Финальный чанк приносит полные блоки и цитаты.
                final blocks = delta['server_tool_calls'];
                if (blocks is List && blocks.isNotEmpty) {
                  blocksJson = jsonEncode(blocks);
                }
                final annotations = delta['annotations'];
                if (annotations is List && annotations.isNotEmpty) {
                  citationsJson = jsonEncode(annotations);
                }
              }
            }

            final finish = choice['finish_reason'];
            if (finish is String) {
              finishReason = finish;
              sawTerminator = true;
            }
          }

          final rawUsage = chunk['usage'];
          if (rawUsage is Map<String, dynamic>) {
            final details = rawUsage['prompt_tokens_details'];
            final detailMap = details is Map ? details : const {};
            // DeepSeek отдаёт cache-токены на верхнем уровне usage;
            // OpenAI-совместимые прокси — внутри prompt_tokens_details.
            final cached =
                (rawUsage['prompt_cache_hit_tokens'] as int?) ??
                (detailMap['cached_tokens'] as int?) ??
                (detailMap['prompt_cache_hit_tokens'] as int?) ??
                0;
            final cacheMiss =
                (rawUsage['prompt_cache_miss_tokens'] as int?) ??
                (detailMap['prompt_cache_miss_tokens'] as int?) ??
                0;
            usage = TokenUsage(
              promptTokens: rawUsage['prompt_tokens'] as int? ?? 0,
              completionTokens: rawUsage['completion_tokens'] as int? ?? 0,
              totalTokens: rawUsage['total_tokens'] as int? ?? 0,
              cacheHitTokens: cached,
              cacheMissTokens: cacheMiss,
              model: request.model,
            );
          }
        }
        try {
          await localIterator.cancel();
        } catch (_) {}
        if (identical(iterator, localIterator)) iterator = null;

        if (!disposed && !sawTerminator) {
          emit(
            ChatFailed(
              AppStrings.current.t('chat.connectionLost'),
              retryable: true,
            ),
          );
          return;
        }

        final calls = toolBuffer.values
            .where((call) => (call['name'] as String).isNotEmpty)
            .toList();

        emit(
          ChatFinished(
            finishReason: finishReason,
            usage: usage,
            blocksJson: blocksJson,
            citationsJson: citationsJson,
            toolCalls: calls.isEmpty ? null : calls,
          ),
        );
      } on ApiException catch (error) {
        emit(ChatFailed(error.message, statusCode: error.statusCode));
      } catch (error) {
        emit(
          ChatFailed(
            _friendlyError(error),
            retryable: true,
            isNetwork:
                error is SocketException || error is http.ClientException,
            isTimeout: error is TimeoutException,
          ),
        );
      } finally {
        await dispose();
      }
    }

    unawaited(run());

    return ChatSession(events: controller.stream, stop: dispose);
  }

  /// Загружает файл в Files API и возвращает вложение с его `file_id`.
  /// Доступно только провайдерам с `capabilities.filesApi`.
  Future<Attachment> uploadFile({
    required String apiKey,
    required String path,
    required String filename,
    String? mime,
    bool isImage = false,
    ChatProvider? provider,
  }) async {
    final active = provider ?? officialProvider;
    if (!active.capabilities.filesApi) {
      throw ApiException(
        AppStrings.current.t('chat.attachmentsUnsupportedProvider'),
      );
    }
    final client = _httpClient();
    final request = http.MultipartRequest('POST', active.filesUri());
    request.headers.addAll(active.authHeaders(apiKey));
    // purpose должен идти до file — multipart-поля отправляются первыми.
    request.fields['purpose'] = AttachmentRules.purposeFor(
      filename,
      isImage: isImage,
    );
    request.files.add(
      await http.MultipartFile.fromPath('file', path, filename: filename),
    );

    final response = await client
        .send(request)
        .timeout(AttachmentRules.uploadTimeoutFor(filename));
    final body = await response.stream.bytesToString();
    if (response.statusCode != 200) {
      throw ApiException.fromStatus(
        response.statusCode,
        body,
        providerLabel: active.id == ProviderRegistry.officialId
            ? null
            : active.label,
      );
    }
    final json = jsonDecode(body) as Map<String, dynamic>;
    return Attachment(
      fileId: json['id'] as String? ?? '',
      filename: json['filename'] as String? ?? filename,
      mime: mime,
      bytes: json['bytes'] as int? ?? 0,
      isImage: isImage,
      localPath: path,
    );
  }

  static Map<String, dynamic> _payload(
    ChatTurnRequest request,
    ChatProvider provider,
  ) {
    final caps = provider.capabilities;
    final webSearch = request.webSearch && caps.serverTools;
    // DeepSeek API отклоняет запрос (400), если серверный веб-поиск объявлен
    // вместе с function-calling инструментами: «other tools cannot be used
    // together with deepseek_web_search...». Поэтому режимы взаимоисключающие:
    // при включённом поиске отправляем только серверные инструменты.
    final tools = <Map<String, dynamic>>[
      if (webSearch) ...[
        {'type': 'deepseek_web_search'},
        {'type': 'deepseek_read_url'},
      ] else
        ...request.tools,
    ];
    // Официальный DeepSeek понимает low/high/max; сторонние шлюзы обычно
    // только low/medium/high, поэтому max для них понижаем до high.
    final effort =
        request.effort == 'max' && provider.id != ProviderRegistry.officialId
        ? 'high'
        : request.effort;

    final hasExplicitDisable =
        caps.thinkingObject || caps.reasoningObject || caps.enableThinkingBool;
    final body = <String, dynamic>{
      'model': provider.resolveModel(request.model),
      'messages': request.messages,
      'stream': true,
      if (caps.streamUsage) 'stream_options': {'include_usage': true},
      'max_tokens': request.maxTokens,
    };

    // DeepSeek: thinking: {type: enabled|disabled}.
    if (caps.thinkingObject) {
      body['thinking'] = {'type': request.thinking ? 'enabled' : 'disabled'};
    }
    // OpenRouter/RouterAI: reasoning: {enabled, effort?}. Явный enabled:false
    // обязателен, иначе модели с thinking по умолчанию продолжат думать.
    if (caps.reasoningObject) {
      body['reasoning'] = {
        'enabled': request.thinking,
        if (request.thinking) 'effort': effort,
      };
    }
    // SiliconFlow: enable_thinking: true|false.
    if (caps.enableThinkingBool) {
      body['enable_thinking'] = request.thinking;
    }
    // reasoning_effort: для official DeepSeek вместе с thinking; для
    // OpenAI-совместимых шлюзов без других переключателей — ещё и none при
    // выключенном DeepThink, чтобы точно отключить размышления.
    if (caps.reasoningEffort && !caps.reasoningObject) {
      if (request.thinking) {
        body['reasoning_effort'] = effort;
      } else if (!hasExplicitDisable) {
        body['reasoning_effort'] = 'none';
      }
    }
    if (tools.isNotEmpty) body['tools'] = tools;
    return body;
  }

  /// Сериализация вынесена в отдельную функцию, чтобы compute получил
  /// простую Map и не зависел от передачи профиля между изолятами.
  static String _encodeMap(Map<String, dynamic> map) => jsonEncode(map);

  String _friendlyError(Object error) {
    if (kDebugMode) {
      debugPrint('DeepSeek transport error: $error');
    }
    if (error is SocketException) {
      return AppStrings.current.t('error.noConnection');
    }
    if (error is TimeoutException) {
      return AppStrings.current.t('error.timeout');
    }
    if (error is HandshakeException || error is TlsException) {
      return AppStrings.current.t('chat.connectionLost');
    }
    final text = error.toString();
    if (text.contains('DECRYPT') ||
        text.contains('ClientException') ||
        text.contains('Connection closed') ||
        text.contains('Connection reset')) {
      return AppStrings.current.t('chat.connectionLost');
    }
    return AppStrings.current.t('chat.answerFailed');
  }
}
