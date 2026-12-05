import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../billing/billing.dart';

class AppSettings {
  const AppSettings({
    this.model = 'deepseek-flash',
    this.thinking = true,
    this.effort = 'high',
    this.themeMode = ThemeMode.dark,
    this.oled = false,
    this.tools = true,
    this.currency = 'RUB',
    this.haptics = true,
    this.sounds = true,
  });

  final String model;
  final bool thinking;
  final String effort;
  final ThemeMode themeMode;

  /// Чистый чёрный фон для OLED-экранов.
  final bool oled;

  /// Разрешить модели вызывать клиентские инструменты.
  final bool tools;
  final String currency;
  final bool haptics;
  final bool sounds;

  AppSettings copyWith({
    String? model,
    bool? thinking,
    String? effort,
    ThemeMode? themeMode,
    bool? oled,
    bool? tools,
    String? currency,
    bool? haptics,
    bool? sounds,
  }) {
    return AppSettings(
      model: model ?? this.model,
      thinking: thinking ?? this.thinking,
      effort: effort ?? this.effort,
      themeMode: themeMode ?? this.themeMode,
      oled: oled ?? this.oled,
      tools: tools ?? this.tools,
      currency: currency ?? this.currency,
      haptics: haptics ?? this.haptics,
      sounds: sounds ?? this.sounds,
    );
  }

  Map<String, dynamic> toJson() => {
    'model': model,
    'thinking': thinking,
    'effort': effort,
    'theme': switch (themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    },
    'oled': oled,
    'tools': tools,
    'currency': currency,
    'haptics': haptics,
    'sounds': sounds,
  };

  static AppSettings fromJson(Map<String, dynamic> json) {
    return AppSettings(
      model: json['model'] as String? ?? 'deepseek-flash',
      thinking: json['thinking'] as bool? ?? true,
      effort: json['effort'] as String? ?? 'high',
      themeMode: switch (json['theme'] as String?) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      },
      oled: json['oled'] as bool? ?? false,
      tools: json['tools'] as bool? ?? true,
      currency: json['currency'] as String? ?? 'RUB',
      haptics: json['haptics'] as bool? ?? true,
      sounds: json['sounds'] as bool? ?? true,
    );
  }
}

class SettingsController extends ChangeNotifier {
  SettingsController._(this._prefs, this._settings, this._rates, this._ratesAt);

  static const String _key = 'app_settings_v1';
  static const String _ratesKey = 'fx_rates_v1';

  final SharedPreferences _prefs;
  AppSettings _settings;
  Map<String, double> _rates;
  DateTime? _ratesAt;

  AppSettings get settings => _settings;
  String get model => _settings.model;
  bool get thinking => _settings.thinking;
  String get effort => _settings.effort;
  ThemeMode get themeMode => _settings.themeMode;
  bool get oled => _settings.oled;
  bool get tools => _settings.tools;
  String get currency => _settings.currency;
  bool get haptics => _settings.haptics;
  bool get sounds => _settings.sounds;
  Map<String, double> get rates => _rates;
  DateTime? get ratesUpdatedAt => _ratesAt;

  static Future<SettingsController> load() async {
    final prefs = await SharedPreferences.getInstance();
    const legacy = FlutterSecureStorage();
    var settings = const AppSettings();

    try {
      // Один раз переносим настройки из старого secure storage в обычные
      // prefs: они не секретны, а Keystore-запись на каждый toggle дорогая.
      final current = prefs.getString(_key);
      final legacyRaw =
          current == null ? await legacy.read(key: _key) : null;
      final raw = current ?? legacyRaw;
      if (raw != null && raw.isNotEmpty) {
        settings = AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (current == null) await prefs.setString(_key, raw);
      }
    } catch (_) {
      // повреждённые настройки — берём значения по умолчанию
    }

    var rates = Map<String, double>.from(kFallbackRates);
    DateTime? ratesAt;
    try {
      final current = prefs.getString(_ratesKey);
      final legacyRaw =
          current == null ? await legacy.read(key: _ratesKey) : null;
      final raw = current ?? legacyRaw;
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final stored = json['rates'];
        if (stored is Map) {
          for (final entry in stored.entries) {
            final value = entry.value;
            if (value is num) rates[entry.key as String] = value.toDouble();
          }
        }
        final at = json['updated_at'] as int?;
        if (at != null) ratesAt = DateTime.fromMillisecondsSinceEpoch(at);
        if (current == null) await prefs.setString(_ratesKey, raw);
      }
    } catch (_) {
      // курсы не загрузились — останутся резервные
    }

    return SettingsController._(prefs, settings, rates, ratesAt);
  }

  Future<void> update(AppSettings next) async {
    _settings = next;
    notifyListeners();
    try {
      await _prefs.setString(_key, jsonEncode(next.toJson()));
    } catch (_) {
      // настройки не критичны
    }
  }

  Future<void> setModel(String model) => update(_settings.copyWith(model: model));
  Future<void> setThinking(bool value) =>
      update(_settings.copyWith(thinking: value));
  Future<void> setEffort(String effort) =>
      update(_settings.copyWith(effort: effort));
  Future<void> setThemeMode(ThemeMode mode) =>
      update(_settings.copyWith(themeMode: mode));
  Future<void> setOled(bool value) =>
      update(_settings.copyWith(oled: value));
  Future<void> setTools(bool value) =>
      update(_settings.copyWith(tools: value));
  Future<void> setCurrency(String code) =>
      update(_settings.copyWith(currency: code));
  Future<void> setHaptics(bool value) =>
      update(_settings.copyWith(haptics: value));
  Future<void> setSounds(bool value) =>
      update(_settings.copyWith(sounds: value));

  /// Обновляет курсы валют. Тихо игнорирует сетевые ошибки.
  Future<bool> refreshRates() async {
    try {
      final response = await http
          .get(Uri.parse('https://open.er-api.com/v6/latest/USD'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return false;

      final json = jsonDecode(response.body);
      final raw = json is Map ? json['rates'] : null;
      if (raw is! Map) return false;

      final next = Map<String, double>.from(_rates);
      for (final code in ['USD', 'RUB', 'CNY', 'EUR']) {
        final value = raw[code];
        if (value is num) next[code] = value.toDouble();
      }
      next['USD'] = 1.0;

      _rates = next;
      _ratesAt = DateTime.now();
      notifyListeners();

      await _prefs.setString(
        _ratesKey,
        jsonEncode({
          'updated_at': _ratesAt!.millisecondsSinceEpoch,
          'rates': _rates,
        }),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Обновляет курсы не чаще раза в сутки.
  Future<void> maybeRefreshRates() async {
    final at = _ratesAt;
    if (at != null && DateTime.now().difference(at) < const Duration(hours: 24)) {
      return;
    }
    await refreshRates();
  }
}
