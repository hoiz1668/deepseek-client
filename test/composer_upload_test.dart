import 'package:deepchat/features/chat/chat_controller.dart';
import 'package:deepchat/features/chat/widgets/composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('индикатор загрузки вложения не больше чипа', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Composer(
            thinking: true,
            model: 'deepseek-flash',
            effort: 'high',
            webSearch: false,
            streaming: false,
            uploading: true,
            attachments: const [],
            uploads: const [
              PendingUpload(
                id: 'u1',
                path: '/nonexistent/test.txt',
                filename: 'test.txt',
                isImage: false,
              ),
            ],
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

    final spinner = tester.getSize(find.byType(CircularProgressIndicator));
    expect(spinner.width, lessThanOrEqualTo(20));
    expect(spinner.height, lessThanOrEqualTo(20));
    expect(find.text('test.txt'), findsOneWidget);
  });
}
