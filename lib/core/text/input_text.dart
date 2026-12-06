/// Невидимые символы форматирования: zero-width space, BOM, direction
/// marks, soft hyphen и т.п. Стандартный `String.trim()` их не удаляет,
/// поэтому поле визуально пустое, а кнопка отправки оставалась активной.
final RegExp _invisibleFormatting = RegExp(
  r'[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]',
);

/// Убирает невидимые символы форматирования из пользовательского ввода.
String stripInvisibleFormatting(String value) =>
    value.replaceAll(_invisibleFormatting, '');

/// true, если после удаления невидимых символов и пробелов ничего не
/// осталось. Используется для блокировки отправки и валидации.
bool isBlankText(String value) =>
    stripInvisibleFormatting(value).trim().isEmpty;
