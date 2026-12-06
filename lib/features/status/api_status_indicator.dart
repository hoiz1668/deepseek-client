import 'package:flutter/material.dart';

import '../../core/api/api_status.dart';
import '../../core/feedback/app_feedback.dart';
import '../../app/widgets/press_scale.dart';
import '../../l10n/app_strings.dart';

/// Маленькая точка статуса DeepSeek API для AppBar.
class ApiStatusIndicator extends StatefulWidget {
  const ApiStatusIndicator({super.key, required this.controller});

  final ApiStatusController controller;

  @override
  State<ApiStatusIndicator> createState() => _ApiStatusIndicatorState();
}

class _ApiStatusIndicatorState extends State<ApiStatusIndicator>
    with SingleTickerProviderStateMixin {
  final _tooltipKey = GlobalKey<TooltipState>();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncPulse);
    _applyPulse(widget.controller.snapshot.health);
  }

  @override
  void didUpdateWidget(covariant ApiStatusIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_syncPulse);
    widget.controller.addListener(_syncPulse);
    _applyPulse(widget.controller.snapshot.health);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncPulse);
    _pulse.dispose();
    super.dispose();
  }

  void _syncPulse() => _applyPulse(widget.controller.snapshot.health);

  void _applyPulse(ApiHealth health) {
    if (health == ApiHealth.degraded) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      return;
    }
    if (_pulse.isAnimating) _pulse.stop();
    if (_pulse.value != 0) _pulse.value = 0;
  }

  void _showDetails() {
    AppFeedback.selection();
    // Tooltip живёт в overlay и не перехватывает нажатия: в отличие от
    // SnackBar он не закрывает композер, пока пользователь печатает.
    _tooltipKey.currentState?.ensureTooltipVisible();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final snapshot = widget.controller.snapshot;
        final color = _colorFor(snapshot.health);
        final badge =
            snapshot.reason == ApiStatusReason.invalidKey ||
            snapshot.reason == ApiStatusReason.paymentRequired ||
            snapshot.reason == ApiStatusReason.forbidden;

        final theme = Theme.of(context);
        return Tooltip(
          key: _tooltipKey,
          message: snapshot.tooltip,
          triggerMode: TooltipTriggerMode.manual,
          showDuration: const Duration(seconds: 3),
          exitDuration: const Duration(milliseconds: 120),
          enableFeedback: false,
          verticalOffset: 8,
          constraints: const BoxConstraints(maxWidth: 300),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.dividerColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          textStyle: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface,
            height: 1.35,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Semantics(
            button: true,
            label: context.l10n.t('status.semantics', {
              'title': snapshot.title,
            }),
            child: PressScale(
              pressedScale: 0.86,
              child: InkResponse(
                onTap: _showDetails,
                onLongPress: _showDetails,
                radius: 22,
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) {
                      final pulse = snapshot.health == ApiHealth.degraded
                          ? _pulse.value
                          : 0.0;
                      return Transform.scale(
                        scale: 1 + 0.12 * pulse,
                        child: Opacity(opacity: 1 - 0.2 * pulse, child: child),
                      );
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      width: badge ? 12 : 10,
                      height: badge ? 12 : 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        boxShadow: [
                          if (snapshot.health != ApiHealth.unknown)
                            BoxShadow(
                              color: color.withValues(alpha: 0.55),
                              blurRadius: 7,
                              spreadRadius: 0.4,
                            ),
                        ],
                      ),
                      child: badge
                          ? const Center(
                              child: Text(
                                '!',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  height: 1,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Color _colorFor(ApiHealth health) => switch (health) {
    ApiHealth.online => const Color(0xFF34C759),
    // Заметно краснее латунного акцента, чтобы статус не читался как бренд.
    ApiHealth.degraded => const Color(0xFFFF9500),
    ApiHealth.offline => const Color(0xFFFF453A),
    ApiHealth.noNetwork => const Color(0xFF8E8E93),
    ApiHealth.unknown => const Color(0xFF636366),
  };
}
