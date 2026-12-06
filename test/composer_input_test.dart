import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/features/chat/widgets/composer.dart';

Future<TextEditingController> _pumpComposer(WidgetTester tester) async {
  final text = TextEditingController();
  addTearDown(text.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Composer(
          thinking: false,
          model: 'deepseek-flash',
          effort: 'high',
          webSearch: false,
          streaming: false,
          uploading: false,
          attachments: const [],
          uploads: const [],
          onSend: (_) async => true,
          onStop: () {},
          onThinkingChanged: (_) {},
          onModelChanged: (_) {},
          onEffortChanged: (_) {},
          onWebSearchChanged: (_) {},
          onPickAttachment: () {},
          onRemoveAttachment: (_) {},
          controller: text,
          listening: false,
          onMicTap: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return text;
}

InkWell _sendInk(WidgetTester tester) {
  return tester.widget<InkWell>(
    find
        .ancestor(
          of: find.byIcon(Icons.arrow_upward_rounded),
          matching: find.byType(InkWell),
        )
        .first,
  );
}

void main() {
  testWidgets('zero-width space не включает отправку', (tester) async {
    final text = await _pumpComposer(tester);

    text.text = '\u200B\u200B\u200B';
    await tester.pump();
    expect(_sendInk(tester).onTap, isNull);

    text.text = 'тест';
    await tester.pump();
    expect(_sendInk(tester).onTap, isNotNull);
  });

  testWidgets('DeepThink не забирает фокус у поля ввода', (tester) async {
    await _pumpComposer(tester);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('DeepThink'));
    await tester.pumpAndSettle();
    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: 'клавиатура не должна закрываться при переключении DeepThink',
    );
  });
}
