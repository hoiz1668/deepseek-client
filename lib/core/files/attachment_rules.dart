import 'dart:convert';

/// Клиентские правила для Files API DeepSeek.
///
/// Сервер всё равно проверяет размер и тип, но без клиентской проверки
/// пользователь мог отправить 100-МБ APK и ждать ответа сервера. Лимиты
/// взяты из документации Files API: изображения — 64 MiB, PDF/Word/PPT —
/// 100 MiB, текст/таблицы/книги — 32 MiB. Имя файла — до 512 байт.
enum AttachmentProblem {
  unsupportedType,
  tooLarge,
  nameTooLong,
  invalidImage,
}

class AttachmentRules {
  AttachmentRules._();

  static const int maxFilenameBytes = 512;
  static const int imageMaxBytes = 64 * 1024 * 1024;
  static const int documentMaxBytes = 100 * 1024 * 1024;
  static const int textMaxBytes = 32 * 1024 * 1024;

  /// Лимит для изображений, которые уходят в запрос как base64 (провайдеры
  /// без Files API). Меньше, чтобы не раздувать JSON и память.
  static const int inlineImageMaxBytes = 15 * 1024 * 1024;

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

  /// Нормализованный MIME по разрешённому расширению изображения.
  static String? imageMimeFor(String filename) => switch (extensionOf(
    filename,
  )) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    _ => null,
  };

  /// Определяет MIME изображения по сигнатуре (magic bytes).
  static String? detectImageMime(List<int> bytes) {
    bool starts(List<int> sig, [int offset = 0]) {
      if (bytes.length < offset + sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (bytes[offset + i] != sig[i]) return false;
      }
      return true;
    }

    if (starts(const [0xff, 0xd8, 0xff])) return 'image/jpeg';
    if (starts(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
      return 'image/png';
    }
    if (starts(const [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
        starts(const [0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
      return 'image/gif';
    }
    if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
        starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
      return 'image/webp';
    }
    return null;
  }

  /// Проверяет, что сигнатура файла соответствует расширению изображения.
  static bool isImageContentValid(String filename, List<int> bytes) {
    final expected = imageMimeFor(filename);
    if (expected == null) return false;
    return detectImageMime(bytes) == expected;
  }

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
