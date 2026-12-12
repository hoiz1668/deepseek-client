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

    expect(keysA.sasCode, hasLength(6));
    expect(keysA.sasCode, keysB.sasCode);
    expect(
      await keysA.encryptionKey.extractBytes(),
      await keysB.encryptionKey.extractBytes(),
    );
  });

  test('кадр шифруется и расшифровывается, подмена отклоняется', () async {
    final a = await LanKeyExchange.create();
    final b = await LanKeyExchange.create();
    final keys = await a.complete(b.publicKey);
    final cipher = LanFrameCipher(keys.encryptionKey);
    final sealed = await cipher.seal(utf8.encode('hello lan'));
    expect(utf8.decode(await cipher.open(sealed)), 'hello lan');

    sealed[sealed.length - 1] ^= 0xFF;
    expect(() => cipher.open(sealed), throwsFormatException);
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
      confirmCode: (code) async {
        receiverCode = code;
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
      confirmCode: (code) async {
        senderCode = code;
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
      confirmCode: (_) async => false,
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
      confirmCode: (_) async => true,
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
