import 'package:flutter/material.dart';

import '../../core/api/api_status.dart';
import '../../core/feedback/app_feedback.dart';
import '../../app/widgets/press_scale.dart';

/// Маленькая точка статуса DeepSeek API для AppBar.
class ApiStatusIndicator extends StatefulWidget {
  const ApiStatusIndicator({super.key, required this.controller});

  final ApiStatusController controller;

  @override
  State<ApiStatusIndicator> createState() => _ApiStatusIndicatorState();
}

class _ApiStatusIndicatorState extends State<ApiStatusIndicator>
    with SingleTickerProviderStateMixin {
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

  void _showDetails(ApiStatusSnapshot snapshot) {
    AppFeedback.selection();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(snapshot.tooltip),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Проверить',
          onPressed: () {
            AppFeedback.light();
            widget.controller.probe(force: true);
          },
        ),
      ),
    );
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

        return Tooltip(
          message: snapshot.tooltip,
          triggerMode: TooltipTriggerMode.longPress,
          child: Semantics(
            button: true,
            label: 'Статус DeepSeek API: ${snapshot.title}',
            child: PressScale(
              pressedScale: 0.86,
              child: InkResponse(
                onTap: () => _showDetails(snapshot),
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
    ApiHealth.degraded => const Color(0xFFFFB020),
    ApiHealth.offline => const Color(0xFFFF453A),
    ApiHealth.noNetwork => const Color(0xFF8E8E93),
    ApiHealth.unknown => const Color(0xFF636366),
  };
}
