import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/theme.dart';
import 'package:ownkey/features/chat/widgets/message_view.dart';

void main() {
  testWidgets('сырой HTML виден как текст, а не исчезает', (tester) async {
    const hostile = "<script>alert(1)</script> ' OR 1=1-- <b>x</b>";

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: AssistantMarkdown(
            text: hostile,
            citations: [],
            streaming: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Теги показываются буквально и не выполняются.
    expect(find.textContaining('<script>', findRichText: true), findsWidgets);
    expect(find.textContaining('alert(1)', findRichText: true), findsWidgets);
    expect(find.textContaining('OR 1=1', findRichText: true), findsWidgets);
    // Не показываем HTML-сущности вместо тегов.
    expect(find.textContaining('&lt;', findRichText: true), findsNothing);
  });

  testWidgets('код в блоке не экранируется повторно', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: AssistantMarkdown(
            text: '```html\n<b>bold</b>\n```',
            citations: [],
            streaming: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('<b>bold</b>', findRichText: true),
      findsWidgets,
    );
    expect(find.textContaining('&lt;b&gt;', findRichText: true), findsNothing);
  });
}
