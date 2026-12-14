import 'package:characters/characters.dart';

/// Превращает Markdown в короткий однострочный текст для превью чата.
///
/// Список чатов не должен показывать `**жирный**`, бэктики, ссылки и
/// заголовки как есть. Функция чистая и не зависит от локали/UI, поэтому
/// одинаково работает в контроллере чата, репозитории и импортёре.
String plainPreview(String markdown, {int maxLength = 200}) {
  if (markdown.isEmpty || maxLength <= 0) return '';

  var text = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // Блоки кода заменяем короткой меткой, чтобы превью не превращалось в
  // стену исходника. Закрывающий fence может отсутствовать у стрима.
  text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' [код] ');
  text = text.replaceAll(RegExp(r'~~~[\s\S]*?~~~'), ' [код] ');
  text = text.replaceAll(RegExp(r'```[\s\S]*$'), ' [код] ');
  text = text.replaceAll(RegExp(r'~~~[\s\S]*$'), ' [код] ');

  // Inline-код прячем в плейсхолдеры: подчёркивания и звёздочки внутри
  // `snake_case` или `a * b` не должны вырезаться как Markdown.
  final codeSpans = <String>[];
  text = text.replaceAllMapped(RegExp(r'`([^`\n]+)`'), (match) {
    final index = codeSpans.length;
    codeSpans.add(match.group(1)!);
    return '\uE000$index\uE001';
  });

  text = text.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );

  // LaTeX: оставляем формулу без разделителей.
  text = text.replaceAllMapped(
    RegExp(r'\$\$([\s\S]+?)\$\$'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\$([^$\n]+?)\$'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\\\(([\s\S]+?)\\\)'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\\\[([\s\S]+?)\\\]'),
    (match) => match.group(1) ?? '',
  );

  // Блочные маркеры.
  text = text.replaceAll(
    RegExp(r'^\s{0,3}([-*_])(?:\s*\1){2,}\s*$', multiLine: true),
    '',
  );
  text = text.replaceAll(
    RegExp(
      r'^\s*\|?\s*:?-{3,}:?\s*(?:\|\s*:?-{3,}:?\s*)+\|?\s*$',
      multiLine: true,
    ),
    '',
  );
  text = text.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s{0,3}(?:>\s?)+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*\d+[.)]\s+', multiLine: true), '');
  text = text.replaceAll('|', ' ');

  // HTML: <br> превращаем в пробел, остальные теги вырезаем.
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ');
  text = text.replaceAll(RegExp(r'<[^>]+>'), '');

  // Инлайн-выделения. Одиночные подчёркивания не трогаем, если они часть
  // слова (workspace_run), чтобы не ломать поиск по идентификаторам.
  text = text.replaceAllMapped(
    RegExp(r'\*\*\*([^*\n]+)\*\*\*'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\*\*([^*\n]+)\*\*'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'__([^_\n]+)__'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'~~([^~\n]+)~~'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\*([^*\n]+)\*'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'(^|[\s(])_([^_\n]+)_($|[\s.,!?;:)])'),
    (match) => '${match.group(1)}${match.group(2)}${match.group(3)}',
  );

  for (var i = 0; i < codeSpans.length; i++) {
    text = text.replaceAll('\uE000$i\uE001', codeSpans[i]);
  }

  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return '';

  final graphemes = text.characters;
  if (graphemes.length <= maxLength) return text;
  return '${graphemes.take(maxLength).join()}…';
}
