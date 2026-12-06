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
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );

  static const String _key = 'deepseek_api_key';
  static const String _databaseKey = 'deepchat_database_key_v1';

  /// Для ключа БД отключаем resetOnError: иначе один сбой Keystore может
  /// удалить ключ, после чего приложение сгенерирует новый и потеряет доступ
  /// к уже зашифрованной истории.
  static const FlutterSecureStorage _databaseStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  final FlutterSecureStorage _storage;

  Future<String?> read() async {
    try {
      final value = await _storage.read(key: _key);
      if (value == null || value.trim().isEmpty) return null;
      return value.trim();
    } catch (_) {
      // Повреждённый/недоступный Keystore не должен ронять чат:
      // пользователь увидит онбординг и сможет ввести ключ заново.
      return null;
    }
  }

  Future<void> write(String apiKey) =>
      _storage.write(key: _key, value: apiKey.trim());

  Future<void> delete() => _storage.delete(key: _key);

  Future<bool> hasKey() async => (await read()) != null;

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
