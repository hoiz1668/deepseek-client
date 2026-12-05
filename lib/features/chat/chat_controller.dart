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
import '../../core/tools/client_tools.dart';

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

  /// Сообщения текущей ветки (от корня до листа).
  List<ChatMessage> messages = [];
  bool loading = true;
  bool streaming = false;
  bool uploading = false;
  String? conversationError;

  List<Attachment> pendingAttachments = [];
  List<Map<String, dynamic>> liveToolCalls = [];

  List<ChatMessage> _all = [];
  Map<String, ChatMessage> _byId = {};
  Map<String?, List<ChatMessage>> _children = {};

  ChatSession? _session;
  Timer? _notifyTimer;
  bool _disposed = false;
  int _transportRetries = 0;

  bool get _toolsActive => settings.tools && !conversation.webSearch;

  // ---------------------------------------------------------------- загрузка

  Future<void> load() async {
    final all = await repository.allMessages(conversation.id);
    _applyAll(all);

    for (var i = 0; i < messages.length; i++) {
      if (messages[i].status == MessageStatus.streaming) {
        messages[i] = messages[i].copyWith(status: MessageStatus.cancelled);
        await repository.saveMessage(messages[i]);
        _trackMessage(messages[i]);
      }
    }
    if (messages.isNotEmpty &&
        conversation.currentMessageId != messages.last.id) {
      conversation = conversation.copyWith(currentMessageId: messages.last.id);
      await repository.touchConversation(
        conversation.id,
        currentMessageId: messages.last.id,
      );
    }
    loading = false;
    _safeNotify();
  }

  void _applyAll(List<ChatMessage> all) {
    _all = all;
    _byId = {for (final message in all) message.id: message};

    final children = <String?, List<ChatMessage>>{};
    for (final message in all) {
      (children[message.parentId] ??= []).add(message);
    }
    for (final list in children.values) {
      list.sort((a, b) {
        final byDate = a.createdAt.compareTo(b.createdAt);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    }
    _children = children;
    _rebuildPath();
  }

  void _rebuildPath() {
    var current = conversation.currentMessageId;
    if (current == null || !_byId.containsKey(current)) {
      current = _deepestLeafId();
    }

    final path = <ChatMessage>[];
    var guard = 0;
    while (current != null && guard++ < 5000) {
      final message = _byId[current];
      if (message == null) break;
      path.add(message);
      current = message.parentId;
    }
    messages = path.reversed.toList();
  }

  String? _deepestLeafId() {
    final roots = _children[null];
    if (roots == null || roots.isEmpty) return null;
    var node = roots.last;
    var guard = 0;
    while (guard++ < 5000) {
      final kids = _children[node.id];
      if (kids == null || kids.isEmpty) return node.id;
      node = kids.last;
    }
    return node.id;
  }

  void _trackMessage(ChatMessage message) {
    _byId[message.id] = message;
    final index = _all.indexWhere((m) => m.id == message.id);
    if (index == -1) {
      _all.add(message);
    } else {
      _all[index] = message;
    }

    final siblings = _children[message.parentId] ?? <ChatMessage>[];
    final siblingIndex = siblings.indexWhere((m) => m.id == message.id);
    if (siblingIndex == -1) {
      siblings.add(message);
    } else {
      siblings[siblingIndex] = message;
    }
    _children[message.parentId] = siblings;
  }

  // --------------------------------------------------------------- ветки

  int branchCount(String messageId) {
    final message = _byId[messageId];
    if (message == null) return 1;
    return _children[message.parentId]?.length ?? 1;
  }

  int branchIndex(String messageId) {
    final message = _byId[messageId];
    if (message == null) return 0;
    final siblings = _children[message.parentId] ?? const <ChatMessage>[];
    final index = siblings.indexWhere((m) => m.id == messageId);
    return index < 0 ? 0 : index;
  }

  /// Переключает ветку: выбирает соседнее сообщение и уходит в его лист.
  Future<void> switchBranch(String messageId, int delta) async {
    if (streaming) return;
    final message = _byId[messageId];
    if (message == null) return;
    final siblings = _children[message.parentId] ?? const <ChatMessage>[];
    if (siblings.length < 2) return;

    final index = siblings.indexWhere((m) => m.id == messageId);
    if (index == -1) return;
    final next = siblings[(index + delta + siblings.length) % siblings.length];

    var leaf = next;
    var guard = 0;
    while (guard++ < 5000) {
      final kids = _children[leaf.id];
      if (kids == null || kids.isEmpty) break;
      leaf = kids.last;
    }

    conversation = conversation.copyWith(currentMessageId: leaf.id);
    await repository.touchConversation(
      conversation.id,
      currentMessageId: leaf.id,
    );
    _rebuildPath();
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> _setCurrent(String messageId) async {
    conversation = conversation.copyWith(currentMessageId: messageId);
    await repository.touchConversation(
      conversation.id,
      currentMessageId: messageId,
    );
    _rebuildPath();
  }

  // ------------------------------------------------------------- вложения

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

  /// Импортированные картинки лежат локально — отправляем их при первой
  /// необходимости и запоминаем полученный `file_id`.
  Future<void> _ensureImagesUploaded(String apiKey) async {
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      if (message.attachments.isEmpty) continue;

      var changed = false;
      final updated = <Attachment>[];
      for (final attachment in message.attachments) {
        if (attachment.fileId.isNotEmpty ||
            !attachment.isImage ||
            attachment.localPath == null) {
          updated.add(attachment);
          continue;
        }
        try {
          final uploaded = await api.uploadFile(
            apiKey: apiKey,
            path: attachment.localPath!,
            filename: attachment.filename,
            mime: attachment.mime,
            isImage: true,
          );
          updated.add(
            Attachment(
              fileId: uploaded.fileId,
              filename: attachment.filename,
              mime: attachment.mime,
              bytes: uploaded.bytes,
              isImage: true,
              localPath: attachment.localPath,
            ),
          );
          changed = true;
        } catch (_) {
          updated.add(attachment);
        }
      }

      if (changed) {
        messages[i] = message.copyWith(attachments: updated);
        _trackMessage(messages[i]);
        await repository.saveMessage(messages[i]);
      }
    }
  }

  // -------------------------------------------------------------- отправка

  Future<void> send(String text, {List<Attachment>? attachments}) async {
    final trimmed = text.trim();
    final files = attachments ?? pendingAttachments;
    if ((trimmed.isEmpty && files.isEmpty) || streaming) return;
    if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
      conversationError = 'Сначала разрешите или отклоните запрос инструмента.';
      _safeNotify();
      return;
    }

    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = 'API-ключ не задан. Откройте настройки и добавьте ключ.';
      _safeNotify();
      return;
    }

    if (files.any((a) => a.isImage) && conversation.model != 'deepseek-flash') {
      await setModel('deepseek-flash');
    }

    conversationError = null;
    _transportRetries = 0;
    final now = DateTime.now();

    final parentId = conversation.currentMessageId ?? _deepestLeafId();
    final userMessage = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: messages.length,
      role: MessageRole.user,
      content: trimmed,
      attachments: files,
      parentId: parentId,
      createdAt: now,
    );
    await repository.saveMessage(userMessage);
    _trackMessage(userMessage);

    final assistant = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: messages.length + 1,
      role: MessageRole.assistant,
      status: MessageStatus.streaming,
      parentId: userMessage.id,
      createdAt: now,
    );
    await repository.saveMessage(assistant);
    _trackMessage(assistant);

    pendingAttachments = [];
    await _setCurrent(assistant.id);
    await _applyAutoTitle(trimmed.isEmpty ? files.first.filename : trimmed);
    await repository.touchConversation(
      conversation.id,
      preview: trimmed.isEmpty ? files.first.filename : trimmed,
    );
    _safeNotify();

    await _startStream(apiKey);
  }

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

    conversationError = null;
    _transportRetries = 0;
    final next = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: target.seq,
      role: MessageRole.assistant,
      status: MessageStatus.streaming,
      parentId: target.parentId,
      createdAt: DateTime.now(),
    );
    await repository.saveMessage(next);
    _trackMessage(next);
    await _setCurrent(next.id);
    _safeNotify();

    await _startStream(apiKey);
  }

  // --------------------------------------------------- настройки диалога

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

  // -------------------------------------------------------------- стриминг

  Future<void> _startStream(String apiKey) async {
    streaming = true;
    conversationError = null;
    liveToolCalls = [];
    _safeNotify();

    await _ensureImagesUploaded(apiKey);

    final placeholderId = conversation.currentMessageId;
    final payload = <Map<String, dynamic>>[];
    for (final message in messages) {
      if (message.id == placeholderId) continue;
      if (message.role == MessageRole.system) continue;
      if (message.content.trim().isEmpty &&
          message.attachments.isEmpty &&
          message.functionCalls.isEmpty) {
        continue;
      }
      payload.addAll(_toApiMessages(message));
    }

    final content = StringBuffer();
    final reasoning = StringBuffer();
    final index = messages.length - 1;

    final session = api.startChat(
      ChatTurnRequest(
        apiKey: apiKey,
        model: conversation.model,
        thinking: conversation.thinking,
        effort: conversation.effort,
        webSearch: conversation.webSearch,
        tools: _toolsActive ? kClientTools : const [],
        messages: payload,
      ),
    );
    _session = session;

    session.events.listen(
      (event) async {
        switch (event) {
          case ReasoningDelta(:final text):
            reasoning.write(text);
            _patch(index, content: content.toString(), reasoning: reasoning.toString());
            _scheduleNotify();
          case ContentDelta(:final text):
            content.write(text);
            _patch(index, content: content.toString(), reasoning: reasoning.toString());
            _scheduleNotify();
          case ToolStepStarted(:final call):
            _upsertLiveCall(call);
          case ToolStepCompleted(:final call):
            _upsertLiveCall(call);
          case ChatFinished(
            :final blocksJson,
            :final citationsJson,
            :final usage,
            :final toolCalls,
          ):
            _session = null;
            streaming = false;
            liveToolCalls = [];
            final hasToolCalls = toolCalls != null && toolCalls.isNotEmpty;
            await _persistAssistant(
              index,
              content: content.toString(),
              reasoning: reasoning.toString(),
              status: hasToolCalls
                  ? MessageStatus.awaitingTool
                  : MessageStatus.done,
              blocksJson: blocksJson,
              citationsJson: citationsJson,
              usage: _priceUsage(usage, index),
              toolCallsJson: hasToolCalls ? jsonEncode(toolCalls) : null,
            );
            _safeNotify();
          case ChatFailed(:final message, :final retryable):
            _session = null;
            final nothingYet = content.isEmpty && reasoning.isEmpty;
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
              index,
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
          index,
          content: content.toString(),
          reasoning: reasoning.toString(),
          status: MessageStatus.error,
          error: error.toString(),
        );
        _safeNotify();
      },
    );
  }

  List<Map<String, dynamic>> _toApiMessages(ChatMessage message) {
    if (message.role == MessageRole.assistant) {
      final calls = message.functionCalls;
      final map = <String, dynamic>{
        'role': 'assistant',
        'content': message.content.isEmpty && calls.isNotEmpty
            ? null
            : message.content,
      };
      if ((conversation.webSearch || _toolsActive) &&
          message.reasoning.isNotEmpty) {
        map['reasoning_content'] = message.reasoning;
      }
      // Импортированные блоки показываем, но в API не отправляем.
      final blocks = message.blocksJson;
      if (blocks != null &&
          blocks.isNotEmpty &&
          !message.id.startsWith('imp_')) {
        map['server_tool_calls'] = jsonDecode(blocks);
      }
      if (calls.isNotEmpty) {
        map['tool_calls'] = [
          for (final call in calls)
            {
              'id': call['id'],
              'type': 'function',
              'function': {
                'name': call['name'],
                'arguments': call['arguments'] ?? '{}',
              },
            },
        ];
      }
      final result = <Map<String, dynamic>>[map];
      final results = message.toolResults;
      for (final toolResult in results) {
        result.add({
          'role': 'tool',
          'tool_call_id': toolResult['id'],
          'content': toolResult['content'] ?? '',
        });
      }
      for (final call in calls) {
        if (!results.any((r) => r['id'] == call['id'])) {
          result.add({
            'role': 'tool',
            'tool_call_id': call['id'],
            'content': 'Пользователь не ответил на запрос инструмента.',
          });
        }
      }
      return result;
    }

    if (message.attachments.isNotEmpty) {
      final blocks = <Map<String, dynamic>>[];
      if (message.content.trim().isNotEmpty) {
        blocks.add({'type': 'text', 'text': message.content});
      }
      for (final attachment in message.attachments) {
        if (attachment.fileId.isEmpty) continue;
        blocks.add({'type': 'file', 'file_id': attachment.fileId});
      }
      if (blocks.isEmpty) {
        return [
          {'role': message.role.name, 'content': message.content},
        ];
      }
      return [
        {'role': message.role.name, 'content': blocks},
      ];
    }

    return [
      {'role': message.role.name, 'content': message.content},
    ];
  }

  // -------------------------------------------------------- вызовы функций

  Future<void> resolveTool(
    String messageId,
    String callId, {
    bool allow = true,
    String? fileContent,
    String? fileName,
  }) async {
    if (streaming) return;
    final message = _byId[messageId];
    if (message == null) return;
    final calls = message.functionCalls;
    Map<String, dynamic> call = const {};
    for (final item in calls) {
      if (item['id'] == callId) {
        call = item;
        break;
      }
    }
    if (call.isEmpty) return;

    ToolExecution result;
    if (!allow) {
      result = const ToolExecution(
        false,
        'Пользователь запретил выполнение инструмента.',
      );
    } else {
      var arguments = <String, dynamic>{};
      try {
        final decoded = jsonDecode(call['arguments'] as String? ?? '{}');
        if (decoded is Map) arguments = decoded.cast<String, dynamic>();
      } catch (_) {
        arguments = {};
      }
      result = await ClientTools.execute(
        call['name'] as String? ?? '',
        arguments,
        fileContent: fileContent,
        fileName: fileName,
      );
    }

    final results = [
      ...message.toolResults,
      {
        'id': callId,
        'content': result.content,
        'ok': result.ok,
      },
    ];
    final pending = calls
        .where((c) => !results.any((r) => r['id'] == c['id']))
        .toList();
    final updated = message.copyWith(
      toolResultsJson: jsonEncode(results),
      status: pending.isEmpty
          ? MessageStatus.done
          : MessageStatus.awaitingTool,
    );
    _trackMessage(updated);
    await repository.saveMessage(updated);
    _safeNotify();

    if (pending.isEmpty) await _continueAfterTools(updated.id);
  }

  Future<void> _continueAfterTools(String parentId) async {
    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = 'API-ключ не задан.';
      _safeNotify();
      return;
    }
    final assistant = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: messages.length,
      role: MessageRole.assistant,
      status: MessageStatus.streaming,
      parentId: parentId,
      createdAt: DateTime.now(),
    );
    await repository.saveMessage(assistant);
    _trackMessage(assistant);
    await _setCurrent(assistant.id);
    _safeNotify();
    await _startStream(apiKey);
  }

  // ------------------------------------------------------------ сохранение

  void _patch(int index, {required String content, required String reasoning}) {
    if (index < 0 || index >= messages.length) return;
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
    String? toolCallsJson,
  }) async {
    if (_disposed || index < 0 || index >= messages.length) return;
    final message = messages[index].copyWith(
      content: content,
      reasoning: reasoning,
      status: status,
      error: error,
      blocksJson: blocksJson,
      citationsJson: citationsJson,
      usage: usage,
      toolCallsJson: toolCallsJson,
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
    final isFirst = _all.where((m) => m.role == MessageRole.user).length <= 1;
    if (!isFirst) return;

    var title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length > 48) title = '${title.substring(0, 48)}…';
    if (title.isEmpty) return;

    conversation = conversation.copyWith(title: title);
    await repository.touchConversation(conversation.id, title: title);
    onConversationChanged?.call(conversation);
  }

  // --------------------------------------------------------------- прочее

  List<ChatMessage> get allMessages => List.unmodifiable(_all);

  double get totalCostUsd {
    var total = 0.0;
    for (final message in _all) {
      total += message.usage?.costUsd ?? 0;
    }
    return total;
  }

  int get totalTokens {
    var total = 0;
    for (final message in _all) {
      total += message.usage?.totalTokens ?? 0;
    }
    return total;
  }

  TokenUsage? _priceUsage(TokenUsage? usage, int index) {
    if (usage == null || usage.isEmpty) return null;
    final at = index >= 0 && index < messages.length
        ? messages[index].createdAt
        : DateTime.now();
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
