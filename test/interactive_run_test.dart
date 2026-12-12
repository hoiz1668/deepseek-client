import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/script_runner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Lua-сессия читает ввод и дописывает вывод', () async {
    final base = await Directory.systemTemp.createTemp('ownkey-lua-session');
    try {
      final run = await ScriptRunnerRegistry.startSession(
        'local name = io.read()\nprint("hi", name)\n',
        path: 'main.lua',
        workingDirectory: base.path,
      );
      run.sendLine('Bob');
      final result = await run.done.timeout(const Duration(seconds: 10));
      expect(result.ok, isTrue);
      expect(run.currentText, contains('hi\tBob'));
      expect(result.logs, contains('hi\tBob'));
    } finally {
      if (await base.exists()) await base.delete(recursive: true);
    }
  });

  test('Lua-сессию можно остановить', () async {
    final base = await Directory.systemTemp.createTemp('ownkey-lua-stop');
    try {
      final run = await ScriptRunnerRegistry.startSession(
        'while true do end',
        path: 'loop.lua',
        workingDirectory: base.path,
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await run.stop();
      final result = await run.done.timeout(const Duration(seconds: 10));
      expect(result.stopped, isTrue);
      expect(result.ok, isFalse);
    } finally {
      if (await base.exists()) await base.delete(recursive: true);
    }
  });
}
