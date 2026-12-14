import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Палитра Keyhole: латунь на тёплой тьме.
///
/// Обоснование и таблица контрастов — `docs/BRAND.md`, раздел «Палитра».
/// Акцент нельзя задавать одной константой: на тёмном фоне он должен быть светлым
/// (8.7:1), а на белом — тёмным (6.2:1), иначе текст не проходит AA.
/// Поэтому потребители берут `Theme.of(context).colorScheme.primary`.
class AppColors {
  static const Color accentDark = Color(0xFFE3A64B);
  static const Color onAccentDark = Color(0xFF231505);
  static const Color accentLight = Color(0xFF8F5300);
  static const Color onAccentLight = Color(0xFFFFFFFF);

  /// Плитка логотипа. Белый глиф на латуни даёт 2.2:1, поэтому поверх
  /// градиента кладётся тёмный `onAccentDark` (9.9:1 и 5.6:1).
  static const List<Color> brandGradient = [
    Color(0xFFF0B861),
    Color(0xFFD07C3F),
  ];

  static const Color success = Color(0xFF3FA866);
  static const Color successLight = Color(0xFF1F7A43);

  static const Color darkBg = Color(0xFF16130E);
  static const Color darkSurface = Color(0xFF1E1A14);
  static const Color darkSurfaceAlt = Color(0xFF28231B);
  static const Color darkBorder = Color(0xFF332C22);
  static const Color darkText = Color(0xFFF0EAE0);
  static const Color darkMuted = Color(0xFFA79C8E);

  static const Color oledBg = Color(0xFF000000);
  static const Color oledSurface = Color(0xFF0C0A07);
  static const Color oledSurfaceAlt = Color(0xFF17130F);
  static const Color oledBorder = Color(0xFF241F18);

  static const Color lightBg = Color(0xFFFFFFFF);
  static const Color lightSurface = Color(0xFFF8F5F0);
  static const Color lightSurfaceAlt = Color(0xFFEFE9E0);
  static const Color lightBorder = Color(0xFFE2D9CD);
  static const Color lightText = Color(0xFF1A1611);
  static const Color lightMuted = Color(0xFF6B6155);

  static const Color darkError = Color(0xFFFF8A80);
  static const Color darkErrorContainer = Color(0xFF3A2226);
  static const Color darkOnErrorContainer = Color(0xFFFFC9C4);
  static const Color lightError = Color(0xFFB3261E);
  static const Color lightErrorContainer = Color(0xFFFFDAD6);
  static const Color lightOnErrorContainer = Color(0xFF410002);

  static const Color darkWarning = Color(0xFFF2C46B);
  static const Color darkWarningContainer = Color(0xFF3A3220);
  static const Color darkOnWarningContainer = Color(0xFFFFE2A8);
  static const Color lightWarning = Color(0xFF7A5A00);
  static const Color lightWarningContainer = Color(0xFFFFF1CC);
  static const Color lightOnWarningContainer = Color(0xFF4A3A00);
}

class AppTheme {
  static ThemeData get dark => _build(
    brightness: Brightness.dark,
    background: AppColors.darkBg,
    surface: AppColors.darkSurface,
    surfaceAlt: AppColors.darkSurfaceAlt,
    border: AppColors.darkBorder,
    text: AppColors.darkText,
    muted: AppColors.darkMuted,
  );

  /// Чистый чёрный интерфейс для OLED-экранов.
  static ThemeData get oled => _build(
    brightness: Brightness.dark,
    background: AppColors.oledBg,
    surface: AppColors.oledSurface,
    surfaceAlt: AppColors.oledSurfaceAlt,
    border: AppColors.oledBorder,
    text: AppColors.darkText,
    muted: AppColors.darkMuted,
  );

  static ThemeData get light => _build(
    brightness: Brightness.light,
    background: AppColors.lightBg,
    surface: AppColors.lightSurface,
    surfaceAlt: AppColors.lightSurfaceAlt,
    border: AppColors.lightBorder,
    text: AppColors.lightText,
    muted: AppColors.lightMuted,
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color background,
    required Color surface,
    required Color surfaceAlt,
    required Color border,
    required Color text,
    required Color muted,
  }) {
    final isDark = brightness == Brightness.dark;
    final accent = isDark ? AppColors.accentDark : AppColors.accentLight;
    final onAccent = isDark ? AppColors.onAccentDark : AppColors.onAccentLight;
    final base = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final error = isDark ? AppColors.darkError : AppColors.lightError;
    final errorContainer = isDark
        ? AppColors.darkErrorContainer
        : AppColors.lightErrorContainer;
    final onErrorContainer = isDark
        ? AppColors.darkOnErrorContainer
        : AppColors.lightOnErrorContainer;
    final warning = isDark ? AppColors.darkWarning : AppColors.lightWarning;
    final warningContainer = isDark
        ? AppColors.darkWarningContainer
        : AppColors.lightWarningContainer;
    final onWarningContainer = isDark
        ? AppColors.darkOnWarningContainer
        : AppColors.lightOnWarningContainer;

    final scheme = base.copyWith(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: Color.alphaBlend(
        accent.withValues(alpha: isDark ? 0.22 : 0.14),
        surfaceAlt,
      ),
      onPrimaryContainer: text,
      secondary: accent,
      onSecondary: onAccent,
      secondaryContainer: Color.alphaBlend(
        accent.withValues(alpha: isDark ? 0.18 : 0.12),
        surfaceAlt,
      ),
      onSecondaryContainer: text,
      surface: background,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceAlt,
      surfaceContainerHighest: surfaceAlt,
      onSurface: text,
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: border,
      error: error,
      onError: isDark ? const Color(0xFF3A0A08) : Colors.white,
      errorContainer: errorContainer,
      onErrorContainer: onErrorContainer,
      tertiary: warning,
      onTertiary: isDark ? const Color(0xFF3A2A00) : Colors.white,
      tertiaryContainer: warningContainer,
      onTertiaryContainer: onWarningContainer,
    );

    final baseTextTheme = ThemeData(brightness: brightness).textTheme
        .apply(bodyColor: text, displayColor: text);
    final textTheme = baseTextTheme.copyWith(
      bodyMedium: baseTextTheme.bodyMedium?.copyWith(
        fontSize: 15,
        height: 1.45,
      ),
      bodyLarge: baseTextTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.45),
      bodySmall: baseTextTheme.bodySmall?.copyWith(
        fontSize: 12.5,
        height: 1.35,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    final overlayStyle =
        (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: background,
              systemNavigationBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
            );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      textTheme: textTheme,
      dividerColor: border,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyle,
        titleTextStyle: textTheme.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        iconTheme: IconThemeData(color: text),
      ),
      drawerTheme: DrawerThemeData(backgroundColor: surface),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceAlt,
        surfaceTintColor: Colors.transparent,
        // Диалоги не растягиваются на всю ширину планшета: длинные
        // тексты переносятся, а не превращаются в одну строку на 1900 px.
        constraints: const BoxConstraints(maxWidth: 560),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        // Один размер для всех меню, настроек и шторок. Локальные
        // fontSize в отдельных экранах приводили к разнобою.
        titleTextStyle: textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        subtitleTextStyle: textTheme.bodySmall?.copyWith(color: muted),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceAlt,
        surfaceTintColor: Colors.transparent,
        textStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surfaceAlt,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.28),
        selectionHandleColor: accent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accent, width: 1.4),
        ),
        hintStyle: TextStyle(color: muted),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? AppColors.darkSurfaceAlt
            : const Color(0xFF28231B),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      splashFactory: InkSparkle.splashFactory,
    );
  }
}
