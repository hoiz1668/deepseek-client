import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

enum EncryptedExportError {
  badPassword,
  corrupted,
  passwordTooShort,
  empty,
  tooLarge,
}

class EncryptedExportException implements Exception {
  const EncryptedExportException(this.error, [this.details]);

  final EncryptedExportError error;
  final String? details;

  @override
  String toString() => 'EncryptedExportException($error)';
}

/// Шифрованный экспорт истории Ownkey (`.ownkey`).
///
/// Новый формат (version 2) использует Argon2id (memory-hard KDF) и
/// AES-256-GCM с заголовком в AAD:
///   `OWNKEY1\n` | version=2 | memory(4, BE) | iterations(4, BE) |
///   parallelism(4, BE) | salt(16) | nonce(12) | ciphertext | GCM tag(16)
///
/// Старый формат version 1 (PBKDF2-HMAC-SHA256, 210 000 итераций)
/// продолжает читаться для совместимости с ранее созданными файлами.
class EncryptedExport {
  static const String magic = 'OWNKEY1\n';
  static const int formatVersion = 2;
  static const int legacyFormatVersion = 1;
  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int tagLength = 16;

  // Параметры legacy v1 (PBKDF2).
  static const int defaultIterations = 210000;
  static const int minIterations = 10000;
  static const int maxIterations = 600000;

  // Параметры v2 (Argon2id). Значения в KiB и итерациях.
  static const int argon2MemoryKiB = 19456;
  static const int argon2Iterations = 2;
  static const int argon2Parallelism = 1;
  static const int maxArgon2MemoryKiB = 262144;
  static const int maxArgon2Iterations = 10;
  static const int maxArgon2Parallelism = 4;

  static const int minPasswordLength = 12;

  /// Верхняя граница размера `.ownkey`, читаемого целиком в память.
  /// Согласована с лимитом JSON-импорта (64 МБ).
  static const int maxFileBytes = 64 * 1024 * 1024;

  static const List<int> _magicBytes = [79, 87, 78, 75, 69, 89, 49, 10];

  static const int _legacyHeaderLength =
      8 + 1 + 4 + saltLength + nonceLength;
  static const int _headerLength = 8 + 1 + 4 + 4 + 4 + saltLength + nonceLength;

  final Random _random;

  EncryptedExport({Random? random}) : _random = random ?? Random.secure();

  /// Шифрует данные. По умолчанию используется Argon2id (version 2);
  /// явный [iterations] создаёт совместимый legacy-файл version 1
  /// (PBKDF2) — только для тестов/совместимости.
  Future<Uint8List> encrypt(
    List<int> plain,
    String password, {
    int? iterations,
  }) async {
    _checkPassword(password);
    final salt = _randomBytes(saltLength);
    final nonce = _randomBytes(nonceLength);
    if (iterations != null) {
      if (iterations < minIterations || iterations > maxIterations) {
        throw ArgumentError.value(iterations, 'iterations');
      }
      final header = BytesBuilder(copy: false)
        ..add(_magicBytes)
        ..addByte(legacyFormatVersion)
        ..add(_uint32(iterations))
        ..add(salt)
        ..add(nonce);
      final key = await _deriveLegacyKey(password, salt, iterations);
      final box = await AesGcm.with256bits().encrypt(
        plain,
        secretKey: key,
        nonce: nonce,
      );
      return Uint8List.fromList([
        ...header.toBytes(),
        ...box.cipherText,
        ...box.mac.bytes,
      ]);
    }
    final header = BytesBuilder(copy: false)
      ..add(_magicBytes)
      ..addByte(formatVersion)
      ..add(_uint32(argon2MemoryKiB))
      ..add(_uint32(argon2Iterations))
      ..add(_uint32(argon2Parallelism))
      ..add(salt)
      ..add(nonce);
    final headerBytes = header.toBytes();
    final key = await _deriveArgon2Key(
      password,
      salt,
      memoryKiB: argon2MemoryKiB,
      iterations: argon2Iterations,
      parallelism: argon2Parallelism,
    );
    final box = await AesGcm.with256bits().encrypt(
      plain,
      secretKey: key,
      nonce: nonce,
      aad: headerBytes,
    );
    return Uint8List.fromList([
      ...headerBytes,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  Future<Uint8List> decrypt(List<int> data, String password) async {
    if (data.length > maxFileBytes) {
      throw const EncryptedExportException(EncryptedExportError.tooLarge);
    }
    if (data.length < _legacyHeaderLength + tagLength) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    for (var i = 0; i < _magicBytes.length; i++) {
      if (data[i] != _magicBytes[i]) {
        throw const EncryptedExportException(EncryptedExportError.corrupted);
      }
    }
    final version = data[8];
    if (version == legacyFormatVersion) {
      return _decryptLegacy(data, password);
    }
    if (version == formatVersion) {
      return _decryptV2(data, password);
    }
    throw const EncryptedExportException(EncryptedExportError.corrupted);
  }

  Future<Uint8List> _decryptLegacy(List<int> data, String password) async {
    if (data.length < _legacyHeaderLength + tagLength) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final header = Uint8List.fromList(data.sublist(0, _legacyHeaderLength));
    final iterations = _readUint32(header, 9);
    if (iterations < minIterations || iterations > maxIterations) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final salt = header.sublist(13, 13 + saltLength);
    final nonce = header.sublist(13 + saltLength, _legacyHeaderLength);
    final cipherText = data.sublist(_legacyHeaderLength, data.length - tagLength);
    final mac = data.sublist(data.length - tagLength);
    final key = await _deriveLegacyKey(password, salt, iterations);
    return _decryptBox(cipherText, nonce, mac, key, null);
  }

  Future<Uint8List> _decryptV2(List<int> data, String password) async {
    if (data.length < _headerLength + tagLength) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final header = Uint8List.fromList(data.sublist(0, _headerLength));
    final memoryKiB = _readUint32(header, 9);
    final iterations = _readUint32(header, 13);
    final parallelism = _readUint32(header, 17);
    if (memoryKiB < 8 ||
        memoryKiB > maxArgon2MemoryKiB ||
        iterations < 1 ||
        iterations > maxArgon2Iterations ||
        parallelism < 1 ||
        parallelism > maxArgon2Parallelism ||
        memoryKiB < 8 * parallelism) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final salt = header.sublist(21, 21 + saltLength);
    final nonce = header.sublist(21 + saltLength, _headerLength);
    final cipherText = data.sublist(_headerLength, data.length - tagLength);
    final mac = data.sublist(data.length - tagLength);
    final SecretKey key;
    try {
      key = await _deriveArgon2Key(
        password,
        salt,
        memoryKiB: memoryKiB,
        iterations: iterations,
        parallelism: parallelism,
      );
    } catch (_) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    return _decryptBox(cipherText, nonce, mac, key, header);
  }

  Future<Uint8List> _decryptBox(
    List<int> cipherText,
    List<int> nonce,
    List<int> mac,
    SecretKey key,
    List<int>? aad,
  ) async {
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: aad ?? const <int>[],
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const EncryptedExportException(EncryptedExportError.badPassword);
    } catch (_) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
  }

  Future<File> encryptFile(
    File source,
    String password, {
    required String outputPath,
  }) async {
    final bytes = await source.readAsBytes();
    final encrypted = await encrypt(bytes, password);
    final file = File(outputPath);
    await file.writeAsBytes(encrypted, flush: true);
    return file;
  }

  Future<Uint8List> decryptFile(File source, String password) async {
    final length = await source.length();
    if (length == 0) {
      throw const EncryptedExportException(EncryptedExportError.empty);
    }
    if (length > maxFileBytes) {
      throw const EncryptedExportException(EncryptedExportError.tooLarge);
    }
    return decrypt(await source.readAsBytes(), password);
  }

  Future<SecretKey> _deriveLegacyKey(
    String password,
    List<int> salt,
    int iterations,
  ) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  Future<SecretKey> _deriveArgon2Key(
    String password,
    List<int> salt, {
    required int memoryKiB,
    required int iterations,
    required int parallelism,
  }) {
    final argon2 = Argon2id(
      memory: memoryKiB,
      iterations: iterations,
      parallelism: parallelism,
      hashLength: 32,
    );
    return argon2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  void _checkPassword(String password) {
    if (password.length < minPasswordLength) {
      throw const EncryptedExportException(
        EncryptedExportError.passwordTooShort,
      );
    }
  }

  Uint8List _randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }

  static Uint8List _uint32(int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.big);
    return data.buffer.asUint8List();
  }

  static int _readUint32(List<int> data, int offset) {
    return ByteData.sublistView(
      Uint8List.fromList(data),
      offset,
      offset + 4,
    ).getUint32(0, Endian.big);
  }
}
