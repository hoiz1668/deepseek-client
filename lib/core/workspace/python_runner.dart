import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:serious_python/serious_python.dart';

import 'interactive_run.dart';
import 'run_session_io.dart';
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

  /// Все запуски Python сериализуются: встроенный интерпретатор один.
  static Future<T> _serialized<T>(Future<T> Function() task) async {
    final release = Completer<void>();
    final previous = _tail;
    _tail = previous.then<void>((_) => release.future);
    await previous;
    try {
      return await task();
    } finally {
      release.complete();
    }
  }

  Future<ScriptRunResult> run(
    String source, {
    String? filename,
    String? workingDirectory,
    String? standardInput,
    Duration timeout = const Duration(seconds: 10),
  }) {
    return _serialized(
      () => _runNow(
        source,
        filename: filename,
        workingDirectory: workingDirectory,
        standardInput: standardInput,
        timeout: timeout,
      ),
    );
  }

  Future<ScriptRunResult> _runNow(
    String source, {
    String? filename,
    String? workingDirectory,
    String? standardInput,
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
        standardInput: standardInput,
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

  /// Запускает интерактивную сессию. Возвращает управление сразу: вывод
  /// появится в [InteractiveRun.output] по мере работы программы.
  void startSession(
    InteractiveRun session,
    String source, {
    String? filename,
    String? workingDirectory,
    Duration maxDuration = const Duration(minutes: 30),
  }) {
    unawaited(
      _serialized<void>(() async {
        try {
          await _startSessionNow(
            session,
            source,
            filename: filename,
            workingDirectory: workingDirectory,
            maxDuration: maxDuration,
          );
        } catch (error) {
          session.fail('Не удалось запустить Python: $error');
        }
      }),
    );
  }

  Future<void> _startSessionNow(
    InteractiveRun session,
    String source, {
    String? filename,
    String? workingDirectory,
    required Duration maxDuration,
  }) async {
    if (!Platform.isAndroid) {
      session.fail('Python доступен только на Android.');
      return;
    }
    try {
      await _ensureReady();
      if (session.isFinished) return;
      final wrapper = buildPythonSessionWrapper(
        source: source,
        resultPath: session.resultPath,
        inputPath: session.inputPath,
        outputPath: session.outputPath,
        stopPath: session.stopPath,
        eofPath: session.eofPath,
        filename: filename ?? 'script.py',
        workingDirectory: workingDirectory,
        maxDuration: maxDuration,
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
        session.fail('Python не запустился: $runError');
        return;
      }

      // Ждём результат; если сессию остановили, даём потоку Python
      // несколько секунд на корректное завершение.
      final deadline = DateTime.now().add(
        maxDuration + const Duration(seconds: 30),
      );
      while (DateTime.now().isBefore(deadline)) {
        if (await session.resultFile.exists()) return;
        if (session.finishedLongAgo) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!await session.resultFile.exists()) {
        session.fail('Python не ответил за отведённое время.');
      }
    } on MissingPluginException {
      session.fail('Python-рантайм не подключён к этой сборке.');
    } catch (error) {
      session.fail('Не удалось запустить Python: $error');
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
  String? standardInput,
  required Duration timeout,
}) {
  final buffer = StringBuffer()
    ..writeln('import sys, os, io, json, time, traceback, threading')
    ..writeln()
    ..writeln('def _ownkey_safe_exit(code=0):')
    ..writeln('    raise SystemExit(code)')
    ..writeln('def _ownkey_safe_abort(*args):')
    ..writeln(
      '    raise RuntimeError("os.abort() is disabled in the app Python runtime")',
    )
    ..writeln('_ownkey_real_kill = os.kill')
    ..writeln('def _ownkey_safe_kill(pid, sig):')
    ..writeln('    if pid == os.getpid():')
    ..writeln(
      '        raise RuntimeError("os.kill() to the app process is disabled")',
    )
    ..writeln('    return _ownkey_real_kill(pid, sig)')
    ..writeln('os._exit = _ownkey_safe_exit')
    ..writeln('os.abort = _ownkey_safe_abort')
    ..writeln('os.kill = _ownkey_safe_kill')
    ..writeln()
    ..writeln('_result_path = ${jsonEncode(resultPath)}')
    ..writeln('_working_directory = ${jsonEncode(workingDirectory ?? '')}')
    ..writeln('_code = ${jsonEncode(source)}')
    ..writeln('_filename = ${jsonEncode(filename)}')
    ..writeln('_stdin = ${jsonEncode(standardInput ?? '')}')
    ..writeln('_timeout_ms = ${timeout.inMilliseconds}')
    ..writeln('_max_log_lines = ${PythonRunner.maxLogLines}')
    ..writeln('_max_output_chars = 256000')
    ..writeln('_max_line_chars = 10000')
    ..writeln()
    ..writeln('class _OutputLimit(BaseException):')
    ..writeln('    pass')
    ..writeln()
    ..writeln('class _LimitedCapture(io.TextIOBase):')
    ..writeln('    def __init__(self, limit):')
    ..writeln('        self._limit = limit')
    ..writeln('        self._buf = io.StringIO()')
    ..writeln('        self._count = 0')
    ..writeln('        self.limit_hit = False')
    ..writeln('    @property')
    ..writeln('    def encoding(self):')
    ..writeln('        return "utf-8"')
    ..writeln('    def writable(self):')
    ..writeln('        return True')
    ..writeln('    def write(self, data):')
    ..writeln('        if not isinstance(data, str):')
    ..writeln('            data = str(data)')
    ..writeln('        if self._count >= self._limit:')
    ..writeln('            self.limit_hit = True')
    ..writeln('            raise _OutputLimit()')
    ..writeln('        remaining = self._limit - self._count')
    ..writeln(
      '        chunk = data if len(data) <= remaining else data[:remaining]',
    )
    ..writeln('        self._buf.write(chunk)')
    ..writeln('        self._count += len(chunk)')
    ..writeln('        if len(chunk) != len(data):')
    ..writeln('            self.limit_hit = True')
    ..writeln('            raise _OutputLimit()')
    ..writeln('        return len(data)')
    ..writeln('    def flush(self):')
    ..writeln('        pass')
    ..writeln('    def getvalue(self):')
    ..writeln('        return self._buf.getvalue()')
    ..writeln()
    ..writeln('if _working_directory:')
    ..writeln('    try:')
    ..writeln('        os.chdir(_working_directory)')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln('    if _working_directory not in sys.path:')
    ..writeln('        sys.path.insert(0, _working_directory)')
    ..writeln('    _packages_root = os.path.join(')
    ..writeln('        _working_directory, ".ownkey", "packages")')
    ..writeln('    try:')
    ..writeln('        if os.path.isdir(_packages_root):')
    ..writeln('            for _pkg_dir in sorted(os.listdir(_packages_root)):')
    ..writeln(
      '                _pkg_path = os.path.join(_packages_root, _pkg_dir)',
    )
    ..writeln('                if os.path.isdir(_pkg_path):')
    ..writeln('                    sys.path.insert(1, _pkg_path)')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln()
    ..writeln('sys.argv = [_filename]')
    ..writeln('sys.stdin = io.StringIO(_stdin)')
    ..writeln('_capture = _LimitedCapture(_max_output_chars)')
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
    ..writeln('    except _OutputLimit:')
    ..writeln('        _error = "Вывод остановлен: превышен лимит 256 КБ."')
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
    ..writeln('    _thread.join(2.0)')
    ..writeln()
    ..writeln('if _capture.limit_hit and _error is None and not _timed_out:')
    ..writeln('    _error = "Вывод остановлен: превышен лимит 256 КБ."')
    ..writeln('_lines = _capture.getvalue().splitlines()')
    ..writeln('_lines = [line[:_max_line_chars] for line in _lines]')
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

/// Обёртка интерактивной сессии: stdin читается из растущего файла,
/// stdout/stderr сразу пишутся в файл вывода, а стоп-флаг проверяется
/// сторожевой нитью.
@visibleForTesting
String buildPythonSessionWrapper({
  required String source,
  required String resultPath,
  required String inputPath,
  required String outputPath,
  required String stopPath,
  required String eofPath,
  required String filename,
  String? workingDirectory,
  required Duration maxDuration,
}) {
  final buffer = StringBuffer()
    ..writeln('import sys, os, io, json, time, traceback, threading')
    ..writeln()
    ..writeln('def _ownkey_safe_exit(code=0):')
    ..writeln('    raise SystemExit(code)')
    ..writeln('def _ownkey_safe_abort(*args):')
    ..writeln(
      '    raise RuntimeError("os.abort() is disabled in the app Python runtime")',
    )
    ..writeln('_ownkey_real_kill = os.kill')
    ..writeln('def _ownkey_safe_kill(pid, sig):')
    ..writeln('    if pid == os.getpid():')
    ..writeln(
      '        raise RuntimeError("os.kill() to the app process is disabled")',
    )
    ..writeln('    return _ownkey_real_kill(pid, sig)')
    ..writeln('os._exit = _ownkey_safe_exit')
    ..writeln('os.abort = _ownkey_safe_abort')
    ..writeln('os.kill = _ownkey_safe_kill')
    ..writeln()
    ..writeln('_result_path = ${jsonEncode(resultPath)}')
    ..writeln('_input_path = ${jsonEncode(inputPath)}')
    ..writeln('_output_path = ${jsonEncode(outputPath)}')
    ..writeln('_stop_path = ${jsonEncode(stopPath)}')
    ..writeln('_eof_path = ${jsonEncode(eofPath)}')
    ..writeln('_working_directory = ${jsonEncode(workingDirectory ?? '')}')
    ..writeln('_code = ${jsonEncode(source)}')
    ..writeln('_filename = ${jsonEncode(filename)}')
    ..writeln('_max_seconds = ${maxDuration.inSeconds}')
    ..writeln('_max_log_lines = ${PythonRunner.maxLogLines}')
    ..writeln('_max_output_bytes = $kSessionMaxOutputBytes')
    ..writeln()
    ..writeln('if _working_directory:')
    ..writeln('    try:')
    ..writeln('        os.chdir(_working_directory)')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln('    if _working_directory not in sys.path:')
    ..writeln('        sys.path.insert(0, _working_directory)')
    ..writeln('    _packages_root = os.path.join(')
    ..writeln('        _working_directory, ".ownkey", "packages")')
    ..writeln('    try:')
    ..writeln('        if os.path.isdir(_packages_root):')
    ..writeln('            for _pkg_dir in sorted(os.listdir(_packages_root)):')
    ..writeln(
      '                _pkg_path = os.path.join(_packages_root, _pkg_dir)',
    )
    ..writeln('                if os.path.isdir(_pkg_path):')
    ..writeln('                    sys.path.insert(1, _pkg_path)')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln()
    ..writeln('sys.argv = [_filename]')
    ..writeln()
    ..writeln('class _Console(io.TextIOBase):')
    ..writeln('    def __init__(self, path):')
    ..writeln('        self._path = path')
    ..writeln('        self._fh = open(path, "a", encoding="utf-8")')
    ..writeln('        self._written = 0')
    ..writeln('        self._limited = False')
    ..writeln('    @property')
    ..writeln('    def encoding(self):')
    ..writeln('        return "utf-8"')
    ..writeln('    def writable(self):')
    ..writeln('        return True')
    ..writeln('    def isatty(self):')
    ..writeln('        return False')
    ..writeln('    def write(self, data):')
    ..writeln('        if not isinstance(data, str):')
    ..writeln('            data = str(data)')
    ..writeln('        if self._limited:')
    ..writeln('            return len(data)')
    ..writeln('        encoded = data.encode("utf-8")')
    ..writeln('        remaining = _max_output_bytes - self._written')
    ..writeln('        if remaining <= 0:')
    ..writeln('            self._limited = True')
    ..writeln('            try:')
    ..writeln('                open(self._path + ".limit", "w").write("1")')
    ..writeln('            except Exception:')
    ..writeln('                pass')
    ..writeln('            return len(data)')
    ..writeln(
      '        chunk = encoded if len(encoded) <= remaining else encoded[:remaining]',
    )
    ..writeln('        try:')
    ..writeln('            self._fh.write(chunk.decode("utf-8", "ignore"))')
    ..writeln('            self._fh.flush()')
    ..writeln('        except Exception:')
    ..writeln('            pass')
    ..writeln('        self._written += len(chunk)')
    ..writeln('        if len(chunk) < len(encoded):')
    ..writeln('            self._limited = True')
    ..writeln('            try:')
    ..writeln('                open(self._path + ".limit", "w").write("1")')
    ..writeln('            except Exception:')
    ..writeln('                pass')
    ..writeln('        return len(data)')
    ..writeln('    def flush(self):')
    ..writeln('        try:')
    ..writeln('            self._fh.flush()')
    ..writeln('        except Exception:')
    ..writeln('            pass')
    ..writeln()
    ..writeln('class _Input(io.TextIOBase):')
    ..writeln('    def __init__(self, path):')
    ..writeln('        self._path = path')
    ..writeln('        self._offset = 0')
    ..writeln('        self._buffer = ""')
    ..writeln('        self._eof = False')
    ..writeln('    @property')
    ..writeln('    def encoding(self):')
    ..writeln('        return "utf-8"')
    ..writeln('    def readable(self):')
    ..writeln('        return True')
    ..writeln('    def isatty(self):')
    ..writeln('        return False')
    ..writeln('    def _read_more(self):')
    ..writeln('        try:')
    ..writeln('            with open(self._path, "rb") as fh:')
    ..writeln('                fh.seek(0, 2)')
    ..writeln('                size = fh.tell()')
    ..writeln('                if size > self._offset:')
    ..writeln('                    fh.seek(self._offset)')
    ..writeln('                    data = fh.read(size - self._offset)')
    ..writeln('                    self._offset = size')
    ..writeln(
      '                    self._buffer += data.decode("utf-8", "replace")',
    )
    ..writeln('                    return True')
    ..writeln('        except Exception:')
    ..writeln('            pass')
    ..writeln(
      '        if os.path.exists(_stop_path) or os.path.exists(_eof_path):',
    )
    ..writeln('            self._eof = True')
    ..writeln('        return False')
    ..writeln('    def readline(self, size=-1):')
    ..writeln('        while "\\n" not in self._buffer:')
    ..writeln('            if self._eof:')
    ..writeln('                line, self._buffer = self._buffer, ""')
    ..writeln('                return line')
    ..writeln('            if not self._read_more():')
    ..writeln('                time.sleep(0.05)')
    ..writeln('                continue')
    ..writeln('        index = self._buffer.find("\\n")')
    ..writeln('        line = self._buffer[:index + 1]')
    ..writeln('        self._buffer = self._buffer[index + 1:]')
    ..writeln('        if size is not None and size >= 0 and len(line) > size:')
    ..writeln('            self._buffer = line[size:] + self._buffer')
    ..writeln('            line = line[:size]')
    ..writeln('        return line')
    ..writeln('    def read(self, size=-1):')
    ..writeln('        while True:')
    ..writeln('            if size is not None and size >= 0:')
    ..writeln('                if len(self._buffer) >= size or self._eof:')
    ..writeln('                    break')
    ..writeln('            elif self._eof:')
    ..writeln('                break')
    ..writeln('            if not self._read_more():')
    ..writeln('                time.sleep(0.05)')
    ..writeln('        if size is None or size < 0:')
    ..writeln('            data, self._buffer = self._buffer, ""')
    ..writeln('        else:')
    ..writeln(
      '            data, self._buffer = self._buffer[:size], self._buffer[size:]',
    )
    ..writeln('        return data')
    ..writeln('    def readlines(self, hint=-1):')
    ..writeln('        lines = []')
    ..writeln('        while True:')
    ..writeln('            line = self.readline()')
    ..writeln('            if not line:')
    ..writeln('                break')
    ..writeln('            lines.append(line)')
    ..writeln('            if hint is not None and hint > 0:')
    ..writeln('                if sum(len(item) for item in lines) >= hint:')
    ..writeln('                    break')
    ..writeln('        return lines')
    ..writeln('    def __iter__(self):')
    ..writeln('        return self')
    ..writeln('    def __next__(self):')
    ..writeln('        line = self.readline()')
    ..writeln('        if not line:')
    ..writeln('            raise StopIteration')
    ..writeln('        return line')
    ..writeln()
    ..writeln('_console = _Console(_output_path)')
    ..writeln('sys.stdout = _console')
    ..writeln('sys.stderr = _console')
    ..writeln('sys.stdin = _Input(_input_path)')
    ..writeln()
    ..writeln('_error = None')
    ..writeln('_timed_out = False')
    ..writeln('_stopped = os.path.exists(_stop_path)')
    ..writeln('_start = time.time()')
    ..writeln()
    ..writeln('def _run_user():')
    ..writeln('    global _error')
    ..writeln('    try:')
    ..writeln('        exec(compile(_code, _filename, "exec"),')
    ..writeln('             {"__name__": "__main__", "__file__": _filename})')
    ..writeln('    except SystemExit:')
    ..writeln('        pass')
    ..writeln('    except BaseException:')
    ..writeln('        _error = traceback.format_exc()')
    ..writeln('    finally:')
    ..writeln('        try:')
    ..writeln('            _console.flush()')
    ..writeln('        except Exception:')
    ..writeln('            pass')
    ..writeln()
    ..writeln('def _interrupt(thread):')
    ..writeln('    try:')
    ..writeln('        import ctypes')
    ..writeln('        ctypes.pythonapi.PyThreadState_SetAsyncExc(')
    ..writeln('            ctypes.c_ulong(thread.ident),')
    ..writeln('            ctypes.py_object(TimeoutError))')
    ..writeln('    except Exception:')
    ..writeln('        pass')
    ..writeln()
    ..writeln('if not _stopped:')
    ..writeln('    _thread = threading.Thread(target=_run_user, daemon=True)')
    ..writeln('    _thread.start()')
    ..writeln('    while _thread.is_alive():')
    ..writeln('        if os.path.exists(_stop_path):')
    ..writeln('            _stopped = True')
    ..writeln('            _interrupt(_thread)')
    ..writeln('            break')
    ..writeln('        if time.time() - _start > _max_seconds:')
    ..writeln('            _timed_out = True')
    ..writeln('            _interrupt(_thread)')
    ..writeln('            break')
    ..writeln('        _thread.join(0.1)')
    ..writeln('    _thread.join(2.0)')
    ..writeln()
    ..writeln('if _stopped:')
    ..writeln('    _error = None')
    ..writeln('if _error is not None and len(_error) > 16000:')
    ..writeln('    _error = _error[:16000] + "\\n…"')
    ..writeln('_payload = {')
    ..writeln('    "error": _error,')
    ..writeln('    "timedOut": _timed_out,')
    ..writeln('    "stopped": _stopped,')
    ..writeln('    "durationMs": int((time.time() - _start) * 1000),')
    ..writeln('}')
    ..writeln('_tmp = _result_path + ".tmp"')
    ..writeln('with open(_tmp, "w", encoding="utf-8") as _f:')
    ..writeln('    json.dump(_payload, _f, ensure_ascii=False)')
    ..writeln('os.replace(_tmp, _result_path)');
  return buffer.toString();
}
