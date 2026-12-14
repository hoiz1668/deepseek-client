import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Ошибка доступа к ключу базы. Отдельный тип нужен, чтобы не превращать
/// временный сбой Keystore в молчаливую генерацию нового ключа.
class DatabaseKeyUnavailable implements Exception {
  const DatabaseKeyUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ключ хранится в Android Keystore через flutter_secure_storage
/// (RSA OAEP + AES-GCM). Он не попадает в обычные настройки и логи.
///
/// Ключи API изолированы по провайдерам: `provider_key_<id>`. Старый
/// ключ DeepSeek (`deepseek_api_key`) прозрачно переносится в
/// `provider_key_deepseek` при первом чтении.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );

  static const String _legacyKey = 'deepseek_api_key';
  static const String _databaseKey = 'ownkey_database_key_v1';

  static String providerStorageKey(String providerId) =>
      'provider_key_$providerId';

  /// Для ключа БД отключаем resetOnError: иначе один сбой Keystore может
  /// удалить ключ, после чего приложение сгенерирует новый и потеряет доступ
  /// к уже зашифрованной истории.
  static const FlutterSecureStorage _databaseStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  final FlutterSecureStorage _storage;

  /// Ключ официального DeepSeek. Историческое имя метода сохранено.
  Future<String?> read() => readProvider('deepseek');

  Future<void> write(String apiKey) => writeProvider('deepseek', apiKey);

  Future<void> delete() => deleteProvider('deepseek');

  Future<bool> hasKey() async => (await read()) != null;

  Future<String?> readProvider(String providerId) async {
    try {
      final value = await _storage.read(key: providerStorageKey(providerId));
      if (value != null && value.trim().isNotEmpty) return value.trim();

      if (providerId == 'deepseek') {
        // Миграция со старой версии: ключ лежал в deepseek_api_key.
        final legacy = await _storage.read(key: _legacyKey);
        if (legacy != null && legacy.trim().isNotEmpty) {
          final trimmed = legacy.trim();
          try {
            await _storage.write(
              key: providerStorageKey('deepseek'),
              value: trimmed,
            );
            await _storage.delete(key: _legacyKey);
          } catch (_) {
            // Если запись не удалась, ключ всё равно уже прочитан.
          }
          return trimmed;
        }
      }
    } catch (_) {
      // Повреждённый/недоступный Keystore не должен ронять чат:
      // пользователь увидит онбординг и сможет ввести ключ заново.
    }
    return null;
  }

  Future<void> writeProvider(String providerId, String apiKey) async {
    await _storage.write(
      key: providerStorageKey(providerId),
      value: apiKey.trim(),
    );
  }

  Future<void> deleteProvider(String providerId) async {
    await _storage.delete(key: providerStorageKey(providerId));
    if (providerId == 'deepseek') {
      // Чистим и старый ключ, если миграция ещё не выполнялась.
      try {
        await _storage.delete(key: _legacyKey);
      } catch (_) {}
    }
  }

  Future<bool> hasAnyKey(Iterable<String> providerIds) async {
    for (final id in providerIds) {
      if (await readProvider(id) != null) return true;
    }
    return false;
  }

  /// Отдельный ключ для SQLCipher. Не зависит от API-ключа: удаление
  /// API-ключа не должно делать историю нечитаемой.
  ///
  /// [databaseExists] должен быть true, если на диске уже есть зашифрованная
  /// база. В этом случае отсутствие/повреждение ключа — фатальная ошибка,
  /// а не повод создать новый ключ и потерять историю.
  Future<String> databaseKey({bool databaseExists = false}) async {
    Object? readError;
    String? existing;

    try {
      existing = await _databaseStorage.read(key: _databaseKey);
    } catch (error) {
      readError = error;
    }

    if (existing != null && existing.length >= 64) return existing;

    if (databaseExists) {
      throw DatabaseKeyUnavailable(
        'Ключ локальной базы недоступен. История не будет удалена '
        'автоматически: не очищайте данные приложения, пока не сделаете '
        'резервную копию. Причина: ${readError ?? 'ключ не найден'}',
      );
    }

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final key = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await _databaseStorage.write(key: _databaseKey, value: key);
    return key;
  }
}
