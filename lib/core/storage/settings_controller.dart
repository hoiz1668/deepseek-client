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
    this.providerId = 'deepseek',
    this.thinking = true,
    this.effort = 'high',
    this.maxTokens = 8192,
    this.themeMode = ThemeMode.dark,
    this.oled = false,
    this.tools = true,
    this.currency = 'RUB',
    this.haptics = true,
    this.sounds = true,
    this.locale = 'system',
    this.onboardingSkipped = false,
    this.systemPrompt = kDefaultSystemPrompt,
    this.agentMaxSteps = defaultAgentMaxSteps,
    this.agentMaxTokens = defaultAgentMaxTokens,
    this.agentMaxCostUsd = defaultAgentMaxCostUsd,
    this.secretMode = false,
    this.autonomousCodeRun = false,
    this.allowWorkspacePackages = false,
    this.notifyOnComplete = true,
    this.backgroundWork = true,
    this.backgroundPermissionAsked = false,
    this.providerModels = const {},
    this.providerAliases = const {},
    this.customProviders = const [],
    this.experimentalProviders = false,
  });

  static const List<String> localeOptions = ['system', 'ru', 'en'];

  static String normalizeLocale(Object? value) {
    if (value is String && localeOptions.contains(value)) return value;
    return 'system';
  }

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

  /// Провайдер по умолчанию. Пока поддержан только официальный DeepSeek;
  /// поле и карта алиасов — задел под 3.4.
  final String providerId;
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

  /// Язык интерфейса: `system`, `ru` или `en`.
  final String locale;

  /// Пользователь нажал «Продолжить без ключа» на онбординге.
  final bool onboardingSkipped;

  /// Инструкция, которая отправляется модели перед каждым запросом.
  /// Пустая строка — системный промт отключён.
  final String systemPrompt;

  /// Максимум шагов инструментов за один запрос пользователя.
  final int agentMaxSteps;

  /// Максимум токенов за один агентный ход.
  final int agentMaxTokens;

  /// Максимум стоимости одного агентного хода в USD.
  final double agentMaxCostUsd;

  /// Автоматически разрешать безопасные инструменты Workspace без
  /// диалогов (автономный агент). Внутреннее имя `secret_mode` сохранено
  /// для совместимости со старыми настройками.
  final bool secretMode;

  /// Разрешать агенту в автономном режиме также запускать код
  /// (`workspace_run`). По умолчанию выключено.
  final bool autonomousCodeRun;

  /// Разрешить агенту устанавливать pure-Python пакеты в Workspace
  /// (`workspace_install_package`). По умолчанию выключено.
  final bool allowWorkspacePackages;

  /// Показывать уведомление о завершении фоновой задачи.
  final bool notifyOnComplete;

  /// Запускать foreground-сервис на время генерации/выполнения скрипта.
  final bool backgroundWork;

  /// Пользователю уже предлагали разрешить уведомления (Android 13+).
  final bool backgroundPermissionAsked;

  /// Модель по умолчанию для каждого провайдера (providerId -> appModelId).
  final Map<String, String> providerModels;

  /// Переопределения маппинга моделей (providerId -> appModelId -> id у
  /// провайдера). Пустая строка означает «вернуть значение профиля».
  final Map<String, Map<String, String>> providerAliases;

  /// Пользовательские профили провайдеров без секретов.
  final List<Map<String, dynamic>> customProviders;

  /// Флаг беты: сторонние провайдеры скрыты, пока пользователь явно не
  /// включит их в расширенных настройках.
  final bool experimentalProviders;

  /// Новое название для UI; оставлено алиасом, чтобы не ломать код 3.1.
  bool get autonomousAgent => secretMode;

  AppSettings copyWith({
    String? model,
    String? providerId,
    bool? thinking,
    String? effort,
    int? maxTokens,
    ThemeMode? themeMode,
    bool? oled,
    bool? tools,
    String? currency,
    bool? haptics,
    bool? sounds,
    String? locale,
    bool? onboardingSkipped,
    String? systemPrompt,
    int? agentMaxSteps,
    int? agentMaxTokens,
    double? agentMaxCostUsd,
    bool? secretMode,
    bool? autonomousCodeRun,
    bool? allowWorkspacePackages,
    bool? notifyOnComplete,
    bool? backgroundWork,
    bool? backgroundPermissionAsked,
    Map<String, String>? providerModels,
    Map<String, Map<String, String>>? providerAliases,
    List<Map<String, dynamic>>? customProviders,
    bool? experimentalProviders,
  }) {
    return AppSettings(
      model: model ?? this.model,
      providerId: providerId ?? this.providerId,
      thinking: thinking ?? this.thinking,
      effort: effort ?? this.effort,
      maxTokens: maxTokens ?? this.maxTokens,
      themeMode: themeMode ?? this.themeMode,
      oled: oled ?? this.oled,
      tools: tools ?? this.tools,
      currency: currency ?? this.currency,
      haptics: haptics ?? this.haptics,
      sounds: sounds ?? this.sounds,
      locale: locale ?? this.locale,
      onboardingSkipped: onboardingSkipped ?? this.onboardingSkipped,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      agentMaxSteps: agentMaxSteps ?? this.agentMaxSteps,
      agentMaxTokens: agentMaxTokens ?? this.agentMaxTokens,
      agentMaxCostUsd: agentMaxCostUsd ?? this.agentMaxCostUsd,
      secretMode: secretMode ?? this.secretMode,
      autonomousCodeRun: autonomousCodeRun ?? this.autonomousCodeRun,
      allowWorkspacePackages:
          allowWorkspacePackages ?? this.allowWorkspacePackages,
      notifyOnComplete: notifyOnComplete ?? this.notifyOnComplete,
      backgroundWork: backgroundWork ?? this.backgroundWork,
      backgroundPermissionAsked:
          backgroundPermissionAsked ?? this.backgroundPermissionAsked,
      providerModels: providerModels ?? this.providerModels,
      providerAliases: providerAliases ?? this.providerAliases,
      customProviders: customProviders ?? this.customProviders,
      experimentalProviders:
          experimentalProviders ?? this.experimentalProviders,
    );
  }

  Map<String, dynamic> toJson() => {
    'model': model,
    'provider_id': providerId,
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
    'locale': locale,
    'onboarding_skipped': onboardingSkipped,
    'system_prompt': systemPrompt,
    'agent_max_steps': agentMaxSteps,
    'agent_max_tokens': agentMaxTokens,
    'agent_max_cost_usd': agentMaxCostUsd,
    'secret_mode': secretMode,
    'autonomous_code_run': autonomousCodeRun,
    'allow_workspace_packages': allowWorkspacePackages,
    'notify_on_complete': notifyOnComplete,
    'background_work': backgroundWork,
    'background_permission_asked': backgroundPermissionAsked,
    'provider_models': providerModels,
    'provider_aliases': providerAliases,
    'custom_providers': customProviders,
    'experimental_providers': experimentalProviders,
  };

  static AppSettings fromJson(Map<String, dynamic> json) {
    final models = <String, String>{};
    final rawModels = json['provider_models'];
    if (rawModels is Map) {
      for (final entry in rawModels.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is String) models[key] = value;
      }
    }
    final aliases = <String, Map<String, String>>{};
    final rawAliases = json['provider_aliases'];
    if (rawAliases is Map) {
      for (final providerEntry in rawAliases.entries) {
        if (providerEntry.key is! String || providerEntry.value is! Map) {
          continue;
        }
        final models = <String, String>{};
        for (final entry in (providerEntry.value as Map).entries) {
          if (entry.key is String && entry.value is String) {
            models[entry.key as String] = entry.value as String;
          }
        }
        if (models.isNotEmpty) {
          aliases[providerEntry.key as String] = models;
        }
      }
    }
    final custom = <Map<String, dynamic>>[];
    final rawCustom = json['custom_providers'];
    if (rawCustom is List) {
      for (final item in rawCustom) {
        if (item is Map) {
          custom.add({
            for (final entry in item.entries)
              if (entry.key is String) entry.key as String: entry.value,
          });
        }
      }
    }
    return AppSettings(
      model: json['model'] as String? ?? 'deepseek-flash',
      providerId: json['provider_id'] as String? ?? 'deepseek',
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
      locale: AppSettings.normalizeLocale(json['locale']),
      onboardingSkipped: json['onboarding_skipped'] as bool? ?? false,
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
      autonomousCodeRun: json['autonomous_code_run'] as bool? ?? false,
      allowWorkspacePackages:
          json['allow_workspace_packages'] as bool? ?? false,
      notifyOnComplete: json['notify_on_complete'] as bool? ?? true,
      backgroundWork: json['background_work'] as bool? ?? true,
      backgroundPermissionAsked:
          json['background_permission_asked'] as bool? ?? false,
      providerModels: models,
      providerAliases: aliases,
      customProviders: custom,
      experimentalProviders: json['experimental_providers'] as bool? ?? false,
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
  String get providerId => _settings.providerId;
  bool get thinking => _settings.thinking;
  String get effort => _settings.effort;
  int get maxTokens => _settings.maxTokens;
  ThemeMode get themeMode => _settings.themeMode;
  bool get oled => _settings.oled;
  bool get tools => _settings.tools;
  String get currency => _settings.currency;
  bool get haptics => _settings.haptics;
  bool get sounds => _settings.sounds;
  String get locale => _settings.locale;
  bool get onboardingSkipped => _settings.onboardingSkipped;
  String get systemPrompt => _settings.systemPrompt;
  bool get systemPromptIsDefault =>
      isDefaultSystemPrompt(_settings.systemPrompt);
  int get agentMaxSteps => _settings.agentMaxSteps;
  int get agentMaxTokens => _settings.agentMaxTokens;
  double get agentMaxCostUsd => _settings.agentMaxCostUsd;
  bool get secretMode => _settings.secretMode;
  bool get autonomousAgent => _settings.secretMode;
  bool get autonomousCodeRun => _settings.autonomousCodeRun;
  bool get allowWorkspacePackages => _settings.allowWorkspacePackages;
  bool get notifyOnComplete => _settings.notifyOnComplete;
  bool get backgroundWork => _settings.backgroundWork;
  bool get backgroundPermissionAsked => _settings.backgroundPermissionAsked;
  Map<String, String> get providerModels => _settings.providerModels;
  Map<String, Map<String, String>> get providerAliases =>
      _settings.providerAliases;
  List<Map<String, dynamic>> get customProviders => _settings.customProviders;
  bool get experimentalProviders => _settings.experimentalProviders;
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

  /// Модель по умолчанию для текущего провайдера. Запоминаем её в
  /// `providerModels`, чтобы при возврате к провайдеру подставилась она.
  Future<void> setModel(String model) => update(
    _settings.copyWith(
      model: model,
      providerModels: {..._settings.providerModels, providerId: model},
    ),
  );

  Future<void> setProviderId(String value) =>
      update(_settings.copyWith(providerId: value));

  /// Переключает провайдера и подставляет его модель по умолчанию.
  Future<void> selectProvider(String providerId, {String? defaultModel}) {
    final remembered = _settings.providerModels[providerId];
    final model = remembered != null && remembered.isNotEmpty
        ? remembered
        : (defaultModel ?? _settings.model);
    return update(
      _settings.copyWith(
        providerId: providerId,
        model: model,
        providerModels: {..._settings.providerModels, providerId: model},
      ),
    );
  }

  /// Переопределяет ID модели у провайдера. Пустая строка сбрасывает
  /// переопределение к значению профиля.
  Future<void> setProviderAlias(
    String providerId,
    String appModel,
    String providerModel,
  ) {
    final next = <String, Map<String, String>>{
      for (final entry in _settings.providerAliases.entries)
        entry.key: Map<String, String>.from(entry.value),
    };
    final models = next.putIfAbsent(providerId, () => {});
    final trimmed = providerModel.trim();
    if (trimmed.isEmpty) {
      models.remove(appModel);
      if (models.isEmpty) next.remove(providerId);
    } else {
      models[appModel] = trimmed;
    }
    return update(_settings.copyWith(providerAliases: next));
  }

  Future<void> setCustomProviders(List<Map<String, dynamic>> providers) =>
      update(_settings.copyWith(customProviders: providers));

  Future<void> setExperimentalProviders(bool value) =>
      update(_settings.copyWith(experimentalProviders: value));
  Future<void> setLocale(String value) =>
      update(_settings.copyWith(locale: AppSettings.normalizeLocale(value)));
  Future<void> setOnboardingSkipped(bool value) =>
      update(_settings.copyWith(onboardingSkipped: value));
  Future<void> setNotifyOnComplete(bool value) =>
      update(_settings.copyWith(notifyOnComplete: value));
  Future<void> setBackgroundWork(bool value) =>
      update(_settings.copyWith(backgroundWork: value));
  Future<void> setBackgroundPermissionAsked(bool value) =>
      update(_settings.copyWith(backgroundPermissionAsked: value));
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
  Future<void> setSecretMode(bool value) => setAutonomous(value);

  /// Включает/выключает автономного агента. При выключении также
  /// сбрасываем разрешение на запуск кода, чтобы при следующем включении
  /// оно снова было выключено по умолчанию.
  Future<void> setAutonomous(bool value) => update(
    _settings.copyWith(
      secretMode: value,
      autonomousCodeRun: value ? _settings.autonomousCodeRun : false,
    ),
  );

  Future<void> setAutonomousCodeRun(bool value) =>
      update(_settings.copyWith(autonomousCodeRun: value));
  Future<void> setAllowWorkspacePackages(bool value) =>
      update(_settings.copyWith(allowWorkspacePackages: value));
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
