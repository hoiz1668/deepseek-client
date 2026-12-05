import 'dart:convert';

import 'package:deepchat/core/api/deepseek_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Отдаёт заранее заданные куски SSE-потока.
class _FakeClient extends http.BaseClient {
  _FakeClient(this.chunks, {this.statusCode = 200, this.body = ''});

  final List<String> chunks;
  final int statusCode;
  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (statusCode != 200) {
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(body)),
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

void main() {
  group('DeepSeekApi.startChat', () {
    test('разбирает reasoning, content, usage и [DONE]', () async {
      final api = DeepSeekApi(
        clientFactory: () => _FakeClient([
          'data: {"choices":[{"delta":{"reasoning_content":"сначала подумаю"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"При"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"вет!"},"finish_reason":"stop"}]}\n\n',
          'data: {"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":3,"total_tokens":8}}\n\n',
          'data: [DONE]\n\n',
        ]),
      );

      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'test',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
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

      expect(reasoning, 'сначала подумаю');
      expect(content, 'Привет!');

      final finished = events.whereType<ChatFinished>().single;
      expect(finished.finishReason, 'stop');
      expect(finished.usage?.totalTokens, 8);
      expect(events.whereType<ChatFailed>(), isEmpty);
    });

    test('401 превращается в ChatFailed с понятным текстом', () async {
      final api = DeepSeekApi(
        clientFactory: () => _FakeClient(
          const [],
          statusCode: 401,
          body: '{"error":{"message":"Authentication Fails"}}',
        ),
      );

      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'bad',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
      );
      final events = await session.events.toList();

      final failed = events.whereType<ChatFailed>().single;
      expect(failed.message, contains('API-ключ'));
    });

    test('cache-токены читаются с верхнего уровня usage', () async {
      final api = DeepSeekApi(
        clientFactory: () => _FakeClient([
          'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n\n',
          'data: {"choices":[],"usage":{"prompt_tokens":1000,"completion_tokens":10,"total_tokens":1010,"prompt_cache_hit_tokens":800,"prompt_cache_miss_tokens":200}}\n\n',
          'data: [DONE]\n\n',
        ]),
      );

      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'test',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
      );
      final events = await session.events.toList();
      final usage = events.whereType<ChatFinished>().single.usage;

      expect(usage?.cacheHitTokens, 800);
      expect(usage?.cacheMissTokens, 200);
    });

    test('поток без [DONE] и finish_reason считается обрывом', () async {
      final api = DeepSeekApi(
        clientFactory: () => _FakeClient([
          'data: {"choices":[{"delta":{"content":"часть"}}]}\n\n',
        ]),
      );

      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'test',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
      );
      final events = await session.events.toList();

      expect(events.whereType<ChatFailed>(), isNotEmpty);
      expect(events.whereType<ChatFinished>(), isEmpty);
    });

    test('остановка генерации закрывает поток без ошибки', () async {
      final api = DeepSeekApi(
        clientFactory: () => _FakeClient([
          'data: {"choices":[{"delta":{"content":"часть"}}]}\n\n',
        ]),
      );

      final session = api.startChat(
        const ChatTurnRequest(
          apiKey: 'test',
          model: 'deepseek-flash',
          messages: [
            {'role': 'user', 'content': 'привет'},
          ],
        ),
      );

      final events = <ChatEvent>[];
      session.events.listen(events.add);
      await session.stop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events.whereType<ChatFailed>(), isEmpty);
    });
  });
}
