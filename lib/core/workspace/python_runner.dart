import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:serious_python/serious_python.dart';

import 'script_runner.dart';

/// Python 3 через встроенный CPython (serious_python).
///
/// Пользовательский код выполняется в фоновом Python-потоке. Обёртка
/// перенаправляет stdout/stderr в файл результата, поэтому Flutter UI не
/// блокируется, а вывод можно показать в консоли.
class PythonRunner {
  static Future<void> _tail = Future<void>.value();
  static Future<void>? _ready;

  static const int maxLogLines = 2000;

  Future<ScriptRunResult> run(
    String source, {
    String? filename,
    String? workingDirectory,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final completer = Completer<ScriptRunResult>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(
          await _runNow(
            source,
            filename: filename,
            workingDirectory: workingDirectory,
            timeout: timeout,
          ),
        );
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<ScriptRunResult> _runNow(
    String source, {
    String? filename,
    String? workingDirectory,
    required Duration timeout,
  }) async {
    if (!Platform.isAndroid) {
      return const ScriptRunResult(
        language: ScriptLanguage.python,
        error: 'Python доступен только на Android.',
      );
    }

    final started = DateTime.now();
    File? resultFile;
    try {
      await _ensureReady();
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/python_runs');
      await directory.create(recursive: true);
      final id =
          '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
      resultFile = File('${directory.path}/$id.json');
      final scriptFile = filename ?? 'script.py';
      final wrapper = buildPythonWrapper(
        source: source,
        resultPath: resultFile.path,
        filename: scriptFile,
        workingDirectory: workingDirectory,
        timeout: timeout,
      );

      final runError = await SeriousPython.runProgram(
        '',
        script: wrapper,
        sync: false,
        modulePaths: [
          if (workingDirectory != null && workingDirectory.isNotEmpty)
            workingDirectory,
        ],
        environmentVariables: const {'PYTHONIOENCODING': 'utf-8'},
      );
      if (runError != null) {
        return ScriptRunResult(
          language: ScriptLanguage.python,
          error: 'Python не запустился: $runError',
          duration: DateTime.now().difference(started),
        );
      }

      // Первый запуск распаковывает stdlib и инициализирует интерпретатор,
      // поэтому ждём дольше самого таймаута скрипта.
      final deadline = DateTime.now().add(
        timeout + const Duration(seconds: 25),
      );
      while (DateTime.now().isBefore(deadline)) {
        if (await resultFile.exists()) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!await resultFile.exists()) {
        return ScriptRunResult(
          language: ScriptLanguage.python,
          timedOut: true,
          error: 'Python не ответил за отведённое время.',
          duration: DateTime.now().difference(started),
        );
      }

      final decoded = jsonDecode(await resultFile.readAsString());
      if (decoded is! Map) {
        return ScriptRunResult(
          language: ScriptLanguage.python,
          error: 'Python вернул некорректный результат.',
          duration: DateTime.now().difference(started),
        );
      }
      final rawLogs = decoded['logs'];
      final logs = rawLogs is List
          ? rawLogs.map((line) => line.toString()).take(maxLogLines).toList()
          : const <String>[];
      final timedOut = decoded['timedOut'] == true;
      final error = decoded['error'] as String?;
      return ScriptRunResult(
        language: ScriptLanguage.python,
        logs: logs,
        error: timedOut
            ? 'Выполнение остановлено по таймауту '
                  '(${timeout.inSeconds} с).'
            : error,
        timedOut: timedOut,
        duration: DateTime.now().difference(started),
      );
    } on MissingPluginException {
      return ScriptRunResult(
        language: ScriptLanguage.python,
        error: 'Python-рантайм не подключён к этой сборке.',
        duration: DateTime.now().difference(started),
      );
    } catch (error) {
      return ScriptRunResult(
        language: ScriptLanguage.python,
        error: 'Не удалось запустить Python: $error',
        duration: DateTime.now().difference(started),
      );
    } finally {
      if (resultFile != null) {
        try {
          await resultFile.delete();
        } catch (_) {}
      }
    }
  }

  static Future<void> _ensureReady() async {
    final existing = _ready;
    if (existing != null) return existing;
    try {
      final future = SeriousPython.prepareApp().then<void>((_) {});
      _ready = future;
      await future;
    } catch (_) {
      _ready = null;
      rethrow;
    }
  }
}

/// Собирает Python-обёртку. Вынесено отдельно, чтобы можно было тестировать
/// экранирование пользовательского кода без запуска интерпретатора.
@visibleForTesting
String buildPythonWrapper({
  required String source,
  required String resultPath,
  required String filename,
  String? workingDirectory,
  required Duration timeout,
}) {
  final buffer = StringBuffer()
    ..writeln('import sys, os, io, json, time, traceback, threading')
    ..writeln()
    ..writeln('_result_path = ${jsonEncode(resultPath)}')
    ..writeln('_working_directory = ${jsonEncode(workingDirectory ?? '')}')
    ..writeln('_code = ${jsonEncode(source)}')
    ..writeln('_filename = ${jsonEncode(filename)}')
    ..writeln('_timeout_ms = ${timeout.inMilliseconds}')
    ..writeln('_max_log_lines = ${PythonRunner.maxLogLines}')
    ..writeln()
    ..writeln('if _working_directory:')
    ..writeln('    try:')
    ..writeln('        os.chdir(_working_directory)')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln('    if _working_directory not in sys.path:')
    ..writeln('        sys.path.insert(0, _working_directory)')
    ..writeln()
    ..writeln('sys.argv = [_filename]')
    ..writeln('sys.stdin = io.StringIO("")')
    ..writeln('_capture = io.StringIO()')
    ..writeln('_error = None')
    ..writeln('_timed_out = False')
    ..writeln('_start = time.time()')
    ..writeln()
    ..writeln('def _run_user():')
    ..writeln('    global _error')
    ..writeln('    _old_out, _old_err = sys.stdout, sys.stderr')
    ..writeln('    sys.stdout = _capture')
    ..writeln('    sys.stderr = _capture')
    ..writeln('    try:')
    ..writeln('        exec(compile(_code, _filename, "exec"),')
    ..writeln('             {"__name__": "__main__", "__file__": _filename})')
    ..writeln('    except BaseException:')
    ..writeln('        _error = traceback.format_exc()')
    ..writeln('    finally:')
    ..writeln('        try:')
    ..writeln('            _capture.flush()')
    ..writeln('        except Exception:')
    ..writeln('            pass')
    ..writeln('        sys.stdout, sys.stderr = _old_out, _old_err')
    ..writeln()
    ..writeln('_thread = threading.Thread(target=_run_user, daemon=True)')
    ..writeln('_thread.start()')
    ..writeln('_thread.join(max(0.05, _timeout_ms / 1000.0))')
    ..writeln('if _thread.is_alive():')
    ..writeln('    _timed_out = True')
    ..writeln('    try:')
    ..writeln('        import ctypes')
    ..writeln('        ctypes.pythonapi.PyThreadState_SetAsyncExc(')
    ..writeln('            ctypes.c_ulong(_thread.ident),')
    ..writeln('            ctypes.py_object(TimeoutError))')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln('    _thread.join(1.0)')
    ..writeln()
    ..writeln('_lines = _capture.getvalue().splitlines()')
    ..writeln('if len(_lines) > _max_log_lines:')
    ..writeln('    _lines = _lines[-_max_log_lines:]')
    ..writeln('if _error is not None and len(_error) > 16000:')
    ..writeln('    _error = _error[:16000] + "\\n…"')
    ..writeln('_payload = {')
    ..writeln('    "logs": _lines,')
    ..writeln('    "error": _error,')
    ..writeln('    "timedOut": _timed_out,')
    ..writeln('    "durationMs": int((time.time() - _start) * 1000),')
    ..writeln('}')
    ..writeln('_tmp = _result_path + ".tmp"')
    ..writeln('with open(_tmp, "w", encoding="utf-8") as _f:')
    ..writeln('    json.dump(_payload, _f, ensure_ascii=False)')
    ..writeln('os.replace(_tmp, _result_path)');
  return buffer.toString();
}
