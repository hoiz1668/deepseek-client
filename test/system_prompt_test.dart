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
}
