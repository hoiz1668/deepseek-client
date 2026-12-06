import 'package:deepchat/app/theme.dart';
import 'package:deepchat/features/chat/widgets/message_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('markdown рендерится уже во время стрима', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: AssistantMarkdown(
            text: 'Это **жирный** текст',
            citations: [],
            streaming: true,
          ),
        ),
      ),
    );
    await tester.pump();

    // Раньше во время стрима показывался SelectableText с сырыми `**`.
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('жирный'), findsOneWidget);
  });
}
