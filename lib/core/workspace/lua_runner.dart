import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:lua_dardo_plus/lua.dart';

import 'script_runner.dart';

/// Lua 5.3 в чистом Dart. Код выполняется в отдельном изоляте, поэтому
/// бесконечный цикл можно остановить через [Isolate.kill].
class LuaRunner {
  static const int maxLogLines = 2000;

  Future<ScriptRunResult> run(
    String source, {
    String? filename,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final started = DateTime.now();
    final receive = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(_luaEntry, <Object?>[
        source,
        filename ?? 'script.lua',
        receive.sendPort,
      ]);
      final message = await receive.first.timeout(
        timeout + const Duration(seconds: 2),
      );
      if (message is! Map) {
        return ScriptRunResult(
          language: ScriptLanguage.lua,
          error: 'Lua вернул некорректный результат.',
          duration: DateTime.now().difference(started),
        );
      }
      final rawLogs = message['logs'];
      final logs = rawLogs is List
          ? rawLogs.map((line) => line.toString()).toList(growable: false)
          : const <String>[];
      return ScriptRunResult(
        language: ScriptLanguage.lua,
        logs: logs,
        error: message['error'] as String?,
        duration: DateTime.now().difference(started),
      );
    } on TimeoutException {
      isolate?.kill(priority: Isolate.immediate);
      return ScriptRunResult(
        language: ScriptLanguage.lua,
        timedOut: true,
        error:
            'Выполнение остановлено по таймауту '
            '(${timeout.inSeconds} с).',
        duration: DateTime.now().difference(started),
      );
    } catch (error) {
      return ScriptRunResult(
        language: ScriptLanguage.lua,
        error: 'Не удалось запустить Lua: $error',
        duration: DateTime.now().difference(started),
      );
    } finally {
      receive.close();
    }
  }
}

void _luaEntry(List<Object?> args) {
  final source = args[0] as String;
  final filename = args[1] as String;
  final sendPort = args[2] as SendPort;
  final logs = <String>[];

  try {
    final state = LuaState.newState();
    state.openLibs();
    state.pushDartFunction((lua) {
      final count = lua.getTop();
      final parts = <String>[];
      for (var index = 1; index <= count; index++) {
        final value = lua.toStr(index);
        parts.add(value ?? '<${lua.typeName2(index)}>');
      }
      logs.add(parts.join('\t'));
      if (logs.length > LuaRunner.maxLogLines) {
        logs.removeRange(0, logs.length - LuaRunner.maxLogLines);
      }
      return 0;
    });
    state.setGlobal('print');

    final loadStatus = state.load(
      Uint8List.fromList(utf8.encode(source)),
      filename,
      null,
    );
    if (loadStatus != ThreadStatus.luaOk) {
      sendPort.send({
        'logs': logs,
        'error': state.toStr(-1) ?? 'Ошибка синтаксиса Lua.',
      });
      return;
    }
    final callStatus = state.pCall(0, 0, 0);
    if (callStatus != ThreadStatus.luaOk) {
      sendPort.send({
        'logs': logs,
        'error': state.toStr(-1) ?? 'Ошибка выполнения Lua.',
      });
      return;
    }
    sendPort.send({'logs': logs});
  } catch (error) {
    sendPort.send({'logs': logs, 'error': error.toString()});
  }
}
