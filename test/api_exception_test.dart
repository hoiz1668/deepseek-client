import 'package:deepchat/core/api/api_exception.dart';
import 'package:deepchat/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiException', () {
    test('401 даёт понятное сообщение про ключ', () {
      final error = ApiException.fromStatus(401, '{"error":{"message":"bad"}}');
      expect(error.message, contains('API-ключ'));
      expect(error.statusCode, 401);
    });

    test('402 сообщает о балансе', () {
      final error = ApiException.fromStatus(402, '');
      expect(error.message, contains('баланс'));
    });

    test('неизвестный код не теряется', () {
      final error = ApiException.fromStatus(418, '');
      expect(error.message, contains('418'));
    });
  });

  group('MessageStatus', () {
    test('awaitingTool переживает запись и чтение из БД', () {
      for (final status in MessageStatus.values) {
        final message = ChatMessage(
          id: 'm1',
          conversationId: 'c1',
          seq: 0,
          role: MessageRole.assistant,
          status: status,
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        );
        final restored = ChatMessage.fromDb(message.toDb());
        expect(restored.status, status, reason: 'status=$status');
      }
    });
  });

  group('Conversation', () {
    test('переживает сериализацию в БД', () {
      final conversation = Conversation(
        id: 'c1',
        title: 'Тест',
        titleAuto: false,
        model: 'deepseek-flash',
        thinking: true,
        effort: 'high',
        createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(2000),
        preview: 'привет',
      );
      final restored = Conversation.fromDb(conversation.toDb());
      expect(restored.id, conversation.id);
      expect(restored.title, conversation.title);
      expect(restored.titleAuto, isFalse);
      expect(restored.thinking, isTrue);
      expect(restored.createdAt, conversation.createdAt);
    });
  });
}
