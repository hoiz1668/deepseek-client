import 'package:flutter/material.dart';

import 'adaptive_layout.dart';

/// Показывает нижнюю шторку.
///
/// На телефоне это обычный modal bottom sheet. На планшете шторка должна
/// жить в панели чата, а не центрироваться по всему экрану (список чатов
/// занимает левую колонку). Для этого используется general dialog с
/// отступом слева на ширину сайдбара.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 560,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  final size = MediaQuery.sizeOf(context);
  if (!AppBreakpoints.isTablet(size)) {
    return showModalBottomSheet<T>(
      context: context,
      constraints: BoxConstraints(maxWidth: maxWidth),
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      builder: builder,
    );
  }

  final leftInset = AppBreakpoints.sidebarWidth(size) + 1;
  final theme = Theme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: isDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, animation, secondaryAnimation) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(left: leftInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(top: false, child: builder(context)),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}
