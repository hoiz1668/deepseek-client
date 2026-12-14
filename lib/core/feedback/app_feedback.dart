import 'dart:async';

import 'package:flutter/services.dart';

import 'sound_player.dart';

enum AppFeedbackTone {
  selection,
  light,
  medium,
  heavy,
  success,
  warning,
  error,
}

/// Единая точка тактильной отдачи и звуков интерфейса.
///
/// Настройки хранятся в SettingsController, а сюда попадают через
/// [configure] из корневого виджета. Если пользователь выключил вибрацию
/// или звук, все вызовы становятся бесшумными.
class AppFeedback {
  AppFeedback._();

  static const String successAsset = 'assets/sounds/success.wav';
  static const String errorAsset = 'assets/sounds/error.wav';

  static bool hapticsEnabled = true;
  static bool soundsEnabled = true;

  /// Плеер можно подменить в тестах.
  static AppSoundPlayer soundPlayer = AudioPlayersSoundPlayer();

  static void configure({required bool haptics, required bool sounds}) {
    hapticsEnabled = haptics;
    soundsEnabled = sounds;
  }

  /// Прогревает короткие звуки при старте, чтобы первый успех/ошибка не
  /// подвисали на загрузке ассета.
  static void preload() {
    unawaited(
      soundPlayer.preload([successAsset, errorAsset]).catchError((Object _) {}),
    );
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

  /// Фоновая задача завершилась успешно.
  static void taskCompleted() {
    if (hapticsEnabled) HapticFeedback.lightImpact();
    if (soundsEnabled) unawaited(_playAsset(successAsset));
  }

  /// Фоновая задача завершилась ошибкой.
  static void taskFailed() {
    if (hapticsEnabled) HapticFeedback.mediumImpact();
    if (soundsEnabled) unawaited(_playAsset(errorAsset));
  }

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
        unawaited(_playAsset(successAsset));
        break;
      case AppFeedbackTone.heavy:
      case AppFeedbackTone.error:
        unawaited(_playAsset(errorAsset));
        break;
    }
  }

  static Future<void> _playAsset(String asset) async {
    try {
      final ok = await soundPlayer.play(asset);
      if (!ok) {
        SystemSound.play(
          asset == errorAsset ? SystemSoundType.alert : SystemSoundType.click,
        );
      }
    } catch (_) {
      SystemSound.play(
        asset == errorAsset ? SystemSoundType.alert : SystemSoundType.click,
      );
    }
  }
}
