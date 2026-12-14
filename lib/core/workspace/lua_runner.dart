import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:lua_dardo_plus/lua.dart';

import 'interactive_run.dart';
import 'run_session_io.dart';
import 'script_runner.dart';

/// Lua 5.3 в чистом Dart. Код выполняется в отдельном изоляте, поэтому
/// бесконечный цикл можно остановить через [Isolate.kill].
class LuaRunner {
  static const int maxLogLines = 2000;
  static const int maxLogChars = 256 * 1024;
  static const int maxLineChars = 10000;

  Future<ScriptRunResult> run(
    String source, {
    String? filename,
    String? standardInput,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final started = DateTime.now();
    final receive = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(_luaEntry, <Object?>[
        source,
        filename ?? 'script.lua',
        const LineSplitter().convert(standardInput ?? ''),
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

  /// Интерактивная сессия: `io.read()`/`read()` ждут строку из консоли,
  /// `print` и `io.write` сразу попадают в вывод.
  void startSession(
    InteractiveRun session,
    String source, {
    String? filename,
    Duration maxDuration = const Duration(minutes: 30),
  }) {
    final args = <Object?>[
      source,
      filename ?? 'script.lua',
      session.outputPath,
      session.inputPath,
      session.stopPath,
      session.eofPath,
      session.resultPath,
      maxDuration.inMilliseconds,
    ];
    final errors = ReceivePort();
    Isolate.spawn(
          _luaSessionEntry,
          args,
          onError: errors.sendPort,
          errorsAreFatal: true,
        )
        .then((isolate) {
          session.attachStopHandler(() {
            isolate.kill(priority: Isolate.immediate);
          });
        })
        .catchError((Object error) {
          session.fail('Не удалось запустить Lua: $error');
        });
    errors.listen((message) {
      if (message is List && message.isNotEmpty) {
        session.fail('Lua: ${message.first}');
      }
    });
    session.done.whenComplete(errors.close);
  }
}

void _luaEntry(List<Object?> args) {
  final source = args[0] as String;
  final filename = args[1] as String;
  final stdinLines = (args[2] as List).cast<String>();
  final sendPort = args[3] as SendPort;
  final logs = <String>[];
  final partial = StringBuffer();
  var stdinIndex = 0;
  var outputChars = 0;
  var outputTruncated = false;

  void addLine(String line) {
    if (outputTruncated) return;
    final clipped = line.length > LuaRunner.maxLineChars
        ? line.substring(0, LuaRunner.maxLineChars)
        : line;
    if (outputChars + clipped.length > LuaRunner.maxLogChars) {
      outputTruncated = true;
      return;
    }
    outputChars += clipped.length;
    logs.add(clipped);
    if (logs.length > LuaRunner.maxLogLines) {
      logs.removeRange(0, logs.length - LuaRunner.maxLogLines);
    }
  }

  void writeText(String text) {
    if (outputTruncated) return;
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        addLine(partial.toString());
        partial.clear();
        if (outputTruncated) return;
      }
      final part = parts[i];
      final remaining = LuaRunner.maxLineChars - partial.length;
      if (remaining <= 0) {
        outputTruncated = true;
        return;
      }
      if (part.length > remaining) {
        partial.write(part.substring(0, remaining));
        outputTruncated = true;
        return;
      }
      partial.write(part);
    }
  }

  String? readLine() {
    if (stdinIndex >= stdinLines.length) return null;
    return stdinLines[stdinIndex++];
  }

  try {
    final state = _openSandboxedState();
    _installLuaIo(state, readLine, writeText);
    state.pushDartFunction((lua) {
      final count = lua.getTop();
      final parts = <String>[];
      for (var index = 1; index <= count; index++) {
        final value = lua.toStr(index) ?? '<${lua.typeName2(index)}>';
        parts.add(
          value.length > LuaRunner.maxLineChars
              ? value.substring(0, LuaRunner.maxLineChars)
              : value,
        );
      }
      writeText('${parts.join('\t')}\n');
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
    if (partial.isNotEmpty) {
      addLine(partial.toString());
      partial.clear();
    }
    if (callStatus != ThreadStatus.luaOk) {
      sendPort.send({
        'logs': logs,
        'error': state.toStr(-1) ?? 'Ошибка выполнения Lua.',
      });
      return;
    }
    if (outputTruncated) {
      sendPort.send({
        'logs': logs,
        'error': 'Выполнение остановлено: вывод превысил лимит.',
      });
      return;
    }
    sendPort.send({'logs': logs});
  } catch (error) {
    if (partial.isNotEmpty) logs.add(partial.toString());
    sendPort.send({'logs': logs, 'error': error.toString()});
  }
}

void _luaSessionEntry(List<Object?> args) {
  final source = args[0] as String;
  final filename = args[1] as String;
  final outputPath = args[2] as String;
  final inputPath = args[3] as String;
  final stopPath = args[4] as String;
  final eofPath = args[5] as String;
  final resultPath = args[6] as String;
  final maxDurationMs = args[7] as int;
  final started = DateTime.now();
  final reader = SyncLineReader(
    inputPath: inputPath,
    stopPath: stopPath,
    eofPath: eofPath,
  );

  String? error;
  var timedOut = false;
  try {
    final state = _openSandboxedState();
    _installLuaIo(
      state,
      reader.readLine,
      (text) => appendSessionText(outputPath, text),
    );
    state.pushDartFunction((lua) {
      final count = lua.getTop();
      final parts = <String>[];
      for (var index = 1; index <= count; index++) {
        final value = lua.toStr(index) ?? '<${lua.typeName2(index)}>';
        parts.add(
          value.length > LuaRunner.maxLineChars
              ? value.substring(0, LuaRunner.maxLineChars)
              : value,
        );
      }
      appendSessionText(outputPath, '${parts.join('\t')}\n');
      return 0;
    });
    state.setGlobal('print');

    final loadStatus = state.load(
      Uint8List.fromList(utf8.encode(source)),
      filename,
      null,
    );
    if (loadStatus != ThreadStatus.luaOk) {
      error = state.toStr(-1) ?? 'Ошибка синтаксиса Lua.';
    } else {
      final callStatus = state.pCall(0, 0, 0);
      if (callStatus != ThreadStatus.luaOk) {
        error = state.toStr(-1) ?? 'Ошибка выполнения Lua.';
      }
    }
  } catch (exception) {
    error = exception.toString();
  }
  final stopped = File(stopPath).existsSync();
  if (!stopped && error != null) {
    appendSessionText(outputPath, '$error\n');
  }
  writeSessionResult(resultPath, {
    'error': stopped ? null : error,
    'timedOut': timedOut,
    'stopped': stopped,
    'durationMs': DateTime.now().difference(started).inMilliseconds,
    'maxDurationMs': maxDurationMs,
  });
}

/// Создаёт Lua-state только с безопасными библиотеками.
///
/// `lua_dardo_plus` в `openLibs()` открывает `os` (включая `execute`,
/// `remove`, `rename`, `exit`, `getenv`), `package`/`require` и
/// `loadfile`/`dofile`, которые дают доступ к файловой системе и
/// системным командам в обход Workspace. Скрипты Ownkey должны работать
/// только с памятью, числами, строками, таблицами и нашим `io`/`print`,
/// поэтому опасные глобалы удаляем сразу после открытия библиотек.
LuaState _openSandboxedState() {
  final state = LuaState.newState();
  state.openLibs();

  for (final name in const ['loadfile', 'dofile', 'package', 'require']) {
    state.pushNil();
    state.setGlobal(name);
  }

  if (state.getGlobal('os') == LuaType.luaTable) {
    for (final name in const [
      'execute',
      'remove',
      'rename',
      'exit',
      'getenv',
      'tmpname',
    ]) {
      state.pushNil();
      state.setField(-2, name);
    }
  }
  state.pop(1);
  return state;
}

/// Добавляет в Lua `io.read`/`io.write`/`io.flush` и глобальный `read`.
///
/// Создаём таблицу `io` заново, чтобы в ней не осталось функций доступа к
/// файловой системе из стандартной библиотеки.
void _installLuaIo(
  LuaState state,
  String? Function() readLine,
  void Function(String text) write,
) {
  state.pushNil();
  state.setGlobal('io');
  state.newTable();
  state.pushValue(-1);
  state.setGlobal('io');
  int readFunction(LuaState lua) {
    final count = lua.getTop();
    if (count == 0) {
      final line = readLine();
      if (line == null) {
        lua.pushNil();
      } else {
        lua.pushString(line);
      }
      return 1;
    }
    var pushed = 0;
    for (var index = 1; index <= count; index++) {
      final format = (lua.toStr(index) ?? 'l').trim();
      switch (format) {
        case 'n':
        case '*n':
          final line = readLine();
          if (line == null) {
            lua.pushNil();
          } else {
            final value = double.tryParse(line.trim());
            if (value == null) {
              lua.pushNil();
            } else {
              lua.pushNumber(value);
            }
          }
          pushed++;
        case 'a':
        case '*a':
          final buffer = StringBuffer();
          while (true) {
            final line = readLine();
            if (line == null) break;
            buffer.writeln(line);
          }
          lua.pushString(buffer.toString());
          pushed++;
        default:
          final line = readLine();
          if (line == null) {
            lua.pushNil();
          } else {
            lua.pushString(line);
          }
          pushed++;
      }
    }
    return pushed;
  }

  int writeFunction(LuaState lua) {
    final count = lua.getTop();
    final buffer = StringBuffer();
    for (var index = 1; index <= count; index++) {
      final value = lua.toStr(index) ?? '';
      final remaining = LuaRunner.maxLineChars - buffer.length;
      if (remaining <= 0) break;
      buffer.write(
        value.length > remaining ? value.substring(0, remaining) : value,
      );
    }
    write(buffer.toString());
    return 0;
  }

  state.pushDartFunction(readFunction);
  state.setField(-2, 'read');
  state.pushDartFunction(writeFunction);
  state.setField(-2, 'write');
  state.pushDartFunction((lua) => 0);
  state.setField(-2, 'flush');
  state.pop(1);

  state.pushDartFunction(readFunction);
  state.setGlobal('read');
}
