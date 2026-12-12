import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/tools/client_tools.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';

void main() {
  late Directory root;
  late WorkspaceService workspace;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ownkey-tools-test');
    workspace = WorkspaceService(root: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('workspace_write, list, read и search работают вместе', () async {
    final written = await ClientTools.execute(
      'workspace_write',
      {'path': 'src/main.js', 'content': 'const answer = 42;\n'},
      workspace: workspace,
    );
    expect(written.ok, isTrue);

    final list = await ClientTools.execute(
      'workspace_list',
      const {},
      workspace: workspace,
    );
    expect(list.ok, isTrue);
    expect(list.content, contains('src/main.js'));

    final read = await ClientTools.execute(
      'workspace_read',
      {'path': 'src/main.js'},
      workspace: workspace,
    );
    expect(read.ok, isTrue);
    expect(read.content, contains('const answer = 42;'));

    final search = await ClientTools.execute(
      'workspace_search',
      {'query': 'answer'},
      workspace: workspace,
    );
    expect(search.ok, isTrue);
    expect(search.content, contains('src/main.js:1'));
  });

  test('workspace_write не выходит за пределы workspace', () async {
    final result = await ClientTools.execute(
      'workspace_write',
      {'path': '../escape.txt', 'content': 'x'},
      workspace: workspace,
    );
    expect(result.ok, isFalse);
    expect(await File('${root.parent.path}/escape.txt').exists(), isFalse);
  });

  test('workspace-инструмент без сервиса возвращает ошибку', () async {
    final result = await ClientTools.execute('workspace_list', const {});
    expect(result.ok, isFalse);
  });

  test('workspace_run отклоняет не-JS файлы', () async {
    await workspace.writeText('notes.txt', 'hello');
    final result = await ClientTools.execute(
      'workspace_run',
      {'path': 'notes.txt'},
      workspace: workspace,
    );
    expect(result.ok, isFalse);
  });
}
