import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_js/flutter_js.dart';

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

  Future<JsRunResult> run(
    String source, {
    Duration timeout = const Duration(seconds: 10),
    String? filename,
  }) async {
    if (source.length > maxSourceChars) {
      return const JsRunResult(
        error: 'Скрипт слишком большой: максимум 512 КБ.',
      );
    }
    final started = DateTime.now();
    try {
      final result = await Isolate.run(
        () => _runInIsolate(source, timeout.inMilliseconds, filename),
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

  static JsRunResult _runInIsolate(
    String source,
    int timeoutMs,
    String? filename,
  ) {
    QuickJsRuntime2? runtime;
    try {
      runtime = QuickJsRuntime2(timeout: timeoutMs);
      runtime.evaluate(_prelude);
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
  push: function (arguments) {
    var parts = [];
    for (var i = 0; i < arguments.length; i++) {
      parts.push(this.fmt(arguments[i]));
    }
    this.logs.push(parts.join(' '));
    if (this.logs.length > 2000) this.logs.shift();
  },
  run: function (code) {
    try {
      (0, eval)(code);
    } catch (e) {
      this.errors.push(this.fmt(e));
    }
  },
  result: function () {
    return JSON.stringify({ logs: this.logs, errors: this.errors });
  }
};
globalThis.console = {
  log: function () { __ownkey.push(arguments); },
  info: function () { __ownkey.push(arguments); },
  warn: function () { __ownkey.push(arguments); },
  error: function () { __ownkey.push(arguments); },
  debug: function () { __ownkey.push(arguments); }
};
''';
}
