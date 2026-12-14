import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_js/flutter_js.dart';

import 'interactive_run.dart';
import 'run_session_io.dart';

/// Результат запуска JavaScript в локальной песочнице.
class JsRunResult {
  const JsRunResult({
    this.logs = const [],
    this.error,
    this.timedOut = false,
    this.duration = Duration.zero,
  });

  final List<String> logs;
  final String? error;
  final bool timedOut;
  final Duration duration;

  bool get ok => error == null && !timedOut;
}

/// Запускает пользовательский JavaScript в QuickJS.
///
/// Код выполняется в отдельном изоляте, без fetch/XHR и без доступа к
/// Android API. Встроенный таймаут QuickJS прерывает бесконечные циклы.
class JsRunner {
  static const int maxSourceChars = 512 * 1024;
  static const int maxLogLines = 2000;
  static const int maxLogChars = 256 * 1024;
  static const int maxLineChars = 10000;
  static const int maxMemoryBytes = 32 * 1024 * 1024;

  Future<JsRunResult> run(
    String source, {
    Duration timeout = const Duration(seconds: 10),
    String? filename,
    String? standardInput,
  }) async {
    if (source.length > maxSourceChars) {
      return const JsRunResult(
        error: 'Скрипт слишком большой: максимум 512 КБ.',
      );
    }
    final started = DateTime.now();
    final stdinLines = const LineSplitter().convert(standardInput ?? '');
    try {
      final result = await Isolate.run(
        () =>
            _runInIsolate(source, timeout.inMilliseconds, filename, stdinLines),
      ).timeout(timeout + const Duration(seconds: 2));
      return JsRunResult(
        logs: result.logs,
        error: result.error,
        timedOut: result.timedOut,
        duration: DateTime.now().difference(started),
      );
    } on TimeoutException {
      return JsRunResult(
        timedOut: true,
        error: 'Выполнение остановлено по таймауту (${timeout.inSeconds} с).',
        duration: DateTime.now().difference(started),
      );
    } catch (error) {
      return JsRunResult(
        error: 'Не удалось запустить JavaScript: $error',
        duration: DateTime.now().difference(started),
      );
    }
  }

  /// Запускает интерактивную сессию: `readLine()`/`read()`/`prompt()`
  /// читают строки, введённые пользователем в консоли.
  void startSession(
    InteractiveRun session,
    String source, {
    String? filename,
    Duration maxDuration = const Duration(minutes: 30),
  }) {
    final args = <Object?>[
      source,
      filename ?? 'script.js',
      session.outputPath,
      session.inputPath,
      session.stopPath,
      session.eofPath,
      session.resultPath,
      maxDuration.inMilliseconds,
    ];
    final errors = ReceivePort();
    Isolate.spawn(
          _jsSessionEntry,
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
          session.fail('Не удалось запустить JavaScript: $error');
        });
    errors.listen((message) {
      if (message is List && message.isNotEmpty) {
        session.fail('JavaScript: ${message.first}');
      }
    });
    session.done.whenComplete(errors.close);
  }

  static JsRunResult _runInIsolate(
    String source,
    int timeoutMs,
    String? filename,
    List<String> stdinLines,
  ) {
    QuickJsRuntime2? runtime;
    try {
      runtime = QuickJsRuntime2(
        timeout: timeoutMs,
        memoryLimit: maxMemoryBytes,
      );
      runtime.evaluate(_prelude);
      runtime.evaluate('__ownkey.stdin = ${jsonEncode(stdinLines)};');
      final encoded = jsonEncode(source);
      final run = runtime.evaluate(
        '__ownkey.run($encoded);',
        sourceUrl: filename,
      );
      if (run.isError) {
        return JsRunResult(
          error: run.stringResult,
          timedOut: run.stringResult.toLowerCase().contains('interrupt'),
        );
      }
      final raw = runtime.evaluate('__ownkey.result();');
      final decoded = jsonDecode(raw.stringResult);
      final logs = <String>[];
      if (decoded is Map) {
        final rawLogs = decoded['logs'];
        if (rawLogs is List) {
          for (final line in rawLogs) {
            logs.add(line.toString());
            if (logs.length >= maxLogLines) break;
          }
        }
        final errors = decoded['errors'];
        if (errors is List && errors.isNotEmpty) {
          return JsRunResult(
            logs: logs,
            error: errors.join('\n'),
            timedOut: errors.join('\n').toLowerCase().contains('interrupt'),
          );
        }
        if (decoded['limitHit'] == true) {
          return JsRunResult(
            logs: logs,
            error: 'Выполнение остановлено: вывод превысил лимит.',
          );
        }
      }
      return JsRunResult(logs: logs);
    } catch (error) {
      final text = error.toString();
      return JsRunResult(
        error: text,
        timedOut: text.toLowerCase().contains('interrupt'),
      );
    } finally {
      runtime?.dispose();
    }
  }

  static const String _prelude = r'''
globalThis.__ownkey = {
  logs: [],
  errors: [],
  stdin: [],
  fmt: function (value) {
    try {
      if (typeof value === 'string') return value;
      if (value instanceof Error) {
        var head = (value.name || 'Error') + ': ' + (value.message || '');
        return value.stack ? head + '\n' + value.stack : head;
      }
      if (typeof value === 'undefined') return 'undefined';
      var json = JSON.stringify(value);
      return json === undefined ? String(value) : json;
    } catch (e) {
      return String(value);
    }
  },
  limitHit: false,
  logChars: 0,
  push: function (arguments) {
    if (this.limitHit) return;
    var parts = [];
    for (var i = 0; i < arguments.length; i++) {
      parts.push(this.fmt(arguments[i]));
    }
    var line = parts.join(' ');
    if (line.length > 10000) line = line.slice(0, 10000);
    if (this.logChars + line.length > 262144) {
      this.limitHit = true;
      return;
    }
    this.logChars += line.length;
    this.logs.push(line);
    if (this.logs.length > 2000) this.logs.shift();
  },
  readline: function () {
    if (!this.stdin.length) return null;
    return this.stdin.shift();
  },
  run: function (code) {
    try {
      (0, eval)(code);
    } catch (e) {
      this.errors.push(this.fmt(e));
    }
  },
  result: function () {
    return JSON.stringify({ logs: this.logs, errors: this.errors, limitHit: this.limitHit });
  }
};
globalThis.console = {
  log: function () { __ownkey.push(arguments); },
  info: function () { __ownkey.push(arguments); },
  warn: function () { __ownkey.push(arguments); },
  error: function () { __ownkey.push(arguments); },
  debug: function () { __ownkey.push(arguments); }
};
globalThis.readLine = function (prompt) {
  if (prompt) __ownkey.push([String(prompt)]);
  return __ownkey.readline();
};
globalThis.read = globalThis.readLine;
globalThis.prompt = function (message, defaultValue) {
  var line = readLine(message);
  if (line === null || line === undefined) {
    return defaultValue === undefined ? null : defaultValue;
  }
  return line;
};
''';

  static const String _sessionPrelude = r'''
globalThis.__ownkey = {
  logs: [],
  errors: [],
  fmt: function (value) {
    try {
      if (typeof value === 'string') return value;
      if (value instanceof Error) {
        var head = (value.name || 'Error') + ': ' + (value.message || '');
        return value.stack ? head + '\n' + value.stack : head;
      }
      if (typeof value === 'undefined') return 'undefined';
      var json = JSON.stringify(value);
      return json === undefined ? String(value) : json;
    } catch (e) {
      return String(value);
    }
  },
  limitHit: false,
  logChars: 0,
  emit: function (text) {
    if (this.limitHit) return;
    var value = String(text);
    if (value.length > 10000) value = value.slice(0, 10000);
    if (this.logChars + value.length > 262144) {
      this.limitHit = true;
      return;
    }
    this.logChars += value.length;
    sendMessage('ownkey_out', JSON.stringify(value));
  },
  push: function (arguments) {
    if (this.limitHit) return;
    var parts = [];
    for (var i = 0; i < arguments.length; i++) {
      parts.push(this.fmt(arguments[i]));
    }
    this.emit(parts.join(' ') + '\n');
  },
  readline: function () {
    var line = sendMessage('ownkey_in', 'null');
    if (line === null || line === undefined) return null;
    return String(line);
  },
  run: function (code) {
    try {
      (0, eval)(code);
    } catch (e) {
      this.errors.push(this.fmt(e));
    }
  },
  result: function () {
    return JSON.stringify({ logs: this.logs, errors: this.errors, limitHit: this.limitHit });
  }
};
globalThis.console = {
  log: function () { __ownkey.push(arguments); },
  info: function () { __ownkey.push(arguments); },
  warn: function () { __ownkey.push(arguments); },
  error: function () { __ownkey.push(arguments); },
  debug: function () { __ownkey.push(arguments); }
};
globalThis.readLine = function (prompt) {
  if (prompt) __ownkey.emit(String(prompt));
  return __ownkey.readline();
};
globalThis.read = globalThis.readLine;
globalThis.prompt = function (message, defaultValue) {
  var line = readLine(message);
  if (line === null || line === undefined) {
    return defaultValue === undefined ? null : defaultValue;
  }
  return line;
};
''';
}

void _jsSessionEntry(List<Object?> args) {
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
  QuickJsRuntime2? runtime;
  try {
    runtime = QuickJsRuntime2(memoryLimit: JsRunner.maxMemoryBytes);
    runtime.setupBridge('ownkey_out', (dynamic text) {
      appendSessionText(outputPath, text is String ? text : '$text');
    });
    runtime.setupBridge('ownkey_in', (dynamic _) => reader.readLine());
    runtime.evaluate(JsRunner._sessionPrelude);
    final run = runtime.evaluate(
      '__ownkey.run(${jsonEncode(source)});',
      sourceUrl: filename,
    );
    var error = run.isError ? run.stringResult : null;
    if (error == null) {
      final raw = runtime.evaluate('__ownkey.result();');
      final decoded = jsonDecode(raw.stringResult);
      if (decoded is Map) {
        final errors = decoded['errors'];
        if (errors is List && errors.isNotEmpty) {
          error = errors.join('\n');
        } else if (decoded['limitHit'] == true) {
          error = 'Выполнение остановлено: вывод превысил лимит.';
        }
      }
    }
    if (error != null) appendSessionText(outputPath, '$error\n');
    writeSessionResult(resultPath, {
      'error': error,
      'timedOut': error != null && error.toLowerCase().contains('interrupt'),
      'stopped': File(stopPath).existsSync(),
      'durationMs': DateTime.now().difference(started).inMilliseconds,
      'maxDurationMs': maxDurationMs,
    });
  } catch (error) {
    writeSessionResult(resultPath, {
      'error': error.toString(),
      'timedOut': false,
      'stopped': File(stopPath).existsSync(),
      'durationMs': DateTime.now().difference(started).inMilliseconds,
      'maxDurationMs': maxDurationMs,
    });
  } finally {
    runtime?.dispose();
  }
}
