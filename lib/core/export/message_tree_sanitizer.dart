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

  // 2. Разрываем циклы одним линейным обходом. Для каждого ещё не
  // обработанного узла идём вверх по родителям и помечаем путь; повторная
  // встреча означает цикл — у начального узла цикла убираем parent.
  final state = <String, int>{}; // 1 — в текущем пути, 2 — готово
  for (final id in order) {
    if (state[id] == 2) continue;
    final path = <String>[];
    String? cursor = id;
    while (cursor != null) {
      if (state[cursor] == 2) break;
      if (state[cursor] == 1) {
        final cycleStart = path.indexOf(cursor);
        if (cycleStart != -1) {
          final cycleNode = byId[path[cycleStart]]!;
          byId[cycleNode.id] = cycleNode.copyWith(clearParentId: true);
        }
        break;
      }
      state[cursor] = 1;
      path.add(cursor);
      cursor = byId[cursor]?.parentId;
    }
    for (final visited in path) {
      state[visited] = 2;
    }
  }

  return [for (final id in order) byId[id]!];
}
