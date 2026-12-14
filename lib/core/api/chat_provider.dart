import 'dart:io';

import '../billing/billing.dart';

/// Как передавать API-ключ провайдеру.
enum ProviderAuth {
  /// `Authorization: Bearer <key>` — DeepSeek, OpenRouter, SiliconFlow.
  bearer,

  /// `x-api-key: <key>` — некоторые пользовательские шлюзы.
  apiKeyHeader,
}

/// Как проверять ключ при сохранении.
enum ProviderValidation {
  /// `GET {modelsPath}` — официальный DeepSeek и совместимые шлюзы.
  models,

  /// Короткий пробный запрос `POST {chatPath}`. Нужен, если у шлюза нет
  /// `/models`, но есть `/chat/completions`.
  chat,
}

/// Матрица возможностей провайдера. По ней строится тело запроса и UI:
/// неподдерживаемые функции не показываются и не отправляются.
class ProviderCapabilities {
  const ProviderCapabilities({
    this.thinkingObject = false,
    this.reasoningObject = false,
    this.reasoningEffort = false,
    this.enableThinkingBool = false,
    this.serverTools = false,
    this.filesApi = false,
    this.balance = false,
    this.imageInput = false,
    this.usageCacheTokens = false,
    this.streamUsage = true,
  });

  /// DeepSeek-поле `thinking: {type: enabled|disabled}`.
  final bool thinkingObject;

  /// Универсальное поле OpenRouter/RouterAI:
  /// `reasoning: {enabled: bool, effort?: low|high}`. Позволяет явно
  /// выключать размышления, даже если модель включает их по умолчанию.
  final bool reasoningObject;

  /// OpenAI-совместимое поле `reasoning_effort`. Если других способов
  /// выключить размышления нет, при выключенном DeepThink отправляется
  /// `reasoning_effort: none`.
  final bool reasoningEffort;

  /// SiliconFlow-поле `enable_thinking: true|false`.
  final bool enableThinkingBool;

  /// Серверные инструменты `deepseek_web_search` / `deepseek_read_url`.
  final bool serverTools;

  /// Files API DeepSeek (`POST /files`, `file_id` в сообщениях).
  final bool filesApi;

  /// Эндпоинт баланса DeepSeek.
  final bool balance;

  /// Провайдер принимает изображения (через Files API или base64).
  final bool imageInput;

  /// Провайдер возвращает cache-hit/miss токены в usage.
  final bool usageCacheTokens;

  /// Можно передавать `stream_options.include_usage`.
  final bool streamUsage;

  Map<String, dynamic> toJson() => {
    'thinking_object': thinkingObject,
    'reasoning_object': reasoningObject,
    'reasoning_effort': reasoningEffort,
    'enable_thinking': enableThinkingBool,
    'server_tools': serverTools,
    'files_api': filesApi,
    'balance': balance,
    'image_input': imageInput,
    'usage_cache_tokens': usageCacheTokens,
    'stream_usage': streamUsage,
  };

  static ProviderCapabilities fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return ProviderCapabilities(
      thinkingObject: json['thinking_object'] == true,
      reasoningObject: json['reasoning_object'] == true,
      reasoningEffort: json['reasoning_effort'] == true,
      enableThinkingBool: json['enable_thinking'] == true,
      serverTools: json['server_tools'] == true,
      filesApi: json['files_api'] == true,
      balance: json['balance'] == true,
      imageInput: json['image_input'] == true,
      usageCacheTokens: json['usage_cache_tokens'] == true,
      streamUsage: json['stream_usage'] != false,
    );
  }
}

/// Профиль API-провайдера. Содержит только несекретные данные: ключи
/// хранятся отдельно в защищённом хранилище по id провайдера.
class ChatProvider {
  const ChatProvider({
    required this.id,
    required this.label,
    required this.baseUrl,
    this.chatPath = '/chat/completions',
    this.modelsPath = '/models',
    this.auth = ProviderAuth.bearer,
    this.capabilities = const ProviderCapabilities(),
    this.modelAliases = const {},
    this.pricing,
    this.validation = ProviderValidation.models,
    this.builtIn = false,
  });

  final String id;
  final String label;
  final String baseUrl;
  final String chatPath;
  final String modelsPath;
  final ProviderAuth auth;
  final ProviderCapabilities capabilities;

  /// appModelId (`deepseek-flash`, `deepseek-v4-pro`) -> id модели у
  /// провайдера. Пользовательские переопределения накладываются сверху.
  final Map<String, String> modelAliases;

  /// Необязательные тарифы провайдера. Сейчас используется только как
  /// место для будущего override; расчёт идёт по официальным тарифам.
  final Map<String, ModelPrice>? pricing;
  final ProviderValidation validation;
  final bool builtIn;

  String get normalizedBaseUrl => baseUrl.replaceAll(RegExp(r'/+$'), '');

  /// Путь всегда начинается с `/`, чтобы `baseUrl` с `/v1` и без него
  /// склеивались предсказуемо.
  static String _normalizePath(String path) {
    if (path.isEmpty) return '';
    return path.startsWith('/') ? path : '/$path';
  }

  Uri chatUri() => Uri.parse('$normalizedBaseUrl${_normalizePath(chatPath)}');

  Uri modelsUri() =>
      Uri.parse('$normalizedBaseUrl${_normalizePath(modelsPath)}');

  Uri filesUri() => Uri.parse('$normalizedBaseUrl/files');

  Map<String, String> authHeaders(String apiKey) => switch (auth) {
    ProviderAuth.bearer => {'Authorization': 'Bearer $apiKey'},
    ProviderAuth.apiKeyHeader => {'x-api-key': apiKey},
  };

  /// Превращает app-level id модели в id, который ждёт провайдер.
  String resolveModel(String appModel) {
    final mapped = modelAliases[appModel];
    if (mapped != null && mapped.trim().isNotEmpty) return mapped.trim();
    return appModel;
  }

  /// Есть ли у провайдера веб-поиск DeepSeek.
  bool get supportsWebSearch => capabilities.serverTools;

  /// Можно ли показывать кнопку прикрепления файлов.
  bool get supportsAttachments =>
      capabilities.filesApi || capabilities.imageInput;

  /// Можно ли выбрать документ (PDF/Word/текст) — требует Files API.
  bool get supportsDocuments => capabilities.filesApi;

  /// Можно ли прикрепить изображение.
  bool get supportsImages => capabilities.filesApi || capabilities.imageInput;

  /// Поддерживает ли модель режим размышлений в каком-либо виде.
  bool get supportsReasoning =>
      capabilities.thinkingObject ||
      capabilities.reasoningObject ||
      capabilities.reasoningEffort ||
      capabilities.enableThinkingBool;

  ChatProvider withAliasOverrides(Map<String, String>? overrides) {
    if (overrides == null || overrides.isEmpty) return this;
    final merged = <String, String>{...modelAliases};
    for (final entry in overrides.entries) {
      final value = entry.value.trim();
      if (value.isEmpty) {
        merged.remove(entry.key);
      } else {
        merged[entry.key] = value;
      }
    }
    return ChatProvider(
      id: id,
      label: label,
      baseUrl: baseUrl,
      chatPath: chatPath,
      modelsPath: modelsPath,
      auth: auth,
      capabilities: capabilities,
      modelAliases: merged,
      pricing: pricing,
      validation: validation,
      builtIn: builtIn,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'base_url': baseUrl,
    'chat_path': chatPath,
    'models_path': modelsPath,
    'auth': auth.name,
    'capabilities': capabilities.toJson(),
    'model_aliases': modelAliases,
    'validation': validation.name,
  };
}

/// Ошибка проверки URL пользовательского провайдера.
enum ProviderUrlError {
  empty,
  invalid,
  notHttps,
  userInfo,
  missingHost,
  nonStandardPort,
  queryOrFragment,
  privateHost,
}

/// Проверяет формат API-ключа до подстановки в HTTP-заголовок.
/// Управляющие символы запрещены: иначе `HttpHeaders` бросает исключение
/// с полным значением заголовка, которое может попасть в лог.
bool isValidProviderApiKey(String value) {
  final key = value.trim();
  if (key.isEmpty || key.length > 4096) return false;
  for (final code in key.codeUnits) {
    if (code < 0x20 || code == 0x7f) return false;
  }
  return true;
}

/// Проверяет адрес провайдера. В v1 разрешён только HTTPS без логина/пароля
/// в URL, с обычным портом 443. Локальный HTTP сознательно не поддержан.
ProviderUrlError? validateProviderBaseUrl(String value) {
  final text = value.trim();
  if (text.isEmpty) return ProviderUrlError.empty;
  final uri = Uri.tryParse(text);
  if (uri == null) return ProviderUrlError.invalid;
  if (uri.scheme.toLowerCase() != 'https') return ProviderUrlError.notHttps;
  if (uri.userInfo.isNotEmpty) return ProviderUrlError.userInfo;
  if (uri.host.trim().isEmpty) return ProviderUrlError.missingHost;
  if (uri.hasPort && uri.port != 443) return ProviderUrlError.nonStandardPort;
  if (uri.hasQuery || uri.hasFragment) return ProviderUrlError.queryOrFragment;
  if (_isPrivateOrLocalHost(uri.host)) return ProviderUrlError.privateHost;
  return null;
}

/// Запрещает loopback/private/link-local/multicast/IP-literal-адреса
/// локальных сетей, чтобы подмена настроек не превратила клиент в SSRF
/// к службам устройства или локального сегмента.
bool _isPrivateOrLocalHost(String rawHost) {
  var host = rawHost.trim().toLowerCase();
  if (host.startsWith('[') && host.endsWith(']')) {
    host = host.substring(1, host.length - 1);
  }
  if (host.isEmpty) return true;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.internal')) {
    return true;
  }
  var ip = InternetAddress.tryParse(host);
  if (ip == null && host.startsWith('::ffff:')) {
    ip = InternetAddress.tryParse(host.substring(7));
  }
  if (ip == null) return false;
  final bytes = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4 && bytes.length == 4) {
    final a = bytes[0];
    final b = bytes[1];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT
    if (a == 169 && b == 254) return true; // link-local
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 192 && b == 0 && bytes[2] == 0) return true;
    if (a >= 224) return true; // multicast/reserved/broadcast
    return false;
  }
  if (ip.type == InternetAddressType.IPv6 && bytes.length == 16) {
    bool allZero(int from, int to) {
      for (var i = from; i < to; i++) {
        if (bytes[i] != 0) return false;
      }
      return true;
    }

    if (allZero(0, 16)) return true; // ::
    if (allZero(0, 15) && bytes[15] == 1) return true; // ::1
    if ((bytes[0] & 0xfe) == 0xfc) return true; // fc00::/7 ULA
    if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true; // fe80::/10
    if (bytes[0] == 0xff) return true; // multicast
    if (allZero(0, 10) && bytes[10] == 0xff && bytes[11] == 0xff) {
      final v4 = InternetAddress.fromRawAddress(bytes.sublist(12));
      return _isPrivateOrLocalHost(v4.address);
    }
    return false;
  }
  return false;
}
