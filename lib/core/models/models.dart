import 'dart:convert';

enum MessageRole { user, assistant, system }

MessageRole roleFromDb(String value) => switch (value) {
  'user' => MessageRole.user,
  'assistant' => MessageRole.assistant,
  _ => MessageRole.system,
};

enum MessageStatus { done, streaming, error, cancelled, awaitingTool }

MessageStatus statusFromDb(String value) => switch (value) {
  'streaming' => MessageStatus.streaming,
  'error' => MessageStatus.error,
  'cancelled' => MessageStatus.cancelled,
  // `awaitingTool` — старое (ошибочное) значение, которое успели записать
  // предыдущие версии приложения. Читаем оба варианта.
  'awaiting_tool' || 'awaitingTool' => MessageStatus.awaitingTool,
  _ => MessageStatus.done,
};

/// Каноническое значение статуса для БД. Не используем `status.name`
/// напрямую: для `awaitingTool` он даёт `awaitingTool` вместо
/// `awaiting_tool`, и после перезапуска статус теряется.
String statusToDb(MessageStatus status) => switch (status) {
  MessageStatus.awaitingTool => 'awaiting_tool',
  _ => status.name,
};

/// Сколько токенов ушло на ответ и сколько это стоило (в долларах).
class TokenUsage {
  const TokenUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
    this.cacheHitTokens = 0,
    this.cacheMissTokens = 0,
    this.costUsd = 0,
    this.model = '',
  });

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int cacheHitTokens;
  final int cacheMissTokens;
  final double costUsd;
  final String model;

  bool get isEmpty => promptTokens == 0 && completionTokens == 0;

  Map<String, dynamic> toJson() => {
    'prompt_tokens': promptTokens,
    'completion_tokens': completionTokens,
    'total_tokens': totalTokens,
    'cache_hit_tokens': cacheHitTokens,
    'cache_miss_tokens': cacheMissTokens,
    'cost_usd': costUsd,
    'model': model,
  };

  static TokenUsage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    return TokenUsage(
      promptTokens: json['prompt_tokens'] as int? ?? 0,
      completionTokens: json['completion_tokens'] as int? ?? 0,
      totalTokens: json['total_tokens'] as int? ?? 0,
      cacheHitTokens: json['cache_hit_tokens'] as int? ?? 0,
      cacheMissTokens: json['cache_miss_tokens'] as int? ?? 0,
      costUsd: (json['cost_usd'] as num?)?.toDouble() ?? 0,
      model: json['model'] as String? ?? '',
    );
  }

  TokenUsage withCost({required double costUsd, required String model}) {
    return TokenUsage(
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
      cacheHitTokens: cacheHitTokens,
      cacheMissTokens: cacheMissTokens,
      costUsd: costUsd,
      model: model,
    );
  }
}

/// Файл, загруженный в Files API и прикреплённый к сообщению.
class Attachment {
  const Attachment({
    required this.fileId,
    required this.filename,
    this.mime,
    this.bytes = 0,
    this.isImage = false,
    this.localPath,
  });

  final String fileId;
  final String filename;
  final String? mime;
  final int bytes;
  final bool isImage;

  /// Локальная копия для превью. Может отсутствовать.
  final String? localPath;

  Map<String, dynamic> toJson() => {
    'file_id': fileId,
    'filename': filename,
    if (mime != null) 'mime': mime,
    'bytes': bytes,
    'is_image': isImage,
    if (localPath != null) 'local_path': localPath,
  };

  static Attachment fromJson(Map<String, dynamic> json) => Attachment(
    fileId: json['file_id'] as String? ?? '',
    filename: json['filename'] as String? ?? 'file',
    mime: json['mime'] as String?,
    bytes: json['bytes'] as int? ?? 0,
    isImage: json['is_image'] as bool? ?? false,
    localPath: json['local_path'] as String?,
  );
}

/// Ссылка-источник, на которую ссылается ответ.
class Citation {
  const Citation({
    required this.url,
    required this.title,
    required this.startIndex,
    required this.endIndex,
  });

  final String url;
  final String title;
  final int startIndex;
  final int endIndex;

  static Citation? tryParse(Map<String, dynamic> json) {
    final citation = json['url_citation'];
    if (citation is! Map) return null;
    final url = citation['url'] as String?;
    if (url == null || url.isEmpty) return null;
    return Citation(
      url: url,
      title: (citation['title'] as String?) ?? url,
      startIndex: citation['start_index'] as int? ?? 0,
      endIndex: citation['end_index'] as int? ?? 0,
    );
  }
}

class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    required this.titleAuto,
    required this.model,
    this.providerId = 'deepseek',
    required this.thinking,
    required this.effort,
    required this.createdAt,
    required this.updatedAt,
    this.webSearch = false,
    this.pinned = false,
    this.preview = '',
    this.draft = '',
    this.currentMessageId,
  });

  final String id;
  final String title;
  final bool titleAuto;
  final String model;

  /// Идентификатор API-провайдера, к которому относится чат.
  /// Пока это всегда `deepseek`, но поле нужно для миграции 3.4.
  final String providerId;
  final bool thinking;
  final String effort;
  final bool webSearch;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool pinned;
  final String preview;

  /// Неотправленный текст. Нужен для превью в истории до первого сообщения.
  final String draft;

  /// Последнее сообщение текущей ветки.
  final String? currentMessageId;

  Conversation copyWith({
    String? title,
    bool? titleAuto,
    String? model,
    String? providerId,
    bool? thinking,
    String? effort,
    bool? webSearch,
    DateTime? updatedAt,
    bool? pinned,
    String? preview,
    String? draft,
    String? currentMessageId,
  }) {
    return Conversation(
      id: id,
      title: title ?? this.title,
      titleAuto: titleAuto ?? this.titleAuto,
      model: model ?? this.model,
      providerId: providerId ?? this.providerId,
      thinking: thinking ?? this.thinking,
      effort: effort ?? this.effort,
      webSearch: webSearch ?? this.webSearch,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      pinned: pinned ?? this.pinned,
      preview: preview ?? this.preview,
      draft: draft ?? this.draft,
      currentMessageId: currentMessageId ?? this.currentMessageId,
    );
  }

  Map<String, Object?> toDb() => {
    'id': id,
    'title': title,
    'title_auto': titleAuto ? 1 : 0,
    'model': model,
    'provider_id': providerId,
    'thinking': thinking ? 1 : 0,
    'effort': effort,
    'web_search': webSearch ? 1 : 0,
    'pinned': pinned ? 1 : 0,
    'preview': preview,
    'current_message_id': currentMessageId,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
  };

  static Conversation fromDb(Map<String, Object?> row) => Conversation(
    id: row['id'] as String,
    title: row['title'] as String? ?? '',
    titleAuto: (row['title_auto'] as int? ?? 1) == 1,
    model: row['model'] as String? ?? 'deepseek-flash',
    providerId: row['provider_id'] as String? ?? 'deepseek',
    thinking: (row['thinking'] as int? ?? 1) == 1,
    effort: row['effort'] as String? ?? 'high',
    webSearch: (row['web_search'] as int? ?? 0) == 1,
    pinned: (row['pinned'] as int? ?? 0) == 1,
    preview: row['preview'] as String? ?? '',
    draft: row['draft_text'] as String? ?? '',
    currentMessageId: row['current_message_id'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int? ?? 0,
    ),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      row['updated_at'] as int? ?? 0,
    ),
  );
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.conversationId,
    required this.seq,
    required this.role,
    required this.createdAt,
    this.content = '',
    this.reasoning = '',
    this.status = MessageStatus.done,
    this.error,
    List<Attachment>? attachments,
    String? attachmentsJson,
    this.blocksJson,
    this.citationsJson,
    TokenUsage? usage,
    String? usageJson,
    this.variant = 0,
    this.active = true,
    this.toolCallsJson,
    this.toolResultsJson,
    this.parentId,
  }) : _explicitAttachments = attachments,
       _attachmentsJson = attachmentsJson,
       _explicitUsage = usage,
       _usageJson = usageJson;

  final String id;
  final String conversationId;
  final int seq;
  final MessageRole role;
  final DateTime createdAt;
  final String content;
  final String reasoning;
  final MessageStatus status;
  final String? error;

  final List<Attachment>? _explicitAttachments;
  final String? _attachmentsJson;
  List<Attachment>? _attachmentsCache;

  final TokenUsage? _explicitUsage;
  final String? _usageJson;
  TokenUsage? _usageCache;
  bool _usageParsed = false;

  /// Вложения, отправленные вместе с этим сообщением. Для сообщений из БД
  /// JSON разбирается лениво: открытие длинного чата не парсит вложения всех
  /// исторических сообщений.
  List<Attachment> get attachments {
    final cached = _attachmentsCache;
    if (cached != null) return cached;
    if (_explicitAttachments != null) {
      return _attachmentsCache = _explicitAttachments;
    }
    final raw = _attachmentsJson;
    if (raw == null || raw.isEmpty) return _attachmentsCache = const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return _attachmentsCache = const [];
      return _attachmentsCache = list
          .whereType<Map<String, dynamic>>()
          .map(Attachment.fromJson)
          .toList(growable: false);
    } catch (_) {
      return _attachmentsCache = const [];
    }
  }

  /// Сырой JSON `server_tool_calls` — его нужно возвращать в API дословно.
  final String? blocksJson;

  /// Сырой JSON `annotations` с цитатами.
  final String? citationsJson;

  /// Токены и стоимость этого ответа.
  ///
  /// Как и остальные JSON-поля, разбор откладывается до первого обращения:
  /// открытие большого чата не должно декодировать `usage_json` у сотен
  /// исторических ответов.
  TokenUsage? get usage {
    if (_usageParsed) return _usageCache;
    _usageParsed = true;
    _usageCache = _explicitUsage ?? _parseUsage(_usageJson);
    return _usageCache;
  }

  /// Номер варианта ответа на этот шаг. 0 — первый.
  final int variant;

  /// Показывается ли сообщение в текущей ветке.
  final bool active;

  /// Запрошенные моделью вызовы функций: `[{id, name, arguments}]`.
  final String? toolCallsJson;

  /// Результаты выполненных вызовов: `[{id, content, ok}]`.
  final String? toolResultsJson;

  /// Родительское сообщение в дереве веток.
  final String? parentId;

  // JSON-поля разбираются лениво и кэшируются на время жизни объекта.
  // Это важно: один и тот же исторический ChatMessage переиспользуется
  // при каждой перерисовке списка и при каждом тике стрима.
  List<Citation>? _citationsCache;
  List<Map<String, dynamic>>? _toolCallsCache;
  List<Map<String, dynamic>>? _functionCallsCache;
  List<Map<String, dynamic>>? _toolResultsCache;

  bool get hasReasoning => reasoning.trim().isNotEmpty;
  bool get isAssistant => role == MessageRole.assistant;

  List<Citation> get citations {
    final cached = _citationsCache;
    if (cached != null) return cached;

    final raw = citationsJson;
    if (raw == null || raw.isEmpty) {
      return _citationsCache = const [];
    }
    try {
      final list = jsonDecode(raw);
      if (list is! List) return _citationsCache = const [];
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(Citation.tryParse)
          .whereType<Citation>()
          .toList(growable: false);
      return _citationsCache = parsed;
    } catch (_) {
      return _citationsCache = const [];
    }
  }

  /// Шаги веб-поиска/чтения ссылок, отрисованные из сырого ответа.
  List<Map<String, dynamic>> get toolCalls {
    final cached = _toolCallsCache;
    if (cached != null) return cached;

    final raw = blocksJson;
    if (raw == null || raw.isEmpty) {
      return _toolCallsCache = const [];
    }
    try {
      final steps = jsonDecode(raw);
      if (steps is! List) return _toolCallsCache = const [];
      final calls = <Map<String, dynamic>>[];
      for (final step in steps) {
        if (step is! Map) continue;
        final stepCalls = step['calls'];
        if (stepCalls is! List) continue;
        for (final call in stepCalls) {
          if (call is Map<String, dynamic>) calls.add(call);
        }
      }
      return _toolCallsCache = calls;
    } catch (_) {
      return _toolCallsCache = const [];
    }
  }

  ChatMessage copyWith({
    String? content,
    String? reasoning,
    MessageStatus? status,
    String? error,
    bool clearError = false,
    List<Attachment>? attachments,
    String? blocksJson,
    bool clearBlocksJson = false,
    String? citationsJson,
    bool clearCitationsJson = false,
    TokenUsage? usage,
    bool clearUsage = false,
    int? variant,
    bool? active,
    String? toolCallsJson,
    bool clearToolCallsJson = false,
    String? toolResultsJson,
    bool clearToolResultsJson = false,
    String? parentId,
    bool clearParentId = false,
  }) {
    return ChatMessage(
      id: id,
      conversationId: conversationId,
      seq: seq,
      role: role,
      createdAt: createdAt,
      content: content ?? this.content,
      reasoning: reasoning ?? this.reasoning,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      attachments: attachments ?? _explicitAttachments,
      attachmentsJson: attachments == null ? _attachmentsJson : null,
      blocksJson: clearBlocksJson ? null : (blocksJson ?? this.blocksJson),
      citationsJson: clearCitationsJson
          ? null
          : (citationsJson ?? this.citationsJson),
      usage: clearUsage ? null : (usage ?? _explicitUsage),
      usageJson: clearUsage || usage != null || _explicitUsage != null
          ? null
          : _usageJson,
      variant: variant ?? this.variant,
      active: active ?? this.active,
      toolCallsJson: clearToolCallsJson
          ? null
          : (toolCallsJson ?? this.toolCallsJson),
      toolResultsJson: clearToolResultsJson
          ? null
          : (toolResultsJson ?? this.toolResultsJson),
      parentId: clearParentId ? null : (parentId ?? this.parentId),
    );
  }

  /// Безопасно разбирает `server_tool_calls` для повторной отправки в API.
  /// Возвращает null, если JSON повреждён или имеет неожиданную форму:
  /// такие блоки нельзя отправлять и из-за них нельзя ронять весь запрос.
  static List<dynamic>? tryParseServerToolCalls(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    // Блоки инструментов не должны быть произвольно большими: это также
    // защищает от раздутого/повреждённого JSON в истории.
    if (raw.length > 2 * 1024 * 1024) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.every((item) => item is Map)) {
        return decoded;
      }
    } catch (_) {
      // Повреждённые данные из БД/импорта игнорируем.
    }
    return null;
  }

  /// Вызовы функций, запрошенные моделью.
  List<Map<String, dynamic>> get functionCalls {
    final cached = _functionCallsCache;
    if (cached != null) return cached;

    final raw = toolCallsJson;
    if (raw == null || raw.isEmpty) {
      return _functionCallsCache = const [];
    }
    try {
      final list = jsonDecode(raw);
      if (list is! List) return _functionCallsCache = const [];
      return _functionCallsCache = list
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
    } catch (_) {
      return _functionCallsCache = const [];
    }
  }

  List<Map<String, dynamic>> get toolResults {
    final cached = _toolResultsCache;
    if (cached != null) return cached;

    final raw = toolResultsJson;
    if (raw == null || raw.isEmpty) {
      return _toolResultsCache = const [];
    }
    try {
      final list = jsonDecode(raw);
      if (list is! List) return _toolResultsCache = const [];
      return _toolResultsCache = list.whereType<Map<String, dynamic>>().toList(
        growable: false,
      );
    } catch (_) {
      return _toolResultsCache = const [];
    }
  }

  /// Сколько вызовов ещё ждут решения пользователя.
  List<Map<String, dynamic>> get pendingToolCalls {
    if (status != MessageStatus.awaitingTool) return const [];
    final done = toolResults.map((r) => r['id']).toSet();
    return functionCalls.where((c) => !done.contains(c['id'])).toList();
  }

  Map<String, Object?> toDb() => {
    'id': id,
    'conversation_id': conversationId,
    'seq': seq,
    'role': role.name,
    'content': content,
    'reasoning': reasoning,
    'status': statusToDb(status),
    'error': error,
    'attachments_json': attachments.isEmpty
        ? null
        : jsonEncode(attachments.map((a) => a.toJson()).toList()),
    'blocks_json': blocksJson,
    'citations_json': citationsJson,
    'usage_json': usage == null ? null : jsonEncode(usage!.toJson()),
    'variant': variant,
    'active': active ? 1 : 0,
    'tool_calls_json': toolCallsJson,
    'tool_results_json': toolResultsJson,
    'parent_id': parentId,
    'created_at': createdAt.millisecondsSinceEpoch,
  };

  static ChatMessage fromDb(Map<String, Object?> row) {
    return ChatMessage(
      id: row['id'] as String,
      conversationId: row['conversation_id'] as String,
      seq: row['seq'] as int? ?? 0,
      role: roleFromDb(row['role'] as String? ?? 'user'),
      content: row['content'] as String? ?? '',
      reasoning: row['reasoning'] as String? ?? '',
      status: statusFromDb(row['status'] as String? ?? 'done'),
      error: row['error'] as String?,
      attachmentsJson: row['attachments_json'] as String?,
      blocksJson: row['blocks_json'] as String?,
      citationsJson: row['citations_json'] as String?,
      usageJson: row['usage_json'] as String?,
      variant: row['variant'] as int? ?? 0,
      active: (row['active'] as int? ?? 1) == 1,
      toolCallsJson: row['tool_calls_json'] as String?,
      toolResultsJson: row['tool_results_json'] as String?,
      parentId: row['parent_id'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int? ?? 0,
      ),
    );
  }

  static TokenUsage? _parseUsage(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return TokenUsage.tryParse(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }
}
