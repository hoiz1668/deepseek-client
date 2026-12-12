import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../billing/billing.dart';
import '../prompts/system_prompt.dart';
import 'fx_rates.dart';

class AppSettings {
  const AppSettings({
    this.model = 'deepseek-flash',
    this.thinking = true,
    this.effort = 'high',
    this.maxTokens = 8192,
    this.themeMode = ThemeMode.dark,
    this.oled = false,
    this.tools = true,
    this.currency = 'RUB',
    this.haptics = true,
    this.sounds = true,
    this.systemPrompt = kDefaultSystemPrompt,
    this.agentMaxSteps = defaultAgentMaxSteps,
    this.agentMaxTokens = defaultAgentMaxTokens,
    this.agentMaxCostUsd = defaultAgentMaxCostUsd,
    this.secretMode = false,
  });

  static const List<int> maxTokensOptions = [8192, 32768, 131072];

  static int normalizeMaxTokens(Object? value) {
    if (value is int && maxTokensOptions.contains(value)) return value;
    return 8192;
  }

  /// Лимиты одного агентного хода. Значения выбраны с запасом: обычный
  /// диалог с инструментами укладывается в них с головой, а бесконечный
  /// цикл или случайно огромный счёт останавливаются.
  static const int defaultAgentMaxSteps = 8;
  static const int defaultAgentMaxTokens = 250000;
  static const double defaultAgentMaxCostUsd = 0.25;

  static const List<int> agentMaxStepsOptions = [4, 8, 16, 32];
  static const List<int> agentMaxTokensOptions = [
    100000,
    250000,
    500000,
    1000000,
  ];
  static const List<double> agentMaxCostOptions = [0.10, 0.25, 0.50, 1.00];

  static int normalizeAgentMaxSteps(Object? value) {
    if (value is int && agentMaxStepsOptions.contains(value)) return value;
    return defaultAgentMaxSteps;
  }

  static int normalizeAgentMaxTokens(Object? value) {
    if (value is int && agentMaxTokensOptions.contains(value)) return value;
    return defaultAgentMaxTokens;
  }

  static double normalizeAgentMaxCost(Object? value) {
    final number = value is num ? value.toDouble() : null;
    if (number != null && agentMaxCostOptions.contains(number)) return number;
    return defaultAgentMaxCostUsd;
  }

  final String model;
  final bool thinking;
  final String effort;
  final int maxTokens;
  final ThemeMode themeMode;

  /// Чистый чёрный фон для OLED-экранов.
  final bool oled;

  /// Разрешить модели вызывать клиентские инструменты.
  final bool tools;
  final String currency;
  final bool haptics;
  final bool sounds;

  /// Инструкция, которая отправляется модели перед каждым запросом.
  /// Пустая строка — системный промт отключён.
  final String systemPrompt;

  /// Максимум шагов инструментов за один запрос пользователя.
  final int agentMaxSteps;

  /// Максимум токенов за один агентный ход.
  final int agentMaxTokens;

  /// Максимум стоимости одного агентного хода в USD.
  final double agentMaxCostUsd;

  /// Автоматически разрешать вызовы инструментов без диалогов.
  ///
  /// Опасно: агент сможет писать файлы и запускать код без подтверждения.
  final bool secretMode;

  AppSettings copyWith({
    String? model,
    bool? thinking,
    String? effort,
    int? maxTokens,
    ThemeMode? themeMode,
    bool? oled,
    bool? tools,
    String? currency,
    bool? haptics,
    bool? sounds,
    String? systemPrompt,
    int? agentMaxSteps,
    int? agentMaxTokens,
    double? agentMaxCostUsd,
    bool? secretMode,
  }) {
    return AppSettings(
      model: model ?? this.model,
      thinking: thinking ?? this.thinking,
      effort: effort ?? this.effort,
      maxTokens: maxTokens ?? this.maxTokens,
      themeMode: themeMode ?? this.themeMode,
      oled: oled ?? this.oled,
      tools: tools ?? this.tools,
      currency: currency ?? this.currency,
      haptics: haptics ?? this.haptics,
      sounds: sounds ?? this.sounds,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      agentMaxSteps: agentMaxSteps ?? this.agentMaxSteps,
      agentMaxTokens: agentMaxTokens ?? this.agentMaxTokens,
      agentMaxCostUsd: agentMaxCostUsd ?? this.agentMaxCostUsd,
      secretMode: secretMode ?? this.secretMode,
    );
  }

  Map<String, dynamic> toJson() => {
    'model': model,
    'thinking': thinking,
    'effort': effort,
    'max_tokens': maxTokens,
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
    'system_prompt': systemPrompt,
    'agent_max_steps': agentMaxSteps,
    'agent_max_tokens': agentMaxTokens,
    'agent_max_cost_usd': agentMaxCostUsd,
    'secret_mode': secretMode,
  };

  static AppSettings fromJson(Map<String, dynamic> json) {
    return AppSettings(
      model: json['model'] as String? ?? 'deepseek-flash',
      thinking: json['thinking'] as bool? ?? true,
      effort: json['effort'] as String? ?? 'high',
      maxTokens: AppSettings.normalizeMaxTokens(json['max_tokens']),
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
      systemPrompt: json['system_prompt'] as String? ?? kDefaultSystemPrompt,
      agentMaxSteps: AppSettings.normalizeAgentMaxSteps(
        json['agent_max_steps'],
      ),
      agentMaxTokens: AppSettings.normalizeAgentMaxTokens(
        json['agent_max_tokens'],
      ),
      agentMaxCostUsd: AppSettings.normalizeAgentMaxCost(
        json['agent_max_cost_usd'],
      ),
      secretMode: json['secret_mode'] as bool? ?? false,
    );
  }
}

class SettingsController extends ChangeNotifier {
  SettingsController._(
    this._prefs,
    this._settings,
    this._rates,
    this._ratesAt,
    this._ratesSource,
  );

  static const String _key = 'app_settings_v1';
  static const String _ratesKey = 'fx_rates_v1';

  final SharedPreferences _prefs;
  AppSettings _settings;
  Map<String, double> _rates;
  DateTime? _ratesAt;
  String? _ratesSource;

  AppSettings get settings => _settings;
  String get model => _settings.model;
  bool get thinking => _settings.thinking;
  String get effort => _settings.effort;
  int get maxTokens => _settings.maxTokens;
  ThemeMode get themeMode => _settings.themeMode;
  bool get oled => _settings.oled;
  bool get tools => _settings.tools;
  String get currency => _settings.currency;
  bool get haptics => _settings.haptics;
  bool get sounds => _settings.sounds;
  String get systemPrompt => _settings.systemPrompt;
  bool get systemPromptIsDefault =>
      isDefaultSystemPrompt(_settings.systemPrompt);
  int get agentMaxSteps => _settings.agentMaxSteps;
  int get agentMaxTokens => _settings.agentMaxTokens;
  double get agentMaxCostUsd => _settings.agentMaxCostUsd;
  bool get secretMode => _settings.secretMode;
  Map<String, double> get rates => _rates;
  DateTime? get ratesUpdatedAt => _ratesAt;
  String? get ratesSource => _ratesSource;

  static Future<SettingsController> load() async {
    final prefs = await SharedPreferences.getInstance();
    const legacy = FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    );
    var settings = const AppSettings();

    try {
      // Один раз переносим настройки из старого secure storage в обычные
      // prefs: они не секретны, а Keystore-запись на каждый toggle дорогая.
      final current = prefs.getString(_key);
      final legacyRaw = current == null ? await legacy.read(key: _key) : null;
      final raw = current ?? legacyRaw;
      if (raw != null && raw.isNotEmpty) {
        settings = AppSettings.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        if (current == null) await prefs.setString(_key, raw);
      }
    } catch (_) {
      // повреждённые настройки — берём значения по умолчанию
    }

    var rates = Map<String, double>.from(kFallbackRates);
    DateTime? ratesAt;
    String? ratesSource;
    try {
      final current = prefs.getString(_ratesKey);
      final legacyRaw = current == null
          ? await legacy.read(key: _ratesKey)
          : null;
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
        ratesSource = json['source'] as String?;
        if (current == null) await prefs.setString(_ratesKey, raw);
      }
    } catch (_) {
      // курсы не загрузились — останутся резервные
    }

    return SettingsController._(prefs, settings, rates, ratesAt, ratesSource);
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

  Future<void> setModel(String model) =>
      update(_settings.copyWith(model: model));
  Future<void> setThinking(bool value) =>
      update(_settings.copyWith(thinking: value));
  Future<void> setEffort(String effort) =>
      update(_settings.copyWith(effort: effort));
  Future<void> setMaxTokens(int value) =>
      update(_settings.copyWith(maxTokens: value));
  Future<void> setThemeMode(ThemeMode mode) =>
      update(_settings.copyWith(themeMode: mode));
  Future<void> setOled(bool value) => update(_settings.copyWith(oled: value));
  Future<void> setTools(bool value) => update(_settings.copyWith(tools: value));
  Future<void> setCurrency(String code) =>
      update(_settings.copyWith(currency: code));
  Future<void> setHaptics(bool value) =>
      update(_settings.copyWith(haptics: value));
  Future<void> setSounds(bool value) =>
      update(_settings.copyWith(sounds: value));
  Future<void> setSystemPrompt(String value) =>
      update(_settings.copyWith(systemPrompt: value));
  Future<void> setAgentMaxSteps(int value) =>
      update(_settings.copyWith(agentMaxSteps: value));
  Future<void> setAgentMaxTokens(int value) =>
      update(_settings.copyWith(agentMaxTokens: value));
  Future<void> setAgentMaxCostUsd(double value) =>
      update(_settings.copyWith(agentMaxCostUsd: value));
  Future<void> setSecretMode(bool value) =>
      update(_settings.copyWith(secretMode: value));
  Future<void> resetSystemPrompt() =>
      update(_settings.copyWith(systemPrompt: kDefaultSystemPrompt));

  /// Обновляет курсы валют. Пробует несколько зеркал по очереди и тихо
  /// игнорирует сетевые ошибки.
  Future<bool> refreshRates() async {
    final result = await fetchFxRates();
    if (result == null) return false;

    _rates = result.rates;
    _ratesAt = DateTime.now();
    _ratesSource = result.source;
    notifyListeners();

    try {
      await _prefs.setString(
        _ratesKey,
        jsonEncode({
          'updated_at': _ratesAt!.millisecondsSinceEpoch,
          'rates': _rates,
          'source': _ratesSource,
        }),
      );
    } catch (_) {
      // Курс уже применён в памяти; сохранение не критично.
    }
    return true;
  }

  /// Обновляет курсы не чаще раза в сутки.
  Future<void> maybeRefreshRates() async {
    final at = _ratesAt;
    // Старые установки хранят курс без источника — после обновления
    // приложения один раз перезапрашиваем, чтобы показать провайдера.
    if (_ratesSource != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(hours: 24)) {
      return;
    }
    await refreshRates();
  }
}
