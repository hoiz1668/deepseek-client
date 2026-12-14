import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/export/encrypted_export.dart';

void main() {
  const password = 'correct horse battery';
  // Маленькое число итераций только для теста: формат хранит его в заголовке.
  const iterations = 10000;

  test('шифрование и расшифровка возвращают исходные данные', () async {
    final service = EncryptedExport();
    final plain = Uint8List.fromList(
      utf8.encode('{"app":"Ownkey Chat","conversations":[]}'),
    );
    final encrypted = await service.encrypt(
      plain,
      password,
      iterations: iterations,
    );
    expect(utf8.decode(encrypted.sublist(0, 8)), EncryptedExport.magic);
    expect(encrypted, isNot(equals(plain)));

    final decrypted = await service.decrypt(encrypted, password);
    expect(decrypted, plain);
  });

  test('неверный пароль не расшифровывает файл', () async {
    final service = EncryptedExport();
    final encrypted = await service.encrypt(
      utf8.encode('secret'),
      password,
      iterations: iterations,
    );
    expect(
      () => service.decrypt(encrypted, 'wrong password'),
      throwsA(
        isA<EncryptedExportException>().having(
          (e) => e.error,
          'error',
          EncryptedExportError.badPassword,
        ),
      ),
    );
  });

  test('повреждённый шифротекст отклоняется', () async {
    final service = EncryptedExport();
    final encrypted = await service.encrypt(
      utf8.encode('secret'),
      password,
      iterations: iterations,
    );
    encrypted[encrypted.length - 20] ^= 0xFF;
    expect(
      () => service.decrypt(encrypted, password),
      throwsA(isA<EncryptedExportException>()),
    );
  });

  test('слишком короткий пароль отклоняется', () async {
    final service = EncryptedExport();
    expect(
      () => service.encrypt(utf8.encode('data'), 'short'),
      throwsA(
        isA<EncryptedExportException>().having(
          (e) => e.error,
          'error',
          EncryptedExportError.passwordTooShort,
        ),
      ),
    );
  });

  test('случайный мусор не распознаётся как .ownkey', () async {
    final service = EncryptedExport();
    expect(
      () => service.decrypt(Uint8List(200), password),
      throwsA(
        isA<EncryptedExportException>().having(
          (e) => e.error,
          'error',
          EncryptedExportError.corrupted,
        ),
      ),
    );
    final nonAsciiMagic = Uint8List.fromList(List<int>.filled(200, 0xff));
    expect(
      () => service.decrypt(nonAsciiMagic, password),
      throwsA(
        isA<EncryptedExportException>().having(
          (e) => e.error,
          'error',
          EncryptedExportError.corrupted,
        ),
      ),
    );
  });

  test('слишком большой .ownkey отклоняется до чтения в память', () async {
    final dir = await Directory.systemTemp.createTemp('ownkey-export-size');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/big.ownkey');
    final raf = await file.open(mode: FileMode.write);
    await raf.truncate(EncryptedExport.maxFileBytes + 1);
    await raf.close();
    final service = EncryptedExport();
    await expectLater(
      service.decryptFile(file, password),
      throwsA(
        isA<EncryptedExportException>().having(
          (e) => e.error,
          'error',
          EncryptedExportError.tooLarge,
        ),
      ),
    );
  });

  test('слишком большое число итераций отклоняется', () async {
    final service = EncryptedExport();
    expect(
      () => service.encrypt(
        utf8.encode('data'),
        password,
        iterations: EncryptedExport.maxIterations + 1,
      ),
      throwsArgumentError,
    );
  });

  test(
    'формат по умолчанию использует Argon2id и аутентифицирует заголовок',
    () async {
      final service = EncryptedExport();
      final plain = utf8.encode('{"app":"Ownkey Chat"}');
      final encrypted = await service.encrypt(plain, password);
      expect(encrypted[8], EncryptedExport.formatVersion);
      expect(
        utf8.decode(await service.decrypt(encrypted, password)),
        '{"app":"Ownkey Chat"}',
      );
      // Изменение заголовка (memory) должно ломать аутентификацию/AAD.
      final tampered = Uint8List.fromList(encrypted);
      tampered[12] ^= 0x01;
      expect(
        () => service.decrypt(tampered, password),
        throwsA(isA<EncryptedExportException>()),
      );
    },
  );
}
