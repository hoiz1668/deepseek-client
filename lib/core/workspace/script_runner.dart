import 'js_runner.dart';
import 'lua_runner.dart';
import 'python_runner.dart';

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
    this.duration = Duration.zero,
  });

  final ScriptLanguage language;
  final List<String> logs;
  final String? error;
  final bool timedOut;
  final Duration duration;

  bool get ok => error == null && !timedOut;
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
        );
        return ScriptRunResult(
          language: language,
          logs: result.logs,
          error: result.error,
          timedOut: result.timedOut,
          duration: result.duration,
        );
      case ScriptLanguage.lua:
        return LuaRunner().run(source, filename: path, timeout: timeout);
      case ScriptLanguage.python:
        return PythonRunner().run(
          source,
          filename: path,
          workingDirectory: workingDirectory,
          timeout: timeout,
        );
    }
  }
}
