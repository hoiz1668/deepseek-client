import 'package:flutter/services.dart';

enum AppFeedbackTone {
  selection,
  light,
  medium,
  heavy,
  success,
  warning,
  error,
}

/// Единая точка тактильной отдачи и системных звуков.
///
/// Настройки хранятся в SettingsController, а сюда попадают через
/// [configure] из корневого виджета. Если пользователь выключил вибрацию
/// или звук, все вызовы становятся бесшумными.
class AppFeedback {
  AppFeedback._();

  static bool hapticsEnabled = true;
  static bool soundsEnabled = true;

  static void configure({required bool haptics, required bool sounds}) {
    hapticsEnabled = haptics;
    soundsEnabled = sounds;
  }

  static void selection() => play(AppFeedbackTone.selection);

  static void light() => play(AppFeedbackTone.light);

  static void medium() => play(AppFeedbackTone.medium);

  static void heavy() => play(AppFeedbackTone.heavy);

  /// Отправка сообщения — единственное «громкое» касание в повседневном
  /// сценарии: лёгкий импульс плюс короткий системный щелчок.
  static void send() {
    if (hapticsEnabled) HapticFeedback.lightImpact();
    if (soundsEnabled) SystemSound.play(SystemSoundType.click);
  }

  static void success() => play(AppFeedbackTone.success);

  static void warning() => play(AppFeedbackTone.warning);

  static void error() => play(AppFeedbackTone.error);

  static void play(AppFeedbackTone tone) {
    if (hapticsEnabled) {
      switch (tone) {
        case AppFeedbackTone.selection:
          HapticFeedback.selectionClick();
          break;
        case AppFeedbackTone.light:
        case AppFeedbackTone.success:
          HapticFeedback.lightImpact();
          break;
        case AppFeedbackTone.medium:
        case AppFeedbackTone.warning:
          HapticFeedback.mediumImpact();
          break;
        case AppFeedbackTone.heavy:
        case AppFeedbackTone.error:
          HapticFeedback.heavyImpact();
          break;
      }
    }

    if (!soundsEnabled) return;
    switch (tone) {
      case AppFeedbackTone.selection:
      case AppFeedbackTone.light:
      case AppFeedbackTone.medium:
        // Навигационные касания остаются тихими: только тактильная отдача.
        break;
      case AppFeedbackTone.success:
      case AppFeedbackTone.warning:
        SystemSound.play(SystemSoundType.click);
        break;
      case AppFeedbackTone.heavy:
      case AppFeedbackTone.error:
        SystemSound.play(SystemSoundType.alert);
        break;
    }
  }
}
