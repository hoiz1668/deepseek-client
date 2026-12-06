import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../l10n/app_strings.dart';

/// Блок кода с кнопкой копирования в углу.
class CodeBlock extends StatelessWidget {
  const CodeBlock({
    super.key,
    required this.code,
    this.decoration,
    this.textStyle,
  });

  final String code;
  final Decoration? decoration;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      width: double.infinity,
      decoration:
          decoration ??
          BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.4,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.dividerColor),
          ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 44, 12),
            child: SelectableText(
              code,
              // Перенос строк вместо обрезки длинных строк.
              style:
                  textStyle ??
                  const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.45,
                  ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: IconButton(
              tooltip: context.l10n.t('common.copyCode'),
              icon: const Icon(Icons.copy_rounded, size: 16),
              color: muted,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.l10n.t('common.codeCopied'))),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Заменяет стандартный рендер ```...``` на блок с кнопкой копирования.
class CodeBlockBuilder extends MarkdownElementBuilder {
  CodeBlockBuilder(this.styleSheet);

  final MarkdownStyleSheet styleSheet;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final text = element.textContent;
    if (text.trim().isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final base = styleSheet.code ?? const TextStyle();
    return CodeBlock(
      code: text.replaceFirst(RegExp(r'\n$'), ''),
      // Единственная рамка блока: styleSheet.codeblockDecoration
      // намеренно не задан, иначе flutter_markdown_plus добавит вторую
      // рамку вокруг `pre`.
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF17130F) : const Color(0xFFF6F1E9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor),
      ),
      textStyle: base.copyWith(
        backgroundColor: Colors.transparent,
        height: 1.45,
      ),
    );
  }
}
