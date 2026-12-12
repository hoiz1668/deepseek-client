import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/lua_runner.dart';
import 'package:ownkey/core/workspace/python_runner.dart';
import 'package:ownkey/core/workspace/script_runner.dart';

void main() {
  test('язык определяется по расширению', () {
    expect(ScriptLanguage.fromPath('main.js'), ScriptLanguage.javascript);
    expect(ScriptLanguage.fromPath('src/app.mjs'), ScriptLanguage.javascript);
    expect(ScriptLanguage.fromPath('lib.cjs'), ScriptLanguage.javascript);
    expect(ScriptLanguage.fromPath('tool.py'), ScriptLanguage.python);
    expect(ScriptLanguage.fromPath('Main. py'), ScriptLanguage.python);
    expect(ScriptLanguage.fromPath('init.lua'), ScriptLanguage.lua);
    expect(ScriptLanguage.fromPath('README.md'), isNull);
    expect(ScriptLanguage.fromPath('archive.py.zip'), isNull);
  });

  test('Lua выполняет код и перехватывает print', () async {
    final result = await LuaRunner().run(
      'local x = 2\nprint("lua", x + 40)',
      filename: 'test.lua',
      timeout: const Duration(seconds: 5),
    );
    expect(result.language, ScriptLanguage.lua);
    expect(result.ok, isTrue);
    expect(result.logs, ['lua\t42']);
  });

  test('Lua возвращает ошибку выполнения', () async {
    final result = await LuaRunner().run(
      'error("boom")',
      filename: 'bad.lua',
      timeout: const Duration(seconds: 5),
    );
    expect(result.ok, isFalse);
    expect(result.error, contains('boom'));
  });

  test('Lua останавливается по таймауту', () async {
    final result = await LuaRunner().run(
      'while true do end',
      filename: 'loop.lua',
      timeout: const Duration(milliseconds: 100),
    );
    expect(result.timedOut, isTrue);
    expect(result.ok, isFalse);
  });

  test('Python-обёртка экранирует исходник и путь', () {
    const source = 'print("привет", 1 + 2)\npath = r"C:\\tmp"';
    final wrapper = buildPythonWrapper(
      source: source,
      resultPath: 'C:\\data\\result.json',
      filename: 'main.py',
      workingDirectory: 'C:\\data\\workspace',
      timeout: const Duration(seconds: 10),
    );
    expect(wrapper, contains('_timeout_ms = 10000'));
    expect(wrapper, contains('os.chdir(_working_directory)'));
    expect(wrapper, contains('PyThreadState_SetAsyncExc'));
    expect(wrapper, contains('"logs": _lines'));
    expect(wrapper, isNot(contains('_code = """')));
  });
}
