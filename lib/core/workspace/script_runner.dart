import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'interactive_run.dart';
import 'js_runner.dart';
import 'lua_runner.dart';
import 'python_runner.dart';
import 'run_history.dart';

/// Язык сценария, который умеет исполнять рабочая область.
enum ScriptLanguage {
  javascript('JavaScript', ['.js', '.mjs', '.cjs']),
  python('Python', ['.py']),
  lua('Lua', ['.lua']);

  const ScriptLanguage(this.label, this.extensions);

  final String label;
  final List<String> extensions;

  static ScriptLanguage? fromPath(String path) {
    // Некоторые клавиатуры вставляют пробел после точки в имени файла
    // («Main. py»). Для определения языка пробелы не важны.
    final lower = path.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    for (final language in ScriptLanguage.values) {
      for (final extension in language.extensions) {
        if (lower.endsWith(extension)) return language;
      }
    }
    return null;
  }
}

class ScriptRunResult {
  const ScriptRunResult({
    required this.language,
    this.logs = const [],
    this.error,
    this.timedOut = false,
    this.stopped = false,
    this.duration = Duration.zero,
  });

  final ScriptLanguage language;
  final List<String> logs;
  final String? error;
  final bool timedOut;
  final bool stopped;
  final Duration duration;

  bool get ok => error == null && !timedOut && !stopped;
}

class UnsupportedScriptException implements Exception {
  const UnsupportedScriptException(this.path);

  final String path;

  @override
  String toString() => 'Неподдерживаемый скрипт: $path';
}

/// Общая точка запуска скриптов всех поддерживаемых языков.
class ScriptRunnerRegistry {
  const ScriptRunnerRegistry._();

  static const int maxSourceChars = 512 * 1024;
  static const int maxLogLines = 2000;

  static ScriptLanguage? languageFor(String path) =>
      ScriptLanguage.fromPath(path);

  static String get supportedExtensions => ScriptLanguage.values
      .expand((language) => language.extensions)
      .join(', ');

  static Future<ScriptRunResult> run(
    String source, {
    required String path,
    String? workingDirectory,
    String? standardInput,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final language = ScriptLanguage.fromPath(path);
    if (language == null) throw UnsupportedScriptException(path);
    if (source.length > maxSourceChars) {
      return ScriptRunResult(
        language: language,
        error: 'Скрипт слишком большой: максимум 512 КБ.',
      );
    }

    switch (language) {
      case ScriptLanguage.javascript:
        final result = await JsRunner().run(
          source,
          timeout: timeout,
          filename: path,
          standardInput: standardInput,
        );
        return ScriptRunResult(
          language: language,
          logs: result.logs,
          error: result.error,
          timedOut: result.timedOut,
          duration: result.duration,
        );
      case ScriptLanguage.lua:
        return LuaRunner().run(
          source,
          filename: path,
          standardInput: standardInput,
          timeout: timeout,
        );
      case ScriptLanguage.python:
        return PythonRunner().run(
          source,
          filename: path,
          workingDirectory: workingDirectory,
          standardInput: standardInput,
          timeout: timeout,
        );
    }
  }

  /// Запускает скрипт в интерактивном режиме: вывод идёт потоком, а строки
  /// пользователя попадают в стандартный ввод программы.
  static Future<InteractiveRun> startSession(
    String source, {
    required String path,
    String? workingDirectory,
    RunSource sourceType = RunSource.editor,
    Duration maxDuration = const Duration(minutes: 30),
  }) async {
    final language = ScriptLanguage.fromPath(path);
    if (language == null) throw UnsupportedScriptException(path);
    final base = await _sessionBaseDirectory();
    final run = await InteractiveRun.create(
      language: language,
      path: path,
      source: sourceType,
      baseDirectory: base,
      maxDuration: maxDuration,
    );
    if (source.length > maxSourceChars) {
      run.fail('Скрипт слишком большой: максимум 512 КБ.');
      return run;
    }
    switch (language) {
      case ScriptLanguage.javascript:
        JsRunner().startSession(
          run,
          source,
          filename: path,
          maxDuration: maxDuration,
        );
      case ScriptLanguage.lua:
        LuaRunner().startSession(
          run,
          source,
          filename: path,
          maxDuration: maxDuration,
        );
      case ScriptLanguage.python:
        PythonRunner().startSession(
          run,
          source,
          filename: path,
          workingDirectory: workingDirectory,
          maxDuration: maxDuration,
        );
    }
    return run;
  }

  static Future<Directory> _sessionBaseDirectory() async {
    try {
      final support = await getApplicationSupportDirectory();
      return Directory('${support.path}/run_sessions');
    } on MissingPluginException {
      // В unit-тестах плагинов нет — используем системный temp.
      return Directory.systemTemp.createTemp('ownkey-runs-');
    }
  }
}
