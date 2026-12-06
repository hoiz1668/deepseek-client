import 'dart:convert';

import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Запоминает тело запроса и отдаёт пустой SSE-поток.
class _CapturingClient extends http.BaseClient {
  String? body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    body = await request.finalize().bytesToString();
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('data: [DONE]\n\n')),
      200,
      headers: {'content-type': 'text/event-stream'},
    );
  }
}

void main() {
  test('веб-поиск и клиентские инструменты уходят в одном запросе', () async {
    final client = _CapturingClient();
    final api = DeepSeekApi(clientFactory: () => client);

    final session = api.startChat(
      const ChatTurnRequest(
        apiKey: 'test',
        model: 'deepseek-flash',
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
    );
    await session.events.drain<void>();

    final payload = jsonDecode(client.body!) as Map<String, dynamic>;
    final tools = (payload['tools'] as List).cast<Map<String, dynamic>>();

    expect(
      tools.any((tool) => tool['name'] == 'deepseek_web_search'),
      isTrue,
      reason: 'серверный веб-поиск должен остаться',
    );
    expect(
      tools.any(
        (tool) =>
            tool['type'] == 'function' &&
            (tool['function'] as Map)['name'] == 'calculate',
      ),
      isTrue,
      reason: 'локальные функции должны отправляться вместе с поиском',
    );
  });

  test('без веб-поиска уходят только клиентские инструменты', () async {
    final client = _CapturingClient();
    final api = DeepSeekApi(clientFactory: () => client);

    final session = api.startChat(
      const ChatTurnRequest(
        apiKey: 'test',
        model: 'deepseek-flash',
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
    );
    await session.events.drain<void>();

    final payload = jsonDecode(client.body!) as Map<String, dynamic>;
    final tools = (payload['tools'] as List).cast<Map<String, dynamic>>();

    expect(tools, hasLength(1));
    expect(tools.single['type'], 'function');
  });
}
