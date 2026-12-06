import 'package:ownkey/core/models/models.dart';
import 'package:ownkey/features/chat/widgets/composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpComposer(
  WidgetTester tester, {
  required String model,
  double width = 360,
  double textScale = 1,
  List<Attachment> attachments = const [],
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final text = TextEditingController();
  addTearDown(text.dispose);

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Composer(
          thinking: true,
          model: model,
          effort: 'high',
          webSearch: false,
          streaming: false,
          uploading: false,
          attachments: attachments,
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
}

void main() {
  const image = Attachment(
    fileId: 'f1',
    filename: 'photo.png',
    isImage: true,
  );

  testWidgets('открытие меню модели не прячет клавиатуру', (tester) async {
    await _pumpComposer(tester, model: 'deepseek-flash', width: 500);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: 'поле ввода должно получить фокус',
    );

    await tester.tap(find.byIcon(Icons.memory));
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek V4.1 Flash'), findsWidgets);

    // С requestFocus: false меню не перехватывает фокус, поэтому клавиатура
    // остаётся на месте и панель не сдвигается.
    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: 'меню не должно закрывать клавиатуру',
    );
  });

  testWidgets('ряд пилюль не прокручивается и не выходит за панель', (
    tester,
  ) async {
    await _pumpComposer(tester, model: 'deepseek-v4-pro', width: 360);

    // Горизонтальной прокрутки внутри панели больше нет.
    expect(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );

    final composer = tester.getRect(find.byType(Composer));
    final chevron = tester.getRect(find.byIcon(Icons.expand_more));
    expect(chevron.right, lessThan(composer.right - 40));

    final before = tester.getTopLeft(find.text('DeepThink'));
    await tester.dragFrom(
      tester.getCenter(find.byIcon(Icons.psychology_outlined)),
      const Offset(-240, 0),
    );
    await tester.pump();
    expect(
      tester.getTopLeft(find.text('DeepThink')),
      before,
      reason: 'ряд не должен сдвигаться вбок',
    );
  });

  // Переключение Flash → Pro раньше меняло ширину пилюли модели и добавляло
  // строку про изображения, из-за чего нижняя панель «прыгала».
  for (final scale in [1.0, 2.0]) {
    testWidgets('смена модели не двигает нижнюю панель (шрифт ×$scale)', (
      tester,
    ) async {
      for (final attachments in [
        const <Attachment>[],
        const [image],
      ]) {
        await _pumpComposer(
          tester,
          model: 'deepseek-flash',
          textScale: scale,
          attachments: attachments,
        );
        final flashChevron = tester.getTopLeft(find.byIcon(Icons.expand_more));
        final flashThinking = tester.getTopLeft(find.text('DeepThink'));
        final flashHeight = tester.getSize(find.byType(Composer)).height;

        await _pumpComposer(
          tester,
          model: 'deepseek-v4-pro',
          textScale: scale,
          attachments: attachments,
        );
        final proChevron = tester.getTopLeft(find.byIcon(Icons.expand_more));
        final proThinking = tester.getTopLeft(find.text('DeepThink'));
        final proHeight = tester.getSize(find.byType(Composer)).height;

        expect(proChevron, flashChevron, reason: 'пилюля модели той же ширины');
        expect(proThinking, flashThinking, reason: 'соседние пилюли не съехали');
        expect(proHeight, flashHeight, reason: 'панель не меняет высоту');
      }
    });
  }
}
