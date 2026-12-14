import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Результат X25519-обмена: короткий код для сверки и ключ AES-256-GCM.
class LanSessionKeys {
  const LanSessionKeys({required this.sasCode, required this.encryptionKey});

  /// Восьмизначный код. Пользователи сверяют его на двух устройствах:
  /// при попытке MITM коды будут разными.
  final String sasCode;
  final SecretKey encryptionKey;
}

/// Эпhemeral-ключ X25519 для одного сеанса синхронизации.
class LanKeyExchange {
  LanKeyExchange._(this._algorithm, this._keyPair, this.publicKey);

  static const int publicKeyLength = 32;
  static const int nonceLength = 12;

  static final X25519 _x25519 = X25519();

  final X25519 _algorithm;
  final SimpleKeyPair _keyPair;
  final Uint8List publicKey;

  static Future<LanKeyExchange> create({Random? random}) async {
    // X25519.newKeyPair использует Random.secure внутри cryptography;
    // параметр оставлен для тестов и совместимости API.
    final pair = await _x25519.newKeyPair();
    final public = await pair.extractPublicKey();
    return LanKeyExchange._(_x25519, pair, Uint8List.fromList(public.bytes));
  }

  /// Завершает обмен и выводит сеансовые ключи.
  Future<LanSessionKeys> complete(List<int> remotePublicKey) async {
    if (remotePublicKey.length != publicKeyLength) {
      throw const FormatException('Некорректный публичный ключ X25519');
    }
    final remote = SimplePublicKey(
      List<int>.from(remotePublicKey),
      type: KeyPairType.x25519,
    );
    final shared = await _algorithm.sharedSecretKey(
      keyPair: _keyPair,
      remotePublicKey: remote,
    );
    final sharedBytes = await shared.extractBytes();
    // RFC 7748 §6.1: all-zero shared secret означает low-order точку или
    // нулевой публичный ключ. Такой обмен не даёт секрета — отклоняем.
    var allZero = true;
    for (final byte in sharedBytes) {
      if (byte != 0) {
        allZero = false;
        break;
      }
    }
    if (sharedBytes.length != publicKeyLength || allZero) {
      throw const FormatException('Некорректный общий секрет X25519');
    }
    final salt = _orderedSalt(publicKey, remotePublicKey);

    final sasKey = await Hkdf(hmac: Hmac.sha256(), outputLength: 8).deriveKey(
      secretKey: SecretKey(sharedBytes),
      nonce: salt,
      info: utf8.encode('ownkey-lan-sas-v1'),
    );
    final sasBytes = await sasKey.extractBytes();
    final value =
        ((sasBytes[0] << 24) |
            (sasBytes[1] << 16) |
            (sasBytes[2] << 8) |
            sasBytes[3]) &
        0x7fffffff;
    final code = (value % 100000000).toString().padLeft(8, '0');

    final encryptionKey = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(
          secretKey: SecretKey(sharedBytes),
          nonce: salt,
          info: utf8.encode('ownkey-lan-data-v1'),
        );
    return LanSessionKeys(sasCode: code, encryptionKey: encryptionKey);
  }

  /// Соль не зависит от того, кто клиент, а кто сервер.
  static Uint8List _orderedSalt(List<int> a, List<int> b) {
    final left = Uint8List.fromList(a);
    final right = Uint8List.fromList(b);
    for (var i = 0; i < left.length && i < right.length; i++) {
      if (left[i] != right[i]) {
        return left[i] < right[i]
            ? Uint8List.fromList([...left, ...right])
            : Uint8List.fromList([...right, ...left]);
      }
    }
    return Uint8List.fromList([...left, ...right]);
  }
}

/// Шифрует и расшифровывает отдельные кадры после подтверждения кода.
///
/// Каждый кадр привязан к направлению и порядковому номеру через AAD:
/// перестановка, пропуск или отражение кадров отклоняются. Для двух
/// направлений используются разные значения [sendDirection]/[receiveDirection]
/// (например, `sender`/`receiver` на одной стороне и наоборот).
class LanFrameCipher {
  LanFrameCipher(
    this.key, {
    Random? random,
    String sendDirection = 'self',
    String receiveDirection = 'self',
  }) : _random = random ?? Random.secure(),
       _sendDirection = sendDirection,
       _receiveDirection = receiveDirection;

  final SecretKey key;
  final Random _random;
  final String _sendDirection;
  final String _receiveDirection;
  int _sendSeq = 0;
  int _receiveSeq = 0;

  List<int> _aad(String direction, int seq) =>
      utf8.encode('ownkey-lan-frame-v1:$direction:$seq');

  /// Возвращает nonce (12 байт) + ciphertext + GCM tag (16 байт).
  Future<Uint8List> seal(List<int> plain) async {
    final nonce = Uint8List(LanKeyExchange.nonceLength);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = _random.nextInt(256);
    }
    final seq = _sendSeq++;
    final box = await AesGcm.with256bits().encrypt(
      plain,
      secretKey: key,
      nonce: nonce,
      aad: _aad(_sendDirection, seq),
    );
    return Uint8List.fromList([...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<Uint8List> open(List<int> frame) async {
    const overhead = LanKeyExchange.nonceLength + 16;
    if (frame.length < overhead) {
      throw const FormatException('Слишком короткий кадр');
    }
    final nonce = frame.sublist(0, LanKeyExchange.nonceLength);
    final cipherText = frame.sublist(
      LanKeyExchange.nonceLength,
      frame.length - 16,
    );
    final mac = frame.sublist(frame.length - 16);
    final seq = _receiveSeq;
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: _aad(_receiveDirection, seq),
      );
      _receiveSeq++;
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const FormatException('Кадр не прошёл проверку подлинности');
    }
  }
}
