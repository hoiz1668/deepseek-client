import 'package:uuid/uuid.dart';

import '../../l10n/app_strings.dart';
import '../storage/settings_controller.dart';
import 'chat_provider.dart';

/// Встроенные профили и пользовательские провайдеры из настроек.
class ProviderRegistry {
  ProviderRegistry(Iterable<ChatProvider> providers)
    : _providers = List.unmodifiable(providers);

  factory ProviderRegistry.fromSettings(AppSettings settings) {
    final overrides = settings.providerAliases;
    final custom = <ChatProvider>[];
    final seen = <String>{};
    for (final raw in settings.customProviders) {
      final provider = customProviderFromMap(raw);
      if (provider == null || seen.contains(provider.id)) continue;
      seen.add(provider.id);
      custom.add(provider.withAliasOverrides(overrides[provider.id]));
    }
    return ProviderRegistry([
      deepSeek.withAliasOverrides(overrides[deepSeek.id]),
      openRouter.withAliasOverrides(overrides[openRouter.id]),
      siliconFlow.withAliasOverrides(overrides[siliconFlow.id]),
      ...custom,
    ]);
  }

  final List<ChatProvider> _providers;

  List<ChatProvider> get all => _providers;

  List<String> get ids => [for (final provider in _providers) provider.id];

  ChatProvider? byId(String id) {
    for (final provider in _providers) {
      if (provider.id == id) return provider;
    }
    return null;
  }

  /// Провайдер по умолчанию. Если сохранённый id неизвестен (например,
  /// пользователь удалил профиль), возвращаем официальный DeepSeek.
  ChatProvider providerOrDefault(String id) => byId(id) ?? deepSeek;

  static bool isBuiltInId(String id) =>
      id == deepSeek.id || id == openRouter.id || id == siliconFlow.id;

  static const String officialId = 'deepseek';

  static const ChatProvider deepSeek = ChatProvider(
    id: 'deepseek',
    label: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com',
    auth: ProviderAuth.bearer,
    capabilities: ProviderCapabilities(
      thinkingObject: true,
      reasoningEffort: true,
      serverTools: true,
      filesApi: true,
      balance: true,
      imageInput: true,
      usageCacheTokens: true,
      streamUsage: true,
    ),
    modelAliases: {
      'deepseek-flash': 'deepseek-flash',
      'deepseek-v4-pro': 'deepseek-v4-pro',
    },
    validation: ProviderValidation.models,
    builtIn: true,
  );

  static const ChatProvider openRouter = ChatProvider(
    id: 'openrouter',
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    auth: ProviderAuth.bearer,
    capabilities: ProviderCapabilities(
      thinkingObject: false,
      // OpenRouter понимает reasoning: {enabled, effort}. Именно enabled:
      // false выключает размышления у моделей, где они включены по умолчанию.
      reasoningObject: true,
      reasoningEffort: false,
      serverTools: false,
      filesApi: false,
      balance: false,
      imageInput: false,
      usageCacheTokens: true,
      streamUsage: true,
    ),
    modelAliases: {
      'deepseek-flash': 'deepseek/deepseek-chat',
      'deepseek-v4-pro': 'deepseek/deepseek-r1',
    },
    validation: ProviderValidation.models,
    builtIn: true,
  );

  static const ChatProvider siliconFlow = ChatProvider(
    id: 'siliconflow',
    label: 'SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
    auth: ProviderAuth.bearer,
    capabilities: ProviderCapabilities(
      thinkingObject: false,
      reasoningObject: false,
      reasoningEffort: false,
      enableThinkingBool: true,
      serverTools: false,
      filesApi: false,
      balance: false,
      imageInput: false,
      usageCacheTokens: true,
      streamUsage: true,
    ),
    modelAliases: {
      'deepseek-flash': 'deepseek-ai/DeepSeek-V3.2',
      'deepseek-v4-pro': 'deepseek-ai/DeepSeek-R1',
    },
    validation: ProviderValidation.models,
    builtIn: true,
  );

  static const List<ChatProvider> builtIns = [
    deepSeek,
    openRouter,
    siliconFlow,
  ];

  static const Uuid _uuid = Uuid();

  static String newCustomId() => 'custom-${_uuid.v4().substring(0, 8)}';

  /// Разбирает сохранённый пользовательский профиль. Повреждённые записи
  /// и небезопасные URL отбрасываются, чтобы не отправлять ключ неизвестно
  /// куда.
  static ChatProvider? customProviderFromMap(Map<String, dynamic> raw) {
    final id = raw['id'];
    final baseUrl = raw['base_url'];
    if (id is! String || id.trim().isEmpty) return null;
    if (isBuiltInId(id)) return null;
    if (baseUrl is! String) return null;
    if (validateProviderBaseUrl(baseUrl) != null) return null;
    final labelRaw = raw['label'];
    final label = labelRaw is String && labelRaw.trim().isNotEmpty
        ? labelRaw.trim()
        : id;
    final chatPath = raw['chat_path'];
    final modelsPath = raw['models_path'];
    final aliasesRaw = raw['model_aliases'];
    final aliases = <String, String>{};
    if (aliasesRaw is Map) {
      for (final entry in aliasesRaw.entries) {
        if (entry.key is String && entry.value is String) {
          final value = (entry.value as String).trim();
          if (value.isNotEmpty) aliases[entry.key as String] = value;
        }
      }
    }
    final auth = switch (raw['auth']) {
      'api_key_header' => ProviderAuth.apiKeyHeader,
      _ => ProviderAuth.bearer,
    };
    final validation = switch (raw['validation']) {
      'chat' => ProviderValidation.chat,
      _ => ProviderValidation.models,
    };
    // Старые custom-профили умели только reasoning_effort и не умели
    // выключать размышления: модели с включённым по умолчанию thinking
    // продолжали думать. Переводим такие профили на reasoning: {enabled}.
    final capsRaw = raw['capabilities'];
    var capabilities = ProviderCapabilities.fromJson(capsRaw);
    if (capsRaw is Map &&
        !capsRaw.containsKey('reasoning_object') &&
        capsRaw['reasoning_effort'] == true &&
        capsRaw['thinking_object'] != true &&
        capsRaw['enable_thinking'] != true) {
      capabilities = ProviderCapabilities(
        thinkingObject: capabilities.thinkingObject,
        reasoningObject: true,
        reasoningEffort: false,
        enableThinkingBool: capabilities.enableThinkingBool,
        serverTools: capabilities.serverTools,
        filesApi: capabilities.filesApi,
        balance: capabilities.balance,
        imageInput: capabilities.imageInput,
        usageCacheTokens: capabilities.usageCacheTokens,
        streamUsage: capabilities.streamUsage,
      );
    }
    return ChatProvider(
      id: id.trim(),
      label: label,
      baseUrl: baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      chatPath: chatPath is String && chatPath.trim().isNotEmpty
          ? chatPath.trim()
          : '/chat/completions',
      modelsPath: modelsPath is String && modelsPath.trim().isNotEmpty
          ? modelsPath.trim()
          : '/models',
      auth: auth,
      capabilities: capabilities,
      modelAliases: aliases,
      validation: validation,
      builtIn: false,
    );
  }

  /// Сохраняет профиль в список настроек, заменяя запись с тем же id.
  static List<Map<String, dynamic>> upsertCustom(
    List<Map<String, dynamic>> current,
    ChatProvider provider,
  ) {
    final map = provider.toJson();
    final result = <Map<String, dynamic>>[];
    var replaced = false;
    for (final item in current) {
      if (item['id'] == provider.id) {
        result.add(map);
        replaced = true;
      } else {
        result.add(item);
      }
    }
    if (!replaced) result.add(map);
    return result;
  }

  static List<Map<String, dynamic>> removeCustom(
    List<Map<String, dynamic>> current,
    String id,
  ) => current.where((item) => item['id'] != id).toList(growable: false);
}

/// Человекочитаемое имя провайдера для UI и сообщений об ошибках.
String providerDisplayName(ChatProvider provider) => switch (provider.id) {
  ProviderRegistry.officialId => AppStrings.current.t('providers.deepseek'),
  _ => provider.label,
};
