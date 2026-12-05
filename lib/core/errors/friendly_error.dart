import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../api/api_exception.dart';
import 'import_exception.dart';

/// Превращает техническую ошибку в короткий пользовательский текст.
/// Сырые детали (URL, SQL, PlatformException) в интерфейс не попадают.
String friendlyError(
  Object error, {
  String fallback = 'Не удалось выполнить действие. Попробуйте ещё раз.',
}) {
  if (error is ApiException) return error.message;
  if (error is ImportTooLargeException) return error.message;
  if (error is SocketException) {
    return 'Нет соединения с интернетом. Проверьте сеть и повторите.';
  }
  if (error is TimeoutException) {
    return 'Сервер не ответил вовремя. Попробуйте ещё раз.';
  }
  if (error is HandshakeException || error is TlsException) {
    return 'Не удалось установить защищённое соединение. Попробуйте ещё раз.';
  }
  if (error is PlatformException) {
    return switch (error.code) {
      'verify_failed' => 'Файл обновления не прошёл проверку. Скачайте его с GitHub Releases ещё раз.',
      'save_failed' => 'Не удалось сохранить файл. Попробуйте другое имя.',
      _ => fallback,
    };
  }
  if (error is FormatException) {
    final text = error.message.toLowerCase();
    if (text.contains('слишком больш')) {
      return 'Файл слишком большой. Уменьшите его и повторите.';
    }
    if (text.contains('версия')) {
      return 'Версия экспорта не поддерживается. Обновите приложение.';
    }
    if (text.contains('zip') ||
        text.contains('архив') ||
        text.contains('экспорт') ||
        text.contains('manifest')) {
      return 'Файл повреждён или имеет неподдерживаемый формат.';
    }
    return fallback;
  }

  final text = error.toString().toLowerCase();
  if (text.contains('socket') ||
      text.contains('clientexception') ||
      text.contains('connection') ||
      text.contains('failed host lookup')) {
    return 'Нет соединения с интернетом. Проверьте сеть и повторите.';
  }
  return fallback;
}
