import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/sync/lan_crypto.dart';
import 'package:ownkey/core/sync/lan_sync_service.dart';

void main() {
  test('X25519 даёт одинаковый код и ключ на обеих сторонах', () async {
    final a = await LanKeyExchange.create();
    final b = await LanKeyExchange.create();
    final keysA = await a.complete(b.publicKey);
    final keysB = await b.complete(a.publicKey);

    expect(keysA.sasCode, hasLength(8));
    expect(keysA.sasCode, keysB.sasCode);
    expect(
      await keysA.encryptionKey.extractBytes(),
      await keysB.encryptionKey.extractBytes(),
    );
  });

  test('X25519 отклоняет нулевой публичный ключ (all-zero secret)', () async {
    final a = await LanKeyExchange.create();
    await expectLater(
      a.complete(List<int>.filled(32, 0)),
      throwsA(isA<Exception>()),
    );
  });

  test('кадр шифруется и расшифровывается, подмена отклоняется', () async {
    final a = await LanKeyExchange.create();
    final b = await LanKeyExchange.create();
    final keys = await a.complete(b.publicKey);
    final sender = LanFrameCipher(
      keys.encryptionKey,
      sendDirection: 'sender',
      receiveDirection: 'receiver',
    );
    final receiver = LanFrameCipher(
      keys.encryptionKey,
      sendDirection: 'receiver',
      receiveDirection: 'sender',
    );
    final sealed = await sender.seal(utf8.encode('hello lan'));
    expect(utf8.decode(await receiver.open(sealed)), 'hello lan');

    // Повтор кадра с тем же порядковым номером отклоняется.
    expect(() => receiver.open(sealed), throwsFormatException);

    final second = await sender.seal(utf8.encode('second'));
    second[second.length - 1] ^= 0xFF;
    expect(() => receiver.open(second), throwsFormatException);
  });

  test('полный цикл отправки и приёма по localhost', () async {
    final payload = utf8.encode(
      '{"app":"Ownkey Chat","format":1,"conversations":[]}',
    );
    var port = 0;
    String? receiverCode;
    String? senderCode;
    final receiver = LanReceiver.receive(
      deviceName: 'receiver',
      advertise: false,
      onListening: (value) => port = value,
      confirmCode: (code, peerLabel) async {
        receiverCode = code;
        expect(peerLabel, contains('sender'));
        return true;
      },
      importExport: (file) async {
        expect(await file.readAsBytes(), payload);
        return 4;
      },
    );

    while (port == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final sender = LanSender.send(
      peer: LanPeer(
        id: 'peer',
        name: 'receiver',
        host: '127.0.0.1',
        port: port,
      ),
      deviceName: 'sender',
      confirmCode: (code, peerLabel) async {
        senderCode = code;
        expect(peerLabel, contains('receiver'));
        return true;
      },
      createExport: () async {
        final file = File('${Directory.systemTemp.path}/ownkey_lan_test.json');
        await file.writeAsBytes(payload);
        return file;
      },
    );

    final result = await receiver;
    final sent = await sender;
    expect(result.imported, 4);
    expect(sent.imported, 4);
    expect(receiverCode, isNotNull);
    expect(receiverCode, senderCode);
  });

  test('отказ от кода останавливает передачу', () async {
    var port = 0;
    final receiver = LanReceiver.receive(
      deviceName: 'receiver',
      advertise: false,
      onListening: (value) => port = value,
      confirmCode: (_, _) async => false,
      importExport: (_) async => 0,
    );
    final receiverExpectation = expectLater(
      receiver,
      throwsA(isA<LanSyncException>()),
    );
    while (port == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final sender = LanSender.send(
      peer: LanPeer(
        id: 'peer',
        name: 'receiver',
        host: '127.0.0.1',
        port: port,
      ),
      deviceName: 'sender',
      confirmCode: (_, _) async => true,
      createExport: () async => throw StateError('не должен вызываться'),
    );

    final senderExpectation = expectLater(
      sender,
      throwsA(isA<LanSyncException>()),
    );

    await senderExpectation;
    await receiverExpectation;
  });
}
