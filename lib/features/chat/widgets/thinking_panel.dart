import 'package:flutter/material.dart';

import '../../../app/widgets/rotation_instant.dart';
import '../../../l10n/app_strings.dart';

/// Сворачиваемая плашка с размышлениями модели.
/// Во время генерации раскрыта, после завершения сворачивается сама.
class ThinkingPanel extends StatefulWidget {
  const ThinkingPanel({super.key, required this.text, required this.streaming});

  final String text;
  final bool streaming;

  @override
  State<ThinkingPanel> createState() => _ThinkingPanelState();
}

class _ThinkingPanelState extends State<ThinkingPanel>
    with SkipLayoutAnimationOnRotation {
  bool? _manualExpanded;

  bool get _expanded => _manualExpanded ?? widget.streaming;

  @override
  void didUpdateWidget(covariant ThinkingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streaming && !widget.streaming) {
      _manualExpanded = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _manualExpanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.psychology_outlined, size: 18, color: muted),
                    const SizedBox(width: 8),
                    Text(
                      l10n.t(
                        widget.streaming
                            ? 'chat.thinkingActive'
                            : 'chat.thinkingPanel',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    if (widget.streaming)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    else
                      Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: muted,
                      ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: skipLayoutAnimationOnRotation
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            // Скрытый reasoning не должен строиться и раскладываться: у
            // длинного DeepThink это само по себе дороже раскрытой панели.
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Text(
                      widget.text.trim(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.5,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
