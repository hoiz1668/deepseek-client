import 'package:deepchat/app/theme.dart';
import 'package:deepchat/features/chat/widgets/message_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('блок кода не получает вторую рамку от markdown-стиля', (
    tester,
  ) async {
    late MarkdownStyleSheet sheet;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Builder(
          builder: (context) {
            sheet = buildChatMarkdownStyleSheet(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    // flutter_markdown_plus всегда оборачивает `pre` в Container с
    // codeblockDecoration. Единственную рамку рисует CodeBlockBuilder,
    // поэтому стиль не должен задавать decoration.
    expect(sheet.codeblockDecoration, isNull);
  });
}
