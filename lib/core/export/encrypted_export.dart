import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

enum EncryptedExportError { badPassword, corrupted, passwordTooShort, empty }

class EncryptedExportException implements Exception {
  const EncryptedExportException(this.error, [this.details]);

  final EncryptedExportError error;
  final String? details;

  @override
  String toString() => 'EncryptedExportException($error)';
}

/// Шифрованный экспорт истории Ownkey (`.ownkey`).
///
/// Формат файла:
///   `OWNKEY1\n` | version(1) | iterations(4, BE) | salt(16) |
///   nonce(12) | ciphertext | GCM tag(16)
///
/// Ключ выводится из пароля через PBKDF2-HMAC-SHA256 (210 000 итераций),
/// данные шифруются AES-256-GCM. Пароль и история не покидают устройство.
class EncryptedExport {
  static const String magic = 'OWNKEY1\n';
  static const int formatVersion = 1;
  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int tagLength = 16;
  static const int defaultIterations = 210000;
  static const int minIterations = 10000;
  static const int maxIterations = 1000000;
  static const int minPasswordLength = 8;

  static const int _headerLength =
      // magic + version + iterations + salt + nonce
      8 + 1 + 4 + saltLength + nonceLength;

  final Random _random;

  EncryptedExport({Random? random}) : _random = random ?? Random.secure();

  Future<Uint8List> encrypt(
    List<int> plain,
    String password, {
    int iterations = defaultIterations,
  }) async {
    _checkPassword(password);
    final salt = _randomBytes(saltLength);
    final nonce = _randomBytes(nonceLength);
    final key = await _deriveKey(password, salt, iterations);
    final box = await AesGcm.with256bits().encrypt(
      plain,
      secretKey: key,
      nonce: nonce,
    );
    final out = BytesBuilder(copy: false);
    out.add(ascii.encode(magic));
    out.addByte(formatVersion);
    out.add(_uint32(iterations));
    out.add(salt);
    out.add(nonce);
    out.add(box.cipherText);
    out.add(box.mac.bytes);
    return out.toBytes();
  }

  Future<Uint8List> decrypt(List<int> data, String password) async {
    if (data.length < _headerLength + tagLength) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final header = Uint8List.fromList(data.sublist(0, _headerLength));
    if (ascii.decode(header.sublist(0, 8)) != magic) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final version = header[8];
    if (version != formatVersion) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final iterations = _readUint32(header, 9);
    if (iterations < minIterations || iterations > maxIterations) {
      throw const EncryptedExportException(EncryptedExportError.corrupted);
    }
    final salt = header.sublist(13, 13 + saltLength);
    final nonce = header.sublist(13 + saltLength, _headerLength);
    final cipherText = data.sublist(_headerLength, data.length - tagLength);
    final mac = data.sublist(data.length - tagLength);

    final key = await _deriveKey(password, salt, iterations);
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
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
    if (await source.length() == 0) {
      throw const EncryptedExportException(EncryptedExportError.empty);
    }
    return decrypt(await source.readAsBytes(), password);
  }

  Future<SecretKey> _deriveKey(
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
