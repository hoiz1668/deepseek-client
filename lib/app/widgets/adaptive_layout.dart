import 'package:flutter/widgets.dart';

/// Упрощённые window size classes Material 3.
///
/// Приложение работает на телефонах и планшетах, поэтому нам достаточно
/// трёх решений: компактный телефон, широкий телефон/малый планшет и
/// полноценный планшет. Layout выбирается по ширине, а «планшетность» —
/// по короткой стороне: так телефон в ландшафте не получает тяжёлую
/// двухпанельную навигацию, а планшет получает её в обеих ориентациях.
abstract final class AppBreakpoints {
  /// Телефон в ландшафте / маленький планшет.
  static const double medium = 600;

  /// Планшет и десктоп.
  static const double expanded = 840;

  /// Порог короткой стороны для постоянно видимой панели чатов.
  static const double tabletShortestSide = 600;

  /// Максимальная ширина ленты сообщений и поля ввода.
  static const double chatMaxWidth = 840;

  /// Максимальная ширина одноколоночных настроек.
  static const double formMaxWidth = 820;

  static bool isTablet(Size size) => size.shortestSide >= tabletShortestSide;

  /// В горизонтальном телефоне с открытой клавиатурой (особенно SwiftKey)
  /// на шапку не остаётся места: composer либо уезжает под клавиатуру, либо
  /// прячет поле ввода. Пока пользователь печатает, шапку убираем.
  static bool hideAppBarForKeyboard(Size size, {required bool keyboardOpen}) =>
      keyboardOpen && !isTablet(size) && size.height < 520;

  static bool isExpanded(Size size) => size.width >= expanded;

  /// Боковая панель не должна занимать больше ~трети планшета.
  static double sidebarWidth(Size size) {
    if (size.width >= 1100) return 320;
    if (size.width >= 840) return 288;
    return 264;
  }

  /// На планшете даём больше воздуха по краям, на телефоне — экономим.
  static double horizontalPadding(Size size) => isExpanded(size) ? 32 : 16;
}

/// Центрирует контент и ограничивает его читаемую ширину.
///
/// На телефоне ограничение больше экрана и ничего не меняет. На планшете
/// строки не растягиваются на 2000+ физических пикселей, а поле ввода и
/// лента сообщений остаются в одной визуальной колонке.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({
    super.key,
    required this.maxWidth,
    required this.child,
    this.alignment = Alignment.topCenter,
  });

  final double maxWidth;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
