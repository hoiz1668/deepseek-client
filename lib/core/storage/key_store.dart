import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Ключ хранится в Android Keystore через EncryptedSharedPreferences.
/// Он не попадает в обычные настройки, логи и резервные копии.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'deepseek_api_key';

  final FlutterSecureStorage _storage;

  Future<String?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  Future<void> write(String apiKey) =>
      _storage.write(key: _key, value: apiKey.trim());

  Future<void> delete() => _storage.delete(key: _key);

  Future<bool> hasKey() async => (await read()) != null;
}
