import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/api/chat_provider.dart';
import 'package:ownkey/core/api/provider_registry.dart';
import 'package:ownkey/features/chat/widgets/composer.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool thinkingSupported,
  required bool webSearchSupported,
  required bool attachmentsSupported,
  bool webSearch = false,
  bool toolsEnabled = true,
  ValueChanged<bool>? onWebSearchChanged,
}) async {
  final text = TextEditingController();
  addTearDown(text.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Composer(
          thinking: true,
          thinkingSupported: thinkingSupported,
          webSearchSupported: webSearchSupported,
          attachmentsSupported: attachmentsSupported,
          toolsEnabled: toolsEnabled,
          model: 'deepseek-flash',
          effort: 'high',
          webSearch: webSearch,
          streaming: false,
          uploading: false,
          attachments: const [],
          uploads: const [],
          onSend: (_) async => true,
          onStop: () {},
          onThinkingChanged: (_) {},
          onModelChanged: (_) {},
          onEffortChanged: (_) {},
          onWebSearchChanged: onWebSearchChanged ?? (_) {},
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
  testWidgets('OpenRouter скрывает веб-поиск и вложения', (tester) async {
    final openRouter = ProviderRegistry.openRouter;
    await _pump(
      tester,
      thinkingSupported: openRouter.supportsReasoning,
      webSearchSupported: openRouter.supportsWebSearch,
      attachmentsSupported: openRouter.supportsAttachments,
    );

    expect(find.text('Веб-поиск'), findsNothing);
    expect(find.byIcon(Icons.attach_file_rounded), findsNothing);
    expect(find.text('DeepThink'), findsOneWidget);
    expect(find.byIcon(Icons.memory), findsOneWidget);
  });

  testWidgets('официальный DeepSeek показывает все элементы', (tester) async {
    const deepSeek = ProviderRegistry.deepSeek;
    await _pump(
      tester,
      thinkingSupported: deepSeek.supportsReasoning,
      webSearchSupported: deepSeek.supportsWebSearch,
      attachmentsSupported: deepSeek.supportsAttachments,
    );

    expect(find.text('Веб-поиск'), findsOneWidget);
    expect(find.byIcon(Icons.attach_file_rounded), findsOneWidget);
    expect(find.text('DeepThink'), findsOneWidget);
  });

  testWidgets('веб-поиск предупреждает о недоступности Workspace', (
    tester,
  ) async {
    bool? toggled;
    await _pump(
      tester,
      thinkingSupported: true,
      webSearchSupported: true,
      attachmentsSupported: true,
      webSearch: true,
      toolsEnabled: true,
      onWebSearchChanged: (value) => toggled = value,
    );

    expect(
      find.textContaining('инструменты Workspace и файлов недоступны'),
      findsOneWidget,
    );
    await tester.tap(find.text('Выключить'));
    await tester.pump();
    expect(toggled, isFalse);
  });

  testWidgets('без включённых инструментов подсказка о поиске не нужна', (
    tester,
  ) async {
    await _pump(
      tester,
      thinkingSupported: true,
      webSearchSupported: true,
      attachmentsSupported: true,
      webSearch: true,
      toolsEnabled: false,
    );

    expect(find.textContaining('инструменты Workspace'), findsNothing);
  });

  testWidgets('провайдер без reasoning скрывает DeepThink', (tester) async {
    const provider = ChatProvider(
      id: 'custom-plain',
      label: 'Plain',
      baseUrl: 'https://plain.example.com/v1',
    );
    await _pump(
      tester,
      thinkingSupported: provider.supportsReasoning,
      webSearchSupported: provider.supportsWebSearch,
      attachmentsSupported: provider.supportsAttachments,
    );
    expect(find.text('DeepThink'), findsNothing);
    expect(find.text('Веб-поиск'), findsNothing);
    expect(find.byIcon(Icons.attach_file_rounded), findsNothing);
  });
}
