enum DiffKind { context, added, removed }

class DiffLine {
  const DiffLine(this.kind, this.text);

  final DiffKind kind;
  final String text;
}

/// Небольшой построчный diff для предпросмотра записи файла.
///
/// Это не полноценный LCS: для больших файлов важнее быстро показать
/// изменённый участок, чем строить идеальный diff. Общий префикс и суффикс
/// отбрасываются, в середине показываются удалённые и добавленные строки.
List<DiffLine> lineDiff(
  String oldText,
  String newText, {
  int maxLines = 400,
  int contextLines = 3,
}) {
  final oldLines = oldText.split('\n');
  final newLines = newText.split('\n');
  if (oldLines.length > maxLines || newLines.length > maxLines) {
    return [
      for (final line in oldLines.take(maxLines))
        DiffLine(DiffKind.removed, line),
      for (final line in newLines.take(maxLines))
        DiffLine(DiffKind.added, line),
    ];
  }
  if (oldText == newText) {
    return [
      for (final line in oldLines.take(maxLines))
        DiffLine(DiffKind.context, line),
    ];
  }

  var start = 0;
  while (start < oldLines.length &&
      start < newLines.length &&
      oldLines[start] == newLines[start]) {
    start++;
  }
  var oldEnd = oldLines.length;
  var newEnd = newLines.length;
  while (oldEnd > start &&
      newEnd > start &&
      oldLines[oldEnd - 1] == newLines[newEnd - 1]) {
    oldEnd--;
    newEnd--;
  }

  final result = <DiffLine>[];
  final contextStart = start - contextLines < 0 ? 0 : start - contextLines;
  for (var i = contextStart; i < start; i++) {
    result.add(DiffLine(DiffKind.context, oldLines[i]));
  }
  for (var i = start; i < oldEnd; i++) {
    result.add(DiffLine(DiffKind.removed, oldLines[i]));
  }
  for (var i = start; i < newEnd; i++) {
    result.add(DiffLine(DiffKind.added, newLines[i]));
  }
  final contextEnd =
      oldEnd + contextLines > oldLines.length
      ? oldLines.length
      : oldEnd + contextLines;
  for (var i = oldEnd; i < contextEnd; i++) {
    result.add(DiffLine(DiffKind.context, oldLines[i]));
  }
  return result;
}
