import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../l10n/app_strings.dart';
import '../api/api_exception.dart';
import 'import_exception.dart';

/// Превращает техническую ошибку в короткий пользовательский текст.
/// Сырые детали (URL, SQL, PlatformException) в интерфейс не попадают.
String friendlyError(Object error, {String? fallback}) {
  final l10n = AppStrings.current;
  final effectiveFallback = fallback ?? l10n.t('error.generic');
  if (error is ApiException) return error.message;
  if (error is ImportTooLargeException) return error.message;
  if (error is SocketException) {
    return l10n.t('error.noConnection');
  }
  if (error is TimeoutException) {
    return l10n.t('error.timeout');
  }
  if (error is HandshakeException || error is TlsException) {
    return l10n.t('error.tls');
  }
  if (error is PlatformException) {
    return switch (error.code) {
      'verify_failed' => l10n.t('update.verificationFailed'),
      'save_failed' => l10n.t('error.saveFailed'),
      _ => effectiveFallback,
    };
  }
  if (error is FormatException) {
    final text = error.message.toLowerCase();
    if (text.contains('слишком больш') || text.contains('too large')) {
      return l10n.t('error.fileTooLarge');
    }
    if (text.contains('версия') || text.contains('version')) {
      return l10n.t('error.exportVersion');
    }
    if (text.contains('zip') ||
        text.contains('архив') ||
        text.contains('экспорт') ||
        text.contains('export') ||
        text.contains('manifest')) {
      return l10n.t('error.corruptFile');
    }
    return effectiveFallback;
  }

  final text = error.toString().toLowerCase();
  if (text.contains('socket') ||
      text.contains('clientexception') ||
      text.contains('connection') ||
      text.contains('failed host lookup')) {
    return l10n.t('error.noConnection');
  }
  return effectiveFallback;
}
