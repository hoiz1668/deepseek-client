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

  test('Lua читает стандартный ввод через io.read', () async {
    final result = await LuaRunner().run(
      'local name = io.read()\nprint("hello", name)',
      filename: 'stdin.lua',
      standardInput: 'world\n',
      timeout: const Duration(seconds: 5),
    );
    expect(result.ok, isTrue);
    expect(result.logs, ['hello\tworld']);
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
      standardInput: '42\n',
      timeout: const Duration(seconds: 10),
    );
    expect(wrapper, contains('_timeout_ms = 10000'));
    expect(wrapper, contains('os.chdir(_working_directory)'));
    expect(wrapper, contains('PyThreadState_SetAsyncExc'));
    expect(wrapper, contains('"logs": _lines'));
    expect(wrapper, contains('_stdin = "42\\n"'));
    expect(wrapper, contains('sys.stdin = io.StringIO(_stdin)'));
    expect(wrapper, isNot(contains('_code = """')));
  });

  test('интерактивная Python-обёртка использует файловый stdin', () {
    final wrapper = buildPythonSessionWrapper(
      source: 'name = input()\nprint(name)',
      resultPath: 'C:\\data\\result.json',
      inputPath: 'C:\\data\\stdin.log',
      outputPath: 'C:\\data\\out.log',
      stopPath: 'C:\\data\\stop.flag',
      eofPath: 'C:\\data\\eof.flag',
      filename: 'main.py',
      workingDirectory: 'C:\\data\\workspace',
      maxDuration: const Duration(minutes: 5),
    );
    expect(wrapper, contains('class _Input(io.TextIOBase)'));
    expect(wrapper, contains('sys.stdin = _Input(_input_path)'));
    expect(wrapper, contains('sys.stdout = _console'));
    expect(wrapper, contains('_max_seconds = 300'));
    expect(wrapper, contains('_stop_path'));
    expect(wrapper, contains('"stopped": _stopped'));
  });
}
