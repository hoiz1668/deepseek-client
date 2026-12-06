import 'package:ownkey/features/chat/widgets/composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpComposer(
  WidgetTester tester, {
  required String model,
  double width = 360,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 640);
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
}

void main() {
  // Переключение Flash → Pro раньше меняло ширину пилюли модели, из-за чего
  // соседние элементы и весь нижний ряд «прыгали». Ширина подписи теперь
  // фиксирована по самому длинному названию.
  for (final scale in [1.0, 2.0]) {
    testWidgets('смена модели не двигает нижнюю панель (шрифт ×$scale)', (
      tester,
    ) async {
      await _pumpComposer(tester, model: 'deepseek-flash', textScale: scale);
      final flashChevron = tester.getTopLeft(find.byIcon(Icons.expand_more));
      final flashThinking = tester.getTopLeft(find.text('DeepThink'));
      final flashHeight = tester.getSize(find.byType(Composer)).height;

      await _pumpComposer(tester, model: 'deepseek-v4-pro', textScale: scale);
      final proChevron = tester.getTopLeft(find.byIcon(Icons.expand_more));
      final proThinking = tester.getTopLeft(find.text('DeepThink'));
      final proHeight = tester.getSize(find.byType(Composer)).height;

      expect(proChevron, flashChevron, reason: 'пилюля модели той же ширины');
      expect(proThinking, flashThinking, reason: 'соседние пилюли не съехали');
      expect(proHeight, flashHeight, reason: 'панель не меняет высоту');
    });
  }
}
