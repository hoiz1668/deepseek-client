import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ownkey/core/workspace/js_runner.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QuickJS выполняет код и собирает console.log', (tester) async {
    final result = await JsRunner().run('''
      const value = 40 + 2;
      console.log('answer', value);
      console.info({ ok: true });
    ''');

    expect(result.error, isNull);
    expect(result.logs, contains('answer 42'));
    expect(result.logs.any((line) => line.contains('"ok":true')), isTrue);
  });

  testWidgets('ошибка JS возвращается как текст', (tester) async {
    final result = await JsRunner().run('notDefined.foo = 1;');
    expect(result.ok, isFalse);
    expect(result.error, contains('notDefined'));
  });

  testWidgets('бесконечный цикл прерывается таймаутом', (tester) async {
    final result = await JsRunner().run(
      'while (true) {}',
      timeout: const Duration(seconds: 1),
    );
    expect(result.ok, isFalse);
    expect(result.timedOut || (result.error?.isNotEmpty ?? false), isTrue);
  });
}
