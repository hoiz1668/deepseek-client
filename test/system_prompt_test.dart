import 'package:ownkey/core/prompts/system_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('renderSystemPrompt', () {
    test('пустой шаблон отключает системный промт', () {
      expect(
        renderSystemPrompt(template: '   ', localTools: true, webSearch: false),
        isEmpty,
      );
    });

    test('подставляет локальные инструменты', () {
      final tools = describeAvailableTools(localTools: true, webSearch: false);
      final prompt = renderSystemPrompt(
        template: kDefaultSystemPrompt,
        localTools: true,
        webSearch: false,
      );

      expect(prompt, isNot(contains(kSystemPromptToolsPlaceholder)));
      expect(tools, contains('get_current_time'));
      expect(tools, contains('calculate'));
      expect(tools, contains('read_local_file'));
      expect(tools, contains('save_file'));
      expect(tools, isNot(contains('deepseek_web_search')));
    });

    test('подставляет серверный веб-поиск', () {
      final tools = describeAvailableTools(localTools: false, webSearch: true);
      final prompt = renderSystemPrompt(
        template: kDefaultSystemPrompt,
        localTools: false,
        webSearch: true,
      );

      expect(prompt, contains('deepseek_web_search'));
      expect(tools, contains('deepseek_read_url'));
      expect(tools, isNot(contains('get_current_time')));
    });

    test('веб-поиск заменяет локальные инструменты в одном запросе', () {
      final tools = describeAvailableTools(localTools: true, webSearch: true);

      expect(tools, contains('deepseek_web_search'));
      expect(tools, contains('deepseek_read_url'));
      expect(tools, isNot(contains('get_current_time')));
      expect(tools, isNot(contains('calculate')));
      expect(tools, isNot(contains('read_local_file')));
      expect(tools, isNot(contains('save_file')));
      // DeepSeek отклоняет поиск и функции в одном запросе — промт должен
      // честно предупредить об этом.
      expect(tools, contains('недоступны'));
    });

    test('честно сообщает об отключённых инструментах', () {
      final prompt = renderSystemPrompt(
        template: kDefaultSystemPrompt,
        localTools: false,
        webSearch: false,
      );

      expect(prompt, contains('Инструменты сейчас отключены'));
      expect(prompt, isNot(contains(kSystemPromptToolsPlaceholder)));
    });

    test('пользовательский шаблон без плейсхолдера не меняется', () {
      const custom = 'Отвечай только по-русски.';
      expect(
        renderSystemPrompt(template: custom, localTools: true, webSearch: true),
        custom,
      );
    });
  });

  group('composeSystemPrompt', () {
    test('без инструкции и без инструментов сообщение пустое', () {
      expect(
        composeSystemPrompt(
          template: '   ',
          localTools: false,
          webSearch: false,
        ),
        isEmpty,
      );
    });

    test('отключённая инструкция сохраняет предупреждение о веб-поиске', () {
      final prompt = composeSystemPrompt(
        template: '',
        localTools: true,
        webSearch: true,
      );

      expect(prompt, contains('deepseek_web_search'));
      expect(prompt, contains('Workspace'));
      expect(prompt, contains('недоступны'));
      expect(prompt, contains('не выдумывай'));
      expect(prompt, isNot(contains('get_current_time')));
    });

    test('отключённая инструкция сохраняет список инструментов', () {
      final prompt = composeSystemPrompt(
        template: '',
        localTools: true,
        webSearch: false,
      );

      expect(prompt, contains('workspace_list'));
      expect(prompt, contains('workspace_run'));
      expect(prompt, isNot(contains('deepseek_web_search')));
    });

    test('список инструментов дописывается к шаблону без метки', () {
      final prompt = composeSystemPrompt(
        template: 'Отвечай кратко.',
        localTools: true,
        webSearch: false,
      );

      expect(prompt, startsWith('Отвечай кратко.'));
      expect(prompt, contains('workspace_list'));
    });

    test('шаблон с меткой не получает дублирующий список', () {
      final prompt = composeSystemPrompt(
        template: 'Инструкция.\n$kSystemPromptToolsPlaceholder',
        localTools: true,
        webSearch: false,
      );

      expect('workspace_list'.allMatches(prompt).length, 1);
    });
  });
}
