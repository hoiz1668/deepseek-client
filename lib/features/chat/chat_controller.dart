import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/deepseek_api.dart';
import '../../core/billing/billing.dart';
import '../../core/db/chat_repository.dart';
import '../../core/models/models.dart';
import '../../core/storage/key_store.dart';
import '../../core/storage/settings_controller.dart';

class ChatController extends ChangeNotifier {
  ChatController({
    required this.repository,
    required this.api,
    required this.keyStore,
    required this.settings,
    required this.conversation,
    this.onConversationChanged,
  });

  final ChatRepository repository;
  final DeepSeekApi api;
  final KeyStore keyStore;
  final SettingsController settings;
  final void Function(Conversation)? onConversationChanged;

  static const _uuid = Uuid();

  Conversation conversation;
  List<ChatMessage> messages = [];
  bool loading = true;
  bool streaming = false;
  bool uploading = false;
  String? conversationError;

  /// Вложения, уже загруженные в Files API, но ещё не отправленные.
  List<Attachment> pendingAttachments = [];

  /// Шаги поиска текущего стрима (до финального чанка).
  List<Map<String, dynamic>> liveToolCalls = [];

  /// Все варианты ответов по номеру шага (включая скрытые).
  Map<int, List<ChatMessage>> _variantGroups = {};

  ChatSession? _session;
  Timer? _notifyTimer;
  bool _disposed = false;
  int _transportRetries = 0;

  Future<void> load() async {
    final all = await repository.allMessages(conversation.id);
    _applyAll(all);
    // Незавершённый стрим после падения приложения помечаем как прерванный.
    for (var i = 0; i < messages.length; i++) {
      if (messages[i].status == MessageStatus.streaming) {
        messages[i] = messages[i].copyWith(status: MessageStatus.cancelled);
        await repository.saveMessage(messages[i]);
        _trackMessage(messages[i]);
      }
    }
    loading = false;
    _safeNotify();
  }

  void _applyAll(List<ChatMessage> all) {
    final groups = <int, List<ChatMessage>>{};
    for (final message in all) {
      (groups[message.seq] ??= []).add(message);
    }
    _variantGroups = groups;
    messages = all.where((m) => m.active).toList();
  }

  void _trackMessage(ChatMessage message) {
    final group = _variantGroups[message.seq] ?? <ChatMessage>[];
    final index = group.indexWhere((m) => m.id == message.id);
    if (index == -1) {
      group.add(message);
    } else {
      group[index] = message;
    }
    group.sort((a, b) => a.variant.compareTo(b.variant));
    _variantGroups[message.seq] = group;
  }

  int variantCount(int seq) => _variantGroups[seq]?.length ?? 1;

  int variantIndexOf(int seq) {
    final group = _variantGroups[seq];
    if (group == null) return 0;
    final index = group.indexWhere((m) => m.active);
    return index < 0 ? 0 : index;
  }

  /// Переключает ветку ответа: -1 — предыдущая, 1 — следующая.
  Future<void> switchVariant(int seq, int delta) async {
    if (streaming) return;
    final group = _variantGroups[seq];
    if (group == null || group.length < 2) return;

    final current = group.indexWhere((m) => m.active);
    final next = (current + delta + group.length) % group.length;

    for (var i = 0; i < group.length; i++) {
      final message = group[i];
      final shouldBeActive = i == next;
      if (message.active != shouldBeActive) {
        await repository.setActive(message.id, shouldBeActive);
      }
    }

    _applyAll(await repository.allMessages(conversation.id));
    _safeNotify();
  }

  // --- вложения ---

  Future<void> addAttachment({
    required String path,
    required String filename,
    String? mime,
    bool isImage = false,
  }) async {
    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = 'API-ключ не задан. Откройте настройки и добавьте ключ.';
      _safeNotify();
      return;
    }

    uploading = true;
    conversationError = null;
    _safeNotify();
    try {
      final attachment = await api.uploadFile(
        apiKey: apiKey,
        path: path,
        filename: filename,
        mime: mime,
        isImage: isImage,
      );
      pendingAttachments = [...pendingAttachments, attachment];
    } catch (error) {
      conversationError = 'Не удалось загрузить файл: $error';
    } finally {
      uploading = false;
      _safeNotify();
    }
  }

  void removeAttachment(Attachment attachment) {
    pendingAttachments = pendingAttachments
        .where((a) => a.fileId != attachment.fileId)
        .toList();
    _safeNotify();
  }

  // --- отправка ---

  Future<void> send(String text, {List<Attachment>? attachments}) async {
    final trimmed = text.trim();
    final files = attachments ?? pendingAttachments;
    if ((trimmed.isEmpty && files.isEmpty) || streaming) return;

    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = 'API-ключ не задан. Откройте настройки и добавьте ключ.';
      _safeNotify();
      return;
    }

    // Картинки понимает только Flash.
    if (files.any((a) => a.isImage) && conversation.model != 'deepseek-flash') {
      await setModel('deepseek-flash');
    }

    conversationError = null;
    _transportRetries = 0;
    final now = DateTime.now();
    var seq = await repository.nextSeq(conversation.id);

    final userMessage = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: seq++,
      role: MessageRole.user,
      content: trimmed,
      attachments: files,
      createdAt: now,
    );
    messages.add(userMessage);
    await repository.saveMessage(userMessage);

    pendingAttachments = [];
    await _applyAutoTitle(trimmed.isEmpty ? files.first.filename : trimmed);
    await repository.touchConversation(
      conversation.id,
      preview: trimmed.isEmpty ? files.first.filename : trimmed,
    );

    final assistant = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: seq,
      role: MessageRole.assistant,
      status: MessageStatus.streaming,
      createdAt: now,
    );
    messages.add(assistant);
    await repository.saveMessage(assistant);
    _safeNotify();

    await _startStream(apiKey);
  }

  /// Останавливает генерацию, сохраняя уже полученный текст.
  Future<void> stop() async {
    final session = _session;
    _session = null;
    if (session != null) await session.stop();
    if (!streaming) return;
    streaming = false;
    liveToolCalls = [];
    await _persistLastAssistant(MessageStatus.cancelled);
    _safeNotify();
  }

  /// Перегенерирует последний ответ ассистента.
  Future<void> regenerate() async {
    if (streaming) return;
    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = 'API-ключ не задан. Откройте настройки и добавьте ключ.';
      _safeNotify();
      return;
    }

    final lastAssistant = messages.lastIndexWhere(
      (m) => m.role == MessageRole.assistant,
    );
    if (lastAssistant == -1) return;

    final target = messages[lastAssistant];
    await repository.setActive(target.id, false);
    final variants = _variantGroups[target.seq];
    if (variants != null) {
      _variantGroups[target.seq] = variants
          .map((m) => m.id == target.id ? m.copyWith(active: false) : m)
          .toList();
    }
    messages.removeAt(lastAssistant);

    conversationError = null;
    _transportRetries = 0;
    final variant = await repository.maxVariant(conversation.id, target.seq) + 1;
    final next = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: target.seq,
      variant: variant,
      role: MessageRole.assistant,
      status: MessageStatus.streaming,
      createdAt: DateTime.now(),
    );
    messages.add(next);
    _trackMessage(next);
    await repository.saveMessage(next);
    _safeNotify();

    await _startStream(apiKey);
  }

  // --- настройки диалога ---

  void applyLocalTitle(String title) {
    conversation = conversation.copyWith(title: title, titleAuto: false);
    _safeNotify();
  }

  Future<void> setThinking(bool value) async {
    if (streaming || conversation.thinking == value) return;
    conversation = conversation.copyWith(thinking: value);
    await repository.touchConversation(conversation.id, thinking: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setEffort(String value) async {
    if (streaming || conversation.effort == value) return;
    conversation = conversation.copyWith(effort: value);
    await repository.touchConversation(conversation.id, effort: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setModel(String value) async {
    if (streaming || conversation.model == value) return;
    conversation = conversation.copyWith(model: value);
    await repository.touchConversation(conversation.id, model: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setWebSearch(bool value) async {
    if (streaming || conversation.webSearch == value) return;
    conversation = conversation.copyWith(webSearch: value);
    await repository.touchConversation(conversation.id, webSearch: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  // --- стриминг ---

  Future<void> _startStream(String apiKey) async {
    streaming = true;
    conversationError = null;
    liveToolCalls = [];
    _safeNotify();

    final placeholderIndex = messages.length - 1;
    final payload = <Map<String, dynamic>>[];
    for (var i = 0; i < placeholderIndex; i++) {
      final message = messages[i];
      if (message.role == MessageRole.system) continue;
      if (message.content.trim().isEmpty && message.attachments.isEmpty) {
        continue;
      }
      if (message.role == MessageRole.assistant && message.content.trim().isEmpty) {
        continue;
      }
      payload.add(_toApiMessage(message));
    }

    final content = StringBuffer();
    final reasoning = StringBuffer();

    final session = api.startChat(
      ChatTurnRequest(
        apiKey: apiKey,
        model: conversation.model,
        thinking: conversation.thinking,
        effort: conversation.effort,
        webSearch: conversation.webSearch,
        messages: payload,
      ),
    );
    _session = session;

    session.events.listen(
      (event) async {
        switch (event) {
          case ReasoningDelta(:final text):
            reasoning.write(text);
            _patchPlaceholder(
              placeholderIndex,
              content: content.toString(),
              reasoning: reasoning.toString(),
            );
            _scheduleNotify();
          case ContentDelta(:final text):
            content.write(text);
            _patchPlaceholder(
              placeholderIndex,
              content: content.toString(),
              reasoning: reasoning.toString(),
            );
            _scheduleNotify();
          case ToolStepStarted(:final call):
            _upsertLiveCall(call);
          case ToolStepCompleted(:final call):
            _upsertLiveCall(call);
          case ChatFinished(:final blocksJson, :final citationsJson, :final usage):
            _session = null;
            streaming = false;
            liveToolCalls = [];
            await _persistAssistant(
              placeholderIndex,
              content: content.toString(),
              reasoning: reasoning.toString(),
              status: MessageStatus.done,
              blocksJson: blocksJson,
              citationsJson: citationsJson,
              usage: _priceUsage(usage, placeholderIndex),
            );
            _safeNotify();
          case ChatFailed(:final message, :final retryable):
            _session = null;
            final nothingYet = content.isEmpty && reasoning.isEmpty;
            // Транспортный сбой до первого токена — до двух автоматических повторов.
            if (retryable &&
                nothingYet &&
                _transportRetries < 2 &&
                !_disposed) {
              _transportRetries++;
              await Future<void>.delayed(
                Duration(milliseconds: 700 * _transportRetries),
              );
              if (_disposed || !streaming) return;
              await _startStream(apiKey);
              return;
            }
            streaming = false;
            liveToolCalls = [];
            conversationError = message;
            await _persistAssistant(
              placeholderIndex,
              content: content.toString(),
              reasoning: reasoning.toString(),
              status: MessageStatus.error,
              error: message,
            );
            _safeNotify();
        }
      },
      onError: (Object error) async {
        _session = null;
        streaming = false;
        liveToolCalls = [];
        conversationError = error.toString();
        await _persistAssistant(
          placeholderIndex,
          content: content.toString(),
          reasoning: reasoning.toString(),
          status: MessageStatus.error,
          error: error.toString(),
        );
        _safeNotify();
      },
    );
  }

  Map<String, dynamic> _toApiMessage(ChatMessage message) {
    if (message.role == MessageRole.assistant) {
      final map = <String, dynamic>{
        'role': 'assistant',
        'content': message.content,
      };
      // С tools API требует вернуть reasoning_content предыдущих шагов.
      if (conversation.webSearch && message.reasoning.isNotEmpty) {
        map['reasoning_content'] = message.reasoning;
      }
      final blocks = message.blocksJson;
      if (blocks != null && blocks.isNotEmpty) {
        map['server_tool_calls'] = jsonDecode(blocks);
      }
      return map;
    }

    if (message.attachments.isNotEmpty) {
      final blocks = <Map<String, dynamic>>[];
      if (message.content.trim().isNotEmpty) {
        blocks.add({'type': 'text', 'text': message.content});
      }
      for (final attachment in message.attachments) {
        blocks.add({'type': 'file', 'file_id': attachment.fileId});
      }
      return {'role': message.role.name, 'content': blocks};
    }

    return {'role': message.role.name, 'content': message.content};
  }

  TokenUsage? _priceUsage(TokenUsage? usage, int index) {
    if (usage == null || usage.isEmpty) return null;
    final at = index < messages.length ? messages[index].createdAt : DateTime.now();
    final costUsd = estimateCostUsd(
      promptTokens: usage.promptTokens,
      completionTokens: usage.completionTokens,
      cacheHitTokens: usage.cacheHitTokens,
      cacheMissTokens: usage.cacheMissTokens,
      model: conversation.model,
      at: at,
    );
    return usage.withCost(costUsd: costUsd, model: conversation.model);
  }

  /// Все сообщения диалога, включая неактивные ветки.
  List<ChatMessage> get allMessages {
    final all = <ChatMessage>[];
    for (final group in _variantGroups.values) {
      all.addAll(group);
    }
    return all;
  }

  /// Суммарная стоимость диалога, в долларах.
  /// Учитывает все ответы, включая перегенерированные ветки.
  double get totalCostUsd {
    var total = 0.0;
    for (final message in allMessages) {
      total += message.usage?.costUsd ?? 0;
    }
    return total;
  }

  /// Все токены диалога, включая перегенерированные ветки.
  int get totalTokens {
    var total = 0;
    for (final message in allMessages) {
      total += message.usage?.totalTokens ?? 0;
    }
    return total;
  }

  void _upsertLiveCall(Map<String, dynamic> call) {
    final id = call['id'] as String?;
    final index = liveToolCalls.indexWhere((c) => c['id'] == id);
    if (index == -1) {
      liveToolCalls = [...liveToolCalls, call];
    } else {
      liveToolCalls = [...liveToolCalls]..[index] = call;
    }
    _scheduleNotify();
  }

  void _patchPlaceholder(
    int index, {
    required String content,
    required String reasoning,
  }) {
    if (index >= messages.length) return;
    messages[index] = messages[index].copyWith(
      content: content,
      reasoning: reasoning,
    );
  }

  Future<void> _persistAssistant(
    int index, {
    required String content,
    required String reasoning,
    required MessageStatus status,
    String? error,
    String? blocksJson,
    String? citationsJson,
    TokenUsage? usage,
  }) async {
    if (_disposed || index >= messages.length) return;
    final message = messages[index].copyWith(
      content: content,
      reasoning: reasoning,
      status: status,
      error: error,
      blocksJson: blocksJson,
      citationsJson: citationsJson,
      usage: usage,
    );
    messages[index] = message;
    _trackMessage(message);
    await repository.saveMessage(message);
    await repository.touchConversation(
      conversation.id,
      preview: content.isEmpty ? null : content,
    );
  }

  Future<void> _persistLastAssistant(MessageStatus status) async {
    final index = messages.lastIndexWhere(
      (m) => m.role == MessageRole.assistant,
    );
    if (index == -1) return;
    final message = messages[index].copyWith(status: status);
    messages[index] = message;
    _trackMessage(message);
    await repository.saveMessage(message);
  }

  Future<void> _applyAutoTitle(String text) async {
    if (!conversation.titleAuto) return;
    final userCount = messages
        .where((m) => m.role == MessageRole.user)
        .length;
    if (userCount > 1) return;

    var title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length > 48) title = '${title.substring(0, 48)}…';
    if (title.isEmpty) return;

    conversation = conversation.copyWith(title: title);
    await repository.touchConversation(conversation.id, title: title);
    onConversationChanged?.call(conversation);
  }

  void _scheduleNotify() {
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 50), () {
      _notifyTimer = null;
      _safeNotify();
    });
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyTimer?.cancel();
    _session?.stop();
    _session = null;
    super.dispose();
  }
}
