import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/theme.dart';

void main() {
  test('пункты меню и списков используют один размер', () {
    for (final theme in [AppTheme.dark, AppTheme.oled, AppTheme.light]) {
      final title = theme.listTileTheme.titleTextStyle;
      final subtitle = theme.listTileTheme.subtitleTextStyle;
      final menu = theme.popupMenuTheme.textStyle;

      expect(title?.fontSize, theme.textTheme.bodyMedium?.fontSize);
      expect(menu?.fontSize, theme.textTheme.bodyMedium?.fontSize);
      expect(subtitle?.fontSize, theme.textTheme.bodySmall?.fontSize);
      expect(title?.fontSize, greaterThan(subtitle!.fontSize!));
    }
  });
}
