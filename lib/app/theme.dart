import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppColors {
  static const Color accent = Color(0xFF4D6BFE);
  static const Color success = Color(0xFF2E9D57);

  static const Color darkBg = Color(0xFF141518);
  static const Color darkSurface = Color(0xFF1D1F24);
  static const Color darkSurfaceAlt = Color(0xFF2A2D34);
  static const Color darkBorder = Color(0xFF2E3138);
  static const Color darkText = Color(0xFFECEDEF);
  static const Color darkMuted = Color(0xFF9AA0A8);

  static const Color oledBg = Color(0xFF000000);
  static const Color oledSurface = Color(0xFF0B0B0C);
  static const Color oledSurfaceAlt = Color(0xFF161718);
  static const Color oledBorder = Color(0xFF232427);

  static const Color lightBg = Color(0xFFFFFFFF);
  static const Color lightSurface = Color(0xFFF2F4F7);
  static const Color lightSurfaceAlt = Color(0xFFE7EAF0);
  static const Color lightBorder = Color(0xFFE0E4EA);
  static const Color lightText = Color(0xFF17181A);
  static const Color lightMuted = Color(0xFF6C727A);

  static const Color darkError = Color(0xFFFF8A80);
  static const Color darkErrorContainer = Color(0xFF3A2226);
  static const Color darkOnErrorContainer = Color(0xFFFFC9C4);
  static const Color lightError = Color(0xFFB3261E);
  static const Color lightErrorContainer = Color(0xFFFFDAD6);
  static const Color lightOnErrorContainer = Color(0xFF410002);

  static const Color darkWarning = Color(0xFFFFD27A);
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
    final base = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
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
      primary: AppColors.accent,
      onPrimary: Colors.white,
      primaryContainer: Color.alphaBlend(
        AppColors.accent.withValues(alpha: isDark ? 0.22 : 0.14),
        surfaceAlt,
      ),
      onPrimaryContainer: text,
      secondary: AppColors.accent,
      onSecondary: Colors.white,
      secondaryContainer: Color.alphaBlend(
        AppColors.accent.withValues(alpha: isDark ? 0.18 : 0.12),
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

    final textTheme = ThemeData(brightness: brightness).textTheme
        .apply(bodyColor: text, displayColor: text);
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
      textTheme: textTheme.copyWith(
        bodyMedium: textTheme.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
        bodyLarge: textTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.45),
        titleMedium: textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceAlt,
        surfaceTintColor: Colors.transparent,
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
        cursorColor: AppColors.accent,
        selectionColor: AppColors.accent.withValues(alpha: 0.28),
        selectionHandleColor: AppColors.accent,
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
          borderSide: const BorderSide(color: AppColors.accent, width: 1.4),
        ),
        hintStyle: TextStyle(color: muted),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? AppColors.darkSurfaceAlt
            : const Color(0xFF2A2D34),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      splashFactory: InkSparkle.splashFactory,
    );
  }
}
