import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';

void main() {
  late Directory root;
  late WorkspaceService workspace;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ownkey-workspace-test');
    workspace = WorkspaceService(root: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('пишет, читает и перечисляет вложенные файлы', () async {
    await workspace.writeText('src/main.js', 'console.log("hi");\n');

    expect(await workspace.readText('src/main.js'), 'console.log("hi");\n');
    final entries = await workspace.list();
    expect(entries.map((entry) => entry.path), contains('src/main.js'));
    expect(entries.single.size, greaterThan(0));
  });

  test('запрещает выход за пределы workspace', () async {
    expect(
      () => workspace.writeText('../evil.txt', 'x'),
      throwsA(isA<WorkspaceException>()),
    );
    expect(
      () => workspace.readText('/etc/passwd'),
      throwsA(isA<WorkspaceException>()),
    );
    expect(
      () => workspace.writeText('src/../../evil.txt', 'x'),
      throwsA(isA<WorkspaceException>()),
    );
  });

  test('переименовывает и удаляет файл', () async {
    await workspace.writeText('old.txt', 'text');
    await workspace.rename('old.txt', 'new.txt');

    expect(await workspace.readText('new.txt'), 'text');
    expect((await workspace.list()).map((entry) => entry.path), ['new.txt']);

    await workspace.delete('new.txt');
    expect(await workspace.list(), isEmpty);
  });

  test('ищет по строкам и возвращает номера строк', () async {
    await workspace.writeText('a.js', 'first\nfind me\nlast');
    await workspace.writeText('b.txt', 'nothing here');

    final matches = await workspace.search('find');
    expect(matches, hasLength(1));
    expect(matches.single.path, 'a.js');
    expect(matches.single.line, 2);
  });

  test('не принимает бинарные файлы в редактор', () async {
    await File('${root.path}/binary.bin').writeAsBytes([0, 1, 2, 3]);
    expect(
      () => workspace.readText('binary.bin'),
      throwsA(isA<WorkspaceException>()),
    );
  });

  test('поиск ограничивает длину запроса и строку результата', () async {
    await workspace.writeText('a.txt', 'x' * 1000);
    expect(
      () => workspace.search('x' * (WorkspaceService.maxSearchQueryChars + 1)),
      throwsA(isA<WorkspaceException>()),
    );
    final matches = await workspace.search('x');
    expect(matches, hasLength(1));
    expect(matches.single.text.length, WorkspaceService.maxSearchLineChars + 1);
    expect(matches.single.text.endsWith('…'), isTrue);
  });

  test('не читает файлы через symlink за пределами workspace', () async {
    final outside = await Directory.systemTemp.createTemp('ownkey-outside');
    addTearDown(() async {
      if (await outside.exists()) await outside.delete(recursive: true);
    });
    final secret = File('${outside.path}/secret.txt');
    await secret.writeAsString('top secret');
    final link = Link('${root.path}/leak.txt');
    try {
      await link.create(secret.path);
    } on FileSystemException {
      // На Windows без прав на symlink проверка невозможна; на Android/Linux
      // и в CI тест выполняется.
      return;
    }

    expect((await workspace.list()).map((entry) => entry.path), isEmpty);
    expect(
      () => workspace.readText('leak.txt'),
      throwsA(isA<WorkspaceException>()),
    );
    expect(
      () => workspace.writeText('leak.txt', 'overwrite'),
      throwsA(isA<WorkspaceException>()),
    );
  });
}
