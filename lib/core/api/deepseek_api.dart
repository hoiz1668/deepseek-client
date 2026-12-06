import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_strings.dart';
import '../models/models.dart';
import 'api_exception.dart';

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

  final http.Client Function() _clientFactory;
  http.Client? _client;

  http.Client _httpClient() => _client ??= _clientFactory();

  /// Закрывает общий HTTP-клиент. Вызывать при завершении работы сервиса.
  void close() {
    _client?.close();
    _client = null;
  }

  Future<void> validateKey(String apiKey) => validateApiKey(apiKey);

  ChatSession startChat(ChatTurnRequest request) {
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
          Uri.parse('$baseUrl/chat/completions'),
          abortTrigger: abort.future,
        );
        httpRequest.headers.addAll({
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
          'Authorization': 'Bearer ${request.apiKey}',
        });
        // Сериализация полной истории может занимать десятки миллисекунд
        // на 1M контекста — уводим её с UI-изолята.
        httpRequest.body = await compute(_encodeChatBody, request);

        final response = await client
            .send(httpRequest)
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          final body = await response.stream.bytesToString();
          throw ApiException.fromStatus(response.statusCode, body);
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

            final delta = choice['delta'];
            if (delta is Map<String, dynamic>) {
              final reasoning = delta['reasoning_content'];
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
  Future<Attachment> uploadFile({
    required String apiKey,
    required String path,
    required String filename,
    String? mime,
    bool isImage = false,
  }) async {
    final client = _httpClient();
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/files'));
    request.headers['Authorization'] = 'Bearer $apiKey';
    // purpose должен идти до file — multipart-поля отправляются первыми.
    request.fields['purpose'] = _purposeFor(filename, isImage: isImage);
    request.files.add(
      await http.MultipartFile.fromPath('file', path, filename: filename),
    );

    final response = await client
        .send(request)
        .timeout(const Duration(minutes: 5));
    final body = await response.stream.bytesToString();
    if (response.statusCode != 200) {
      throw ApiException.fromStatus(response.statusCode, body);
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

  static String _purposeFor(String filename, {required bool isImage}) {
    if (isImage) return 'user_data';
    final ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : '';
    const rich = {'pdf', 'doc', 'docx', 'ppt', 'pptx'};
    if (rich.contains(ext)) return 'rich_layout_recognition';
    return 'user_data';
  }

  static Map<String, dynamic> _payload(ChatTurnRequest request) {
    return {
      'model': request.model,
      'messages': request.messages,
      'stream': true,
      'stream_options': {'include_usage': true},
      'max_tokens': request.maxTokens,
      'thinking': {'type': request.thinking ? 'enabled' : 'disabled'},
      if (request.thinking) 'reasoning_effort': request.effort,
      if (request.webSearch || request.tools.isNotEmpty)
        'tools': [
          if (request.webSearch) ...[
            {'type': 'deepseek_web_search', 'name': 'deepseek_web_search'},
            {'type': 'deepseek_read_url', 'name': 'deepseek_read_url'},
          ],
          ...request.tools,
        ],
    };
  }

  /// Сборка тела запроса вместе с сериализацией выполняется в фоне: на
  /// длинном чате это O(n) по числу сообщений и иначе подвешивает UI.
  static String _encodeChatBody(ChatTurnRequest request) =>
      jsonEncode(_payload(request));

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
