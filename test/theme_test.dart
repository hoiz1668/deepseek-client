import 'dart:math';

import 'package:ownkey/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Относительная яркость по WCAG 2.x.
double _luminance(Color color) {
  double channel(double value) {
    return value <= 0.03928
        ? value / 12.92
        : pow((value + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

double contrast(Color a, Color b) {
  final first = _luminance(a);
  final second = _luminance(b);
  return (max(first, second) + 0.05) / (min(first, second) + 0.05);
}

void main() {
  test('акцент темы совпадает с токенами палитры', () {
    expect(AppTheme.dark.colorScheme.primary, AppColors.accentDark);
    expect(AppTheme.dark.colorScheme.onPrimary, AppColors.onAccentDark);
    expect(AppTheme.light.colorScheme.primary, AppColors.accentLight);
    expect(AppTheme.light.colorScheme.onPrimary, AppColors.onAccentLight);
    expect(AppTheme.oled.colorScheme.primary, AppColors.accentDark);
  });

  test('текст и акцент проходят WCAG AA на своих фонах', () {
    // 4.5:1 — обычный текст, 3:1 — крупный текст и элементы управления.
    final checks = <String, double Function()>{
      'dark text on bg': () => contrast(AppColors.darkText, AppColors.darkBg),
      'dark muted on bg': () =>
          contrast(AppColors.darkMuted, AppColors.darkBg),
      'dark accent on bg': () =>
          contrast(AppColors.accentDark, AppColors.darkBg),
      'dark accent on surfaceAlt': () =>
          contrast(AppColors.accentDark, AppColors.darkSurfaceAlt),
      'dark onAccent on accent': () =>
          contrast(AppColors.onAccentDark, AppColors.accentDark),
      'dark accent on oled bg': () =>
          contrast(AppColors.accentDark, AppColors.oledBg),
      'dark success on bg': () =>
          contrast(AppColors.success, AppColors.darkBg),
      'light text on bg': () =>
          contrast(AppColors.lightText, AppColors.lightBg),
      'light muted on bg': () =>
          contrast(AppColors.lightMuted, AppColors.lightBg),
      'light accent on bg': () =>
          contrast(AppColors.accentLight, AppColors.lightBg),
      'light white on accent': () =>
          contrast(AppColors.onAccentLight, AppColors.accentLight),
      'light success on bg': () =>
          contrast(AppColors.successLight, AppColors.lightBg),
    };

    for (final entry in checks.entries) {
      expect(
        entry.value(),
        greaterThanOrEqualTo(4.5),
        reason: '${entry.key} должен проходить AA',
      );
    }
  });

  test('глиф на градиенте логотипа читается', () {
    for (final stop in AppColors.brandGradient) {
      expect(
        contrast(AppColors.onAccentDark, stop),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}
