import 'package:deepchat/core/export/message_tree_sanitizer.dart';
import 'package:deepchat/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _message(String id, {String? parentId}) {
  return ChatMessage(
    id: id,
    conversationId: 'c',
    seq: 0,
    role: MessageRole.user,
    createdAt: DateTime(2026),
    parentId: parentId,
  );
}

void main() {
  group('sanitizeMessageTree', () {
    test('убирает ссылку на отсутствующего родителя', () {
      final result = sanitizeMessageTree([_message('a', parentId: 'missing')]);
      expect(result.single.parentId, isNull);
    });

    test('разрывает цикл', () {
      final result = sanitizeMessageTree([
        _message('a', parentId: 'b'),
        _message('b', parentId: 'a'),
      ]);
      final byId = {for (final m in result) m.id: m};
      expect(
        byId['a']!.parentId == null || byId['b']!.parentId == null,
        isTrue,
      );
      expect(result.every((m) => m.parentId != m.id), isTrue);
    });

    test('удаляет дубликаты ID', () {
      final result = sanitizeMessageTree([
        _message('a'),
        _message('a'),
        _message('b', parentId: 'a'),
      ]);
      expect(result.map((m) => m.id), ['a', 'b']);
    });
  });

  test('вложения из БД разбираются лениво и переживают copyWith', () {
    final message = ChatMessage.fromDb({
      'id': 'm1',
      'conversation_id': 'c',
      'created_at': 0,
      'attachments_json': '[{"file_id":"f1","filename":"photo.jpg"}]',
    });
    expect(message.attachments.single.filename, 'photo.jpg');
    expect(message.copyWith(content: 'x').attachments.single.fileId, 'f1');
  });

  group('ChatMessage.tryParseServerToolCalls', () {
    test('валидный массив карт принимается', () {
      expect(ChatMessage.tryParseServerToolCalls('[{"id":"x"}]'), isNotNull);
    });

    test('повреждённый JSON и не-массив отклоняются', () {
      expect(ChatMessage.tryParseServerToolCalls('{bad'), isNull);
      expect(ChatMessage.tryParseServerToolCalls('{"id":"x"}'), isNull);
      expect(ChatMessage.tryParseServerToolCalls('[]'), isNotNull);
    });
  });
}
