import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Ключ хранится в Android Keystore через flutter_secure_storage
/// (RSA OAEP + AES-GCM). Он не попадает в обычные настройки и логи.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'deepseek_api_key';
  static const String _databaseKey = 'deepchat_database_key_v1';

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
  Future<String> databaseKey() async {
    final existing = await _storage.read(key: _databaseKey);
    if (existing != null && existing.length >= 64) return existing;

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final key = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await _storage.write(key: _databaseKey, value: key);
    return key;
  }
}
