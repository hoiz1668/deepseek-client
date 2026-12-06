import '../models/models.dart';

/// Приводит импортированное дерево сообщений к безопасному виду:
/// удаляет дубликаты ID, обрезает ссылки на отсутствующих родителей и
/// разрывает циклы. Повреждённые/вредоносные `parent_id` не должны делать
/// чат пустым или недостижимым.
List<ChatMessage> sanitizeMessageTree(Iterable<ChatMessage> input) {
  final byId = <String, ChatMessage>{};
  final order = <String>[];

  for (final message in input) {
    if (byId.containsKey(message.id)) continue;
    byId[message.id] = message;
    order.add(message.id);
  }

  // 1. Убираем ссылки на несуществующих родителей.
  for (final id in order) {
    final message = byId[id]!;
    final parentId = message.parentId;
    if (parentId != null && !byId.containsKey(parentId)) {
      byId[id] = message.copyWith(clearParentId: true);
    }
  }

  // 2. Разрываем циклы. Достаточно убрать parent у узла, чья цепочка
  // возвращается к уже посещённому сообщению.
  for (final id in order) {
    var message = byId[id]!;
    if (message.parentId == null) continue;

    final seen = <String>{message.id};
    String? cursor = message.parentId;
    var cycle = false;
    while (cursor != null) {
      if (!seen.add(cursor)) {
        cycle = true;
        break;
      }
      final parent = byId[cursor];
      if (parent == null) break;
      cursor = parent.parentId;
    }
    if (cycle) {
      message = message.copyWith(clearParentId: true);
      byId[id] = message;
    }
  }

  return [for (final id in order) byId[id]!];
}
