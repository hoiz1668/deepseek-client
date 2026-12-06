import 'dart:convert';

/// Клиентские правила для Files API DeepSeek.
///
/// Сервер всё равно проверяет размер и тип, но без клиентской проверки
/// пользователь мог отправить 100-МБ APK и ждать ответа сервера. Лимиты
/// взяты из документации Files API: изображения — 64 MiB, PDF/Word/PPT —
/// 100 MiB, текст/таблицы/книги — 32 MiB. Имя файла — до 512 байт.
enum AttachmentProblem { unsupportedType, tooLarge, nameTooLong }

class AttachmentRules {
  AttachmentRules._();

  static const int maxFilenameBytes = 512;
  static const int imageMaxBytes = 64 * 1024 * 1024;
  static const int documentMaxBytes = 100 * 1024 * 1024;
  static const int textMaxBytes = 32 * 1024 * 1024;

  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
  };

  static const Set<String> documentExtensions = {
    'pdf',
    'doc',
    'docx',
    'ppt',
    'pptx',
  };

  static const Set<String> textExtensions = {
    'txt',
    'md',
    'markdown',
    'csv',
    'tsv',
    'json',
    'xml',
    'html',
    'htm',
    'yaml',
    'yml',
    'log',
    'xls',
    'xlsx',
    'epub',
    'mobi',
    // Исходный код DeepSeek принимает как обычный текст.
    'c',
    'h',
    'cc',
    'cpp',
    'hpp',
    'cs',
    'java',
    'kt',
    'kts',
    'dart',
    'js',
    'jsx',
    'ts',
    'tsx',
    'py',
    'rb',
    'go',
    'rs',
    'php',
    'swift',
    'sql',
    'sh',
    'ps1',
    'bat',
    'css',
    'scss',
    'lua',
    'r',
    'pl',
    'toml',
    'ini',
    'cfg',
    'conf',
  };

  static Set<String> get supportedExtensions => {
    ...imageExtensions,
    ...documentExtensions,
    ...textExtensions,
  };

  static String extensionOf(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return '';
    return filename.substring(dot + 1).toLowerCase();
  }

  static bool isImage(String filename) =>
      imageExtensions.contains(extensionOf(filename));

  static bool isSupported(String filename) =>
      supportedExtensions.contains(extensionOf(filename));

  /// Байты, которые Files API принимает для этого типа файла.
  static int maxBytesFor(String filename) {
    final extension = extensionOf(filename);
    if (imageExtensions.contains(extension)) return imageMaxBytes;
    if (documentExtensions.contains(extension)) return documentMaxBytes;
    if (textExtensions.contains(extension)) return textMaxBytes;
    return 0;
  }

  /// `purpose`, который нужно отправить в `POST /files`.
  static String purposeFor(String filename, {bool isImage = false}) {
    if (isImage || AttachmentRules.isImage(filename)) return 'user_data';
    if (documentExtensions.contains(extensionOf(filename))) {
      return 'rich_layout_recognition';
    }
    return 'user_data';
  }

  /// Сколько ждать upload. Документы с распознаванием layout сервер
  /// обрабатывает до 120 секунд, остальные типы — до 10 минут.
  static Duration uploadTimeoutFor(String filename) {
    return documentExtensions.contains(extensionOf(filename))
        ? const Duration(seconds: 120)
        : const Duration(minutes: 10);
  }

  static int utf8Length(String value) => utf8.encode(value).length;

  /// Возвращает первую проблему или `null`, если файл можно отправлять.
  static AttachmentProblem? validate({
    required String filename,
    required int sizeBytes,
  }) {
    if (utf8Length(filename) > maxFilenameBytes) {
      return AttachmentProblem.nameTooLong;
    }
    if (!isSupported(filename)) {
      return AttachmentProblem.unsupportedType;
    }
    if (sizeBytes > maxBytesFor(filename)) {
      return AttachmentProblem.tooLarge;
    }
    return null;
  }
}

/// Человекочитаемый размер для сообщений об ошибке.
String formatAttachmentSize(int bytes, {String languageCode = 'ru'}) {
  final ru = languageCode == 'ru';
  if (bytes >= 1024 * 1024 * 1024) {
    final value = bytes / (1024 * 1024 * 1024);
    return '${value.toStringAsFixed(1)} ${ru ? 'ГБ' : 'GB'}';
  }
  if (bytes >= 1024 * 1024) {
    final value = bytes / (1024 * 1024);
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${ru ? 'МБ' : 'MB'}';
  }
  if (bytes >= 1024) {
    final value = bytes / 1024;
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${ru ? 'КБ' : 'KB'}';
  }
  return '$bytes ${ru ? 'Б' : 'B'}';
}
