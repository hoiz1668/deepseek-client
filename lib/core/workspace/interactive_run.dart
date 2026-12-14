import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'run_history.dart';
import 'run_session_io.dart';
import 'script_runner.dart';

/// Один интерактивный запуск скрипта.
///
/// Пока программа работает, экран запуска читает `out.log` и показывает
/// новые строки, а введённые пользователем строки дописывает в `stdin.log`.
/// Программа завершается сама, по кнопке «Остановить» или по жёсткому лимиту.
class InteractiveRun {
  InteractiveRun._({
    required this.language,
    required this.path,
    required this.source,
    required this.directory,
    required this.maxDuration,
  });

  static const int maxLogLines = 2000;
  static const int maxOutputBytes = kSessionMaxOutputBytes;
  static const int maxOutputChars = 2 * 1024 * 1024;
  static const int maxInputLineChars = 32 * 1024;
  static const Duration pollInterval = Duration(milliseconds: 80);

  final ScriptLanguage language;
  final String path;
  final RunSource source;
  final Directory directory;
  final Duration maxDuration;

  late final File inputFile = File(
    sessionChildPath(directory.path, 'stdin.log'),
  );
  late final File outputFile = File(
    sessionChildPath(directory.path, 'out.log'),
  );
  late final File stopFile = File(
    sessionChildPath(directory.path, 'stop.flag'),
  );
  late final File eofFile = File(sessionChildPath(directory.path, 'eof.flag'));
  late final File resultFile = File(
    sessionChildPath(directory.path, 'result.json'),
  );

  final StreamController<String> _output = StreamController<String>.broadcast();
  final Completer<ScriptRunResult> _done = Completer<ScriptRunResult>();
  String _text = '';
  final DateTime _started = DateTime.now();

  Timer? _pollTimer;
  Timer? _maxTimer;
  Timer? _forceTimer;
  Future<void>? _drainFuture;
  int _offset = 0;
  bool _finished = false;
  bool _finishing = false;
  bool _stoppedByUser = false;
  bool _outputLimitExceeded = false;
  DateTime? _finishedAt;
  void Function()? _onStop;

  static Future<InteractiveRun> create({
    required ScriptLanguage language,
    required String path,
    required RunSource source,
    required Directory baseDirectory,
    Duration maxDuration = const Duration(minutes: 30),
  }) async {
    await baseDirectory.create(recursive: true);
    _cleanupOldSessions(baseDirectory);
    final id =
        '${DateTime.now().microsecondsSinceEpoch}-'
        '${identityHashCode(baseDirectory)}';
    final directory = Directory(sessionChildPath(baseDirectory.path, id));
    await directory.create(recursive: true);
    final run = InteractiveRun._(
      language: language,
      path: path,
      source: source,
      directory: directory,
      maxDuration: maxDuration,
    );
    run.inputFile.writeAsStringSync('');
    run.outputFile.writeAsStringSync('');
    run.start();
    return run;
  }

  /// Удаляет каталоги старых сессий, чтобы `out.log` не копились вечно.
  static void _cleanupOldSessions(Directory base) {
    try {
      final cutoff = DateTime.now().subtract(const Duration(days: 1));
      for (final entity in base.listSync()) {
        if (entity is! Directory) continue;
        try {
          if (entity.statSync().modified.isBefore(cutoff)) {
            entity.deleteSync(recursive: true);
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  String get outputPath => outputFile.path;
  String get inputPath => inputFile.path;
  String get stopPath => stopFile.path;
  String get eofPath => eofFile.path;
  String get resultPath => resultFile.path;

  Stream<String> get output => _output.stream;
  Future<ScriptRunResult> get done => _done.future;
  String get currentText => _text;
  bool get isFinished => _finished;
  bool get isStopped => _stoppedByUser;

  void _appendText(String chunk) {
    if (chunk.isEmpty) return;
    _text += chunk;
    if (_text.length > maxOutputChars) {
      _text = _text.substring(_text.length - maxOutputChars);
    }
  }

  List<String> get logs {
    final text = _text;
    if (text.isEmpty) return const [];
    final lines = text.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    if (lines.length > maxLogLines) {
      return lines.sublist(lines.length - maxLogLines);
    }
    return lines;
  }

  void start() {
    _pollTimer = Timer.periodic(pollInterval, (_) {
      unawaited(_poll());
    });
    _maxTimer = Timer(maxDuration, () {
      if (_finished) return;
      _writeStopFlag();
      _onStop?.call();
      _forceTimer = Timer(const Duration(seconds: 3), () {
        unawaited(
          _finish(
            ScriptRunResult(
              language: language,
              timedOut: true,
              error:
                  'Выполнение остановлено по лимиту времени '
                  '(${maxDuration.inMinutes} мин).',
              duration: DateTime.now().difference(_started),
            ),
          ),
        );
      });
    });
  }

  /// Позволяет раннеру принудительно завершить изолят (JS/Lua).
  void attachStopHandler(void Function() handler) {
    _onStop = handler;
  }

  void sendLine(String line) {
    if (_finished) return;
    final bounded = line.length > maxInputLineChars
        ? line.substring(0, maxInputLineChars)
        : line;
    try {
      inputFile.writeAsStringSync(
        '$bounded\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  void closeInput() {
    if (_finished) return;
    try {
      eofFile.writeAsStringSync('1', flush: true);
    } catch (_) {}
  }

  Future<void> stop() async {
    if (_finished) return;
    _stoppedByUser = true;
    _writeStopFlag();
    _onStop?.call();
    _forceTimer?.cancel();
    _forceTimer = Timer(const Duration(seconds: 2), () {
      unawaited(
        _finish(
          ScriptRunResult(
            language: language,
            stopped: true,
            duration: DateTime.now().difference(_started),
          ),
        ),
      );
    });
    await Future<void>.value();
  }

  void fail(String message) {
    unawaited(
      _finish(
        ScriptRunResult(
          language: language,
          error: message,
          duration: DateTime.now().difference(_started),
        ),
      ),
    );
  }

  void _writeStopFlag() {
    try {
      stopFile.writeAsStringSync('1', flush: true);
    } catch (_) {}
  }

  Future<void> _poll() async {
    if (_finished) return;
    await _drain();
    if (_finished) return;
    if (_outputLimitExceeded) {
      await _finish(
        ScriptRunResult(
          language: language,
          error:
              'Выполнение остановлено: вывод превысил лимит '
              '${maxOutputBytes ~/ (1024 * 1024)} МБ.',
          duration: DateTime.now().difference(_started),
        ),
      );
      return;
    }
    if (resultFile.existsSync()) {
      await _completeFromResult();
    }
  }

  Future<void> _drain() {
    final current = _drainFuture;
    if (current != null) return current;
    final future = _drainNow().whenComplete(() => _drainFuture = null);
    _drainFuture = future;
    return future;
  }

  Future<void> _drainNow() async {
    if (_outputLimitExceeded) return;
    try {
      final length = await outputFile.length();
      if (length <= _offset) return;
      final limitFile = File('${outputFile.path}.limit');
      final remaining = maxOutputBytes - _offset;
      if (remaining <= 0) {
        _outputLimitExceeded = true;
        _writeStopFlag();
        _onStop?.call();
        return;
      }
      final available = length - _offset;
      final toRead = available > remaining ? remaining : available;
      final handle = await outputFile.open(mode: FileMode.read);
      try {
        await handle.setPosition(_offset);
        final bytes = await handle.read(toRead);
        if (bytes.isEmpty) return;
        _offset += bytes.length;
        final chunk = utf8.decode(bytes, allowMalformed: true);
        _appendText(chunk);
        if (!_output.isClosed) _output.add(chunk);
        if (available > remaining || limitFile.existsSync()) {
          _outputLimitExceeded = true;
          _writeStopFlag();
          _onStop?.call();
        }
      } finally {
        await handle.close();
      }
    } catch (_) {}
  }

  Future<void> _completeFromResult() async {
    try {
      final raw = await resultFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Ожидался JSON-объект.');
      }
      final timedOut = decoded['timedOut'] == true;
      final stopped = decoded['stopped'] == true || _stoppedByUser;
      final rawError = decoded['error'];
      final error = rawError is String && rawError.isNotEmpty ? rawError : null;
      final rawDuration = decoded['durationMs'];
      final duration = rawDuration is num
          ? Duration(milliseconds: rawDuration.toInt())
          : DateTime.now().difference(_started);
      await _finish(
        ScriptRunResult(
          language: language,
          error: stopped ? null : error,
          timedOut: timedOut && !stopped,
          stopped: stopped && !timedOut,
          duration: duration,
        ),
      );
    } catch (error) {
      await _finish(
        ScriptRunResult(
          language: language,
          error: 'Не удалось прочитать результат: $error',
          duration: DateTime.now().difference(_started),
        ),
      );
    }
  }

  Future<void> _finish(ScriptRunResult result) async {
    if (_finished || _finishing) return;
    _finishing = true;
    await _drain();
    _finished = true;
    _finishedAt = DateTime.now();
    _pollTimer?.cancel();
    _maxTimer?.cancel();
    _forceTimer?.cancel();
    final finalResult = ScriptRunResult(
      language: language,
      logs: logs,
      error: result.error,
      timedOut: result.timedOut,
      stopped: result.stopped,
      duration: result.duration == Duration.zero
          ? DateTime.now().difference(_started)
          : result.duration,
    );
    RunHistory.instance.record(
      path: path,
      source: source,
      language: language.label,
      ok: finalResult.ok,
      timedOut: finalResult.timedOut,
      stopped: finalResult.stopped,
      duration: finalResult.duration,
      logs: finalResult.logs,
      error: finalResult.error,
    );
    if (!_output.isClosed) await _output.close();
    if (!_done.isCompleted) _done.complete(finalResult);
    // Удаляем stdin/out/result файлы сессии после завершения (с небольшой
    // задержкой, чтобы остановленный раннер успел увидеть stop.flag).
    Timer(const Duration(seconds: 1), () {
      try {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      } catch (_) {}
    });
  }

  /// Через сколько после принудительного завершения можно освободить
  /// очередь Python, даже если поток пользователя всё ещё жив.
  bool get finishedLongAgo =>
      _finishedAt != null &&
      DateTime.now().difference(_finishedAt!) > const Duration(seconds: 10);
}
