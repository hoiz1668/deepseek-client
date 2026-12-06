import 'package:flutter/material.dart';

import '../theme.dart';

/// Плитка логотипа: латунный градиент и тёмная замочная скважина.
///
/// Геометрия повторяет `tool/generate_icon.py`, чтобы иконка в лончере и
/// логотип в интерфейсе были одним знаком.
class KeyholeLogo extends StatelessWidget {
  const KeyholeLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.31),
        gradient: const LinearGradient(
          colors: AppColors.brandGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: CustomPaint(painter: const _KeyholePainter()),
    );
  }
}

class _KeyholePainter extends CustomPainter {
  const _KeyholePainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Координаты заданы в системе 1024×1024 — как в генераторе иконки.
    final k = size.width / 1024;
    final cx = 512 * k;
    final circleR = 133 * k;
    final circleCy = 363.5 * k;

    final path = Path()
      ..addOval(
        Rect.fromCircle(center: Offset(cx, circleCy), radius: circleR),
      );

    final topY = circleCy + circleR * 0.95;
    final bottomY = circleCy + circleR * 2.95;
    final topHalf = circleR * 0.33;
    final bottomHalf = circleR * 0.72;

    path.addPolygon(
      [
        Offset(cx - topHalf, topY),
        Offset(cx + topHalf, topY),
        Offset(cx + bottomHalf, bottomY),
        Offset(cx - bottomHalf, bottomY),
      ],
      true,
    );
    path.addOval(
      Rect.fromCenter(
        center: Offset(cx, bottomY),
        width: bottomHalf * 2,
        height: bottomHalf * 0.84,
      ),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.onAccentDark
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_KeyholePainter oldDelegate) => false;
}
