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

  test('Lua-раннер не даёт доступ к ФС, процессам и выходу', () async {
    final result = await LuaRunner().run(
      '''
local blocked = {
  os.execute, os.remove, os.rename, os.exit, os.getenv, os.tmpname,
  loadfile, dofile, package, require,
}
for _, value in ipairs(blocked) do
  assert(value == nil, "dangerous global is available")
end
assert(io.open == nil)
assert(io.popen == nil)
local t = {3, 1, 2}
table.sort(t)
print(string.upper("ok"), math.max(2, 5), table.concat(t, ","), tostring(coroutine ~= nil))
''',
      filename: 'sandbox.lua',
      timeout: const Duration(seconds: 5),
    );
    expect(result.ok, isTrue, reason: result.error);
    expect(result.logs, ['OK\t5\t1,2,3\ttrue']);
  });

  test('Lua-раннер блокирует вызов os.execute', () async {
    final result = await LuaRunner().run(
      'os.execute("echo pwned")',
      filename: 'escape.lua',
      timeout: const Duration(seconds: 5),
    );
    expect(result.ok, isFalse);
    expect(result.error, isNotNull);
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

  test('Lua ограничивает размер вывода', () async {
    final result = await LuaRunner().run(
      'for i = 1, 100 do print(string.rep("A", 10000)) end',
      filename: 'huge.lua',
      timeout: const Duration(seconds: 5),
    );
    expect(result.ok, isFalse);
    expect(result.error, contains('лимит'));
    expect(result.logs.join().length, lessThanOrEqualTo(300000));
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
    expect(wrapper, contains('class _LimitedCapture'));
    expect(wrapper, contains('_OutputLimit'));
    expect(wrapper, contains('_max_output_chars = 256000'));
    expect(wrapper, contains('os._exit = _ownkey_safe_exit'));
    expect(wrapper, contains('os.abort = _ownkey_safe_abort'));
    expect(wrapper, contains('os.kill = _ownkey_safe_kill'));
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
    expect(wrapper, contains('_max_output_bytes = 2097152'));
    expect(wrapper, contains('os._exit = _ownkey_safe_exit'));
    expect(wrapper, contains('os.abort = _ownkey_safe_abort'));
    expect(wrapper, contains('os.kill = _ownkey_safe_kill'));
    expect(wrapper, contains('.limit'));
  });
}
