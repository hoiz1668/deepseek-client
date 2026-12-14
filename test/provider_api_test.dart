import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ownkey/core/api/api_exception.dart';
import 'package:ownkey/core/api/api_status.dart';
import 'package:ownkey/core/api/chat_provider.dart';
import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:ownkey/core/api/provider_registry.dart';

class _CapturingClient extends http.BaseClient {
  _CapturingClient({
    this.chunks = const [],
    this.statusCode = 200,
    this.responseBody = '',
  });

  final List<String> chunks;
  final int statusCode;
  final String responseBody;
  String? method;
  Uri? uri;
  Map<String, String>? headers;
  String? body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    method = request.method;
    uri = request.url;
    headers = Map<String, String>.from(request.headers);
    body = await request.finalize().bytesToString();
    if (statusCode != 200) {
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(responseBody)),
        statusCode,
      );
    }
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(chunks.map(utf8.encode)),
      200,
      headers: {'content-type': 'text/event-stream'},
    );
  }
}

const _done = 'data: [DONE]\n\n';

Future<Map<String, dynamic>> _capturePayload(
  ChatTurnRequest request, {
  ChatProvider? provider,
  List<String>? chunks,
  _CapturingClient? client,
}) async {
  final capture = client ?? _CapturingClient(chunks: chunks ?? [_done]);
  final api = DeepSeekApi(clientFactory: () => capture);
  final session = api.startChat(request, provider: provider);
  await session.events.drain<void>();
  return jsonDecode(capture.body!) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ChatProvider payload', () {
    test(
      'официальный DeepSeek отправляет thinking, effort и веб-поиск',
      () async {
        final capture = _CapturingClient(chunks: [_done]);
        final body = await _capturePayload(
          const ChatTurnRequest(
            apiKey: 'sk-deepseek',
            model: 'deepseek-flash',
            thinking: true,
            effort: 'max',
            webSearch: true,
            tools: [
              {
                'type': 'function',
                'function': {'name': 'calculate'},
              },
            ],
            messages: [
              {'role': 'user', 'content': 'привет'},
            ],
          ),
          provider: ProviderRegistry.deepSeek,
          client: capture,
        );

        expect(
          capture.uri.toString(),
          'https://api.deepseek.com/chat/completions',
        );
        expect(capture.headers?['Authorization'], 'Bearer sk-deepseek');
        expect(body['model'], 'deepseek-flash');
        expect(body['thinking'], {'type': 'enabled'});
        expect(body['reasoning_effort'], 'max');
        expect(body['stream_options'], {'include_usage': true});
        final tools = (body['tools'] as List).cast<Map<String, dynamic>>();
        expect(tools.any((t) => t['type'] == 'deepseek_web_search'), isTrue);
        expect(tools.any((t) => t['type'] == 'function'), isFalse);
      },
    );

    test('OpenRouter: алиас модели, reasoning object без thinking и server tools', () async {
      final capture = _CapturingClient(chunks: [_done]);
      final body = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'sk-or',
          model: 'deepseek-flash',
          thinking: true,
          effort: 'max',
          webSearch: true,
          tools: [
            {
              'type': 'function',
              'function': {'name': 'calculate'},
            },
          ],
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
        provider: ProviderRegistry.openRouter,
        client: capture,
      );

      expect(
        capture.uri.toString(),
        'https://openrouter.ai/api/v1/chat/completions',
      );
      expect(capture.headers?['Authorization'], 'Bearer sk-or');
      expect(body['model'], 'deepseek/deepseek-chat');
      expect(body.containsKey('thinking'), isFalse);
      // OpenRouter/RouterAI: reasoning: {enabled, effort}. Max понижен до high.
      expect(body['reasoning'], {'enabled': true, 'effort': 'high'});
      expect(body.containsKey('reasoning_effort'), isFalse);
      expect(body['stream_options'], {'include_usage': true});
      final tools = (body['tools'] as List).cast<Map<String, dynamic>>();
      expect(tools.any((t) => t['type'] == 'deepseek_web_search'), isFalse);
      expect(tools.single['type'], 'function');
    });

    test(
      'capabilities: stream_usage=false и reasoningEffort=false убирают поля',
      () async {
        const custom = ChatProvider(
          id: 'custom-x',
          label: 'Proxy',
          baseUrl: 'https://proxy.example.com/v1',
          capabilities: ProviderCapabilities(
            thinkingObject: true,
            reasoningEffort: false,
            streamUsage: false,
          ),
          modelAliases: {'deepseek-v4-pro': 'deepseek-reasoner'},
        );
        final body = await _capturePayload(
          const ChatTurnRequest(
            apiKey: 'k',
            model: 'deepseek-v4-pro',
            thinking: true,
            effort: 'high',
            webSearch: true,
            messages: [
              {'role': 'user', 'content': 'hi'},
            ],
          ),
          provider: custom,
        );

        expect(body['model'], 'deepseek-reasoner');
        expect(body['thinking'], {'type': 'enabled'});
        expect(body.containsKey('reasoning_effort'), isFalse);
        expect(body.containsKey('stream_options'), isFalse);
        expect(body.containsKey('tools'), isFalse);
      },
    );

    test('thinking=false отправляет disabled без reasoning_effort', () async {
      final body = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'sk',
          model: 'deepseek-flash',
          thinking: false,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.deepSeek,
      );
      expect(body['thinking'], {'type': 'disabled'});
      expect(body.containsKey('reasoning_effort'), isFalse);
    });

    test(
      'OpenRouter с выключенным DeepThink явно отключает reasoning',
      () async {
        final body = await _capturePayload(
          const ChatTurnRequest(
            apiKey: 'sk-or',
            model: 'deepseek-v4-pro',
            thinking: false,
            messages: [
              {'role': 'user', 'content': 'hi'},
            ],
          ),
          provider: ProviderRegistry.openRouter,
        );
        expect(body['reasoning'], {'enabled': false});
        expect(body.containsKey('thinking'), isFalse);
        expect(body.containsKey('reasoning_effort'), isFalse);
      },
    );

    test('SiliconFlow использует enable_thinking true/false', () async {
      final on = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'sk-sf',
          model: 'deepseek-flash',
          thinking: true,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.siliconFlow,
      );
      expect(on['enable_thinking'], isTrue);
      expect(on.containsKey('reasoning'), isFalse);

      final off = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'sk-sf',
          model: 'deepseek-flash',
          thinking: false,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.siliconFlow,
      );
      expect(off['enable_thinking'], isFalse);
    });

    test('reasoning_effort без других переключателей шлёт none при выключенном thinking', () async {
      const custom = ChatProvider(
        id: 'custom-effort',
        label: 'Legacy',
        baseUrl: 'https://proxy.example.com/v1',
        capabilities: ProviderCapabilities(reasoningEffort: true),
      );
      final off = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'k',
          model: 'deepseek-flash',
          thinking: false,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: custom,
      );
      expect(off['reasoning_effort'], 'none');

      final on = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'k',
          model: 'deepseek-flash',
          thinking: true,
          effort: 'max',
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: custom,
      );
      expect(on['reasoning_effort'], 'high');
    });

    test('reasoning + thinking вместе не дублируют reasoning_effort', () async {
      const custom = ChatProvider(
        id: 'custom-both',
        label: 'Both',
        baseUrl: 'https://proxy.example.com/v1',
        capabilities: ProviderCapabilities(
          thinkingObject: true,
          reasoningObject: true,
          reasoningEffort: true,
        ),
      );
      final on = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'k',
          model: 'deepseek-flash',
          thinking: true,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: custom,
      );
      expect(on['thinking'], {'type': 'enabled'});
      expect(on['reasoning'], {'enabled': true, 'effort': 'high'});
      expect(on.containsKey('reasoning_effort'), isFalse);

      final off = await _capturePayload(
        const ChatTurnRequest(
          apiKey: 'k',
          model: 'deepseek-flash',
          thinking: false,
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: custom,
      );
      expect(off['thinking'], {'type': 'disabled'});
      expect(off['reasoning'], {'enabled': false});
      expect(off.containsKey('reasoning_effort'), isFalse);
    });
  });

  group('SSE parsing', () {
    test('reasoning (OpenRouter) и reasoning_content нормализуются в ReasoningDelta', () async {
      final capture = _CapturingClient(
        chunks: [
          'data: {"choices":[{"delta":{"reasoning":"шаг 1 "}}]}\n\n',
          'data: {"choices":[{"delta":{"reasoning_content":"шаг 2"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"ответ"},"finish_reason":"stop"}]}\n\n',
          'data: {"choices":[],"usage":{"prompt_tokens":1000,"completion_tokens":10,"total_tokens":1010,"prompt_tokens_details":{"cached_tokens":700}}}\n\n',
          _done,
        ],
      );
      final api = DeepSeekApi(clientFactory: () => capture);
      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'sk-or',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.openRouter,
      );
      final events = await session.events.toList();
      final reasoning = events
          .whereType<ReasoningDelta>()
          .map((e) => e.text)
          .join();
      final content = events
          .whereType<ContentDelta>()
          .map((e) => e.text)
          .join();
      final finished = events.whereType<ChatFinished>().single;

      expect(reasoning, 'шаг 1 шаг 2');
      expect(content, 'ответ');
      expect(finished.usage?.promptTokens, 1000);
      expect(finished.usage?.cacheHitTokens, 700);
    });

    test('пустой reasoning_content не затирает reasoning из delta', () async {
      final capture = _CapturingClient(
        chunks: [
          'data: {"choices":[{"delta":{"reasoning_content":"","reasoning":"думаю"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n\n',
          _done,
        ],
      );
      final api = DeepSeekApi(clientFactory: () => capture);
      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'sk-or',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.openRouter,
      );
      final events = await session.events.toList();
      expect(
        events.whereType<ReasoningDelta>().map((e) => e.text).join(),
        'думаю',
      );
    });

    test(
      'server_tool_calls и annotations не принимаются от стороннего провайдера',
      () async {
        final capture = _CapturingClient(
          chunks: [
            'data: {"choices":[{"delta":{"content":"ok","server_tool_calls":[{"id":"s1"}],"annotations":[{"url_citation":{"url":"https://x"}}]},"finish_reason":"stop"}]}\n\n',
            _done,
          ],
        );
        final api = DeepSeekApi(clientFactory: () => capture);
        final session = api.startChat(
          const ChatTurnRequest(
            apiKey: 'sk-or',
            model: 'deepseek-flash',
            messages: [
              {'role': 'user', 'content': 'hi'},
            ],
          ),
          provider: ProviderRegistry.openRouter,
        );
        final finished = (await session.events.toList())
            .whereType<ChatFinished>()
            .single;
        expect(finished.blocksJson, isNull);
        expect(finished.citationsJson, isNull);
      },
    );

    test(
      'официальный DeepSeek сохраняет server_tool_calls и annotations',
      () async {
        final capture = _CapturingClient(
          chunks: [
            'data: {"choices":[{"delta":{"content":"ok","server_tool_calls":[{"id":"s1"}],"annotations":[{"url_citation":{"url":"https://x","title":"X"}}]},"finish_reason":"stop"}]}\n\n',
            _done,
          ],
        );
        final api = DeepSeekApi(clientFactory: () => capture);
        final session = api.startChat(
          const ChatTurnRequest(
            apiKey: 'sk',
            model: 'deepseek-flash',
            messages: [
              {'role': 'user', 'content': 'hi'},
            ],
          ),
        );
        final finished = (await session.events.toList())
            .whereType<ChatFinished>()
            .single;
        expect(finished.blocksJson, contains('s1'));
        expect(finished.citationsJson, contains('https://x'));
      },
    );

    test('401 стороннего провайдера сообщает имя провайдера', () async {
      final capture = _CapturingClient(
        statusCode: 401,
        responseBody: '{"error":{"message":"bad key"}}',
      );
      final api = DeepSeekApi(clientFactory: () => capture);
      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'bad',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'hi'},
          ],
        ),
        provider: ProviderRegistry.openRouter,
      );
      final failed = (await session.events.toList())
          .whereType<ChatFailed>()
          .single;
      expect(failed.message, contains('OpenRouter'));
      expect(failed.statusCode, 401);
    });
  });

  group('Проверка ключа и список моделей', () {
    test(
      'validateApiKey ходит на /models провайдера со своим ключом',
      () async {
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return http.Response('{"data":[]}', 200);
        });
        await validateApiKey(
          'sk-or',
          client: client,
          provider: ProviderRegistry.openRouter,
        );
        expect(
          requests.single.url.toString(),
          'https://openrouter.ai/api/v1/models',
        );
        expect(requests.single.headers['Authorization'], 'Bearer sk-or');
      },
    );

    test(
      'validateApiKey для custom с validation=chat шлёт короткий запрос',
      () async {
        const custom = ChatProvider(
          id: 'custom-chat',
          label: 'Proxy',
          baseUrl: 'https://proxy.example.com/v1',
          validation: ProviderValidation.chat,
          modelAliases: {'deepseek-flash': 'deepseek-chat'},
        );
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return http.Response('{"id":"x"}', 200);
        });
        await validateApiKey('sk-proxy', client: client, provider: custom);
        final request = requests.single;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://proxy.example.com/v1/chat/completions',
        );
        expect(request.headers['Authorization'], 'Bearer sk-proxy');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['model'], 'deepseek-chat');
        expect(body['max_tokens'], 1);
        expect(body['stream'], false);
      },
    );

    test('401 от провайдера даёт понятный текст с его именем', () async {
      final client = MockClient(
        (_) async => http.Response('{"error":{"message":"bad"}}', 401),
      );
      await expectLater(
        validateApiKey(
          'bad',
          client: client,
          provider: ProviderRegistry.openRouter,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', contains('OpenRouter'))
              .having((e) => e.message, 'message', contains('API-ключ')),
        ),
      );
    });

    test('fetchDeepSeekModels фильтрует только DeepSeek-модели', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'data': [
              {'id': 'openai/gpt-4o'},
              {'id': 'deepseek/deepseek-chat'},
              {'id': 'other/DeepSeek-R1'},
            ],
          }),
          200,
        ),
      );
      final api = DeepSeekApi(clientFactory: () => client);
      final models = await api.fetchDeepSeekModels(
        apiKey: 'sk-or',
        provider: ProviderRegistry.openRouter,
      );
      expect(models, ['deepseek/deepseek-chat', 'other/DeepSeek-R1']);
    });

    test(
      'api-key header используется для пользовательского провайдера',
      () async {
        const custom = ChatProvider(
          id: 'custom-h',
          label: 'H',
          baseUrl: 'https://h.example.com/v1',
          auth: ProviderAuth.apiKeyHeader,
        );
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 200);
        });
        await validateApiKey('secret', client: client, provider: custom);
        expect(requests.single.headers['x-api-key'], 'secret');
        expect(requests.single.headers.containsKey('Authorization'), isFalse);
      },
    );
  });

  group('ApiStatusController: привязка к провайдеру', () {
    test('probe использует URL и ключ выбранного провайдера, при смене сбрасывается', () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      });
      final controller = ApiStatusController(
        clientFactory: () => client,
        hasNetwork: () async => true,
      );
      addTearDown(controller.dispose);

      controller.start(apiKey: 'sk-or', provider: ProviderRegistry.openRouter);
      await controller.probe(force: true);
      expect(
        requests.last.url.toString(),
        'https://openrouter.ai/api/v1/models',
      );
      expect(requests.last.headers['Authorization'], 'Bearer sk-or');
      expect(controller.snapshot.health, ApiHealth.online);
      expect(controller.snapshot.providerName, 'OpenRouter');

      controller.start(apiKey: 'sk-ds', provider: ProviderRegistry.deepSeek);
      await controller.probe(force: true);
      expect(requests.last.url.toString(), 'https://api.deepseek.com/models');
      expect(requests.last.headers['Authorization'], 'Bearer sk-ds');
      expect(controller.snapshot.providerName, isNull);
    });

    test('пассивные события чужого провайдера не меняют статус', () async {
      final controller = ApiStatusController(
        clientFactory: () => MockClient((_) async => http.Response('{}', 200)),
        hasNetwork: () async => true,
      );
      addTearDown(controller.dispose);
      controller.start(apiKey: 'sk-or', provider: ProviderRegistry.openRouter);

      controller.beginRequest(providerId: 'deepseek');
      controller.firstToken(providerId: 'deepseek');
      expect(controller.snapshot.health, ApiHealth.unknown);

      controller.beginRequest(providerId: 'openrouter');
      controller.firstToken(providerId: 'openrouter');
      expect(controller.snapshot.health, ApiHealth.online);
      expect(controller.snapshot.providerName, 'OpenRouter');
    });
  });
}
