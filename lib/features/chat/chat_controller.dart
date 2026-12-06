import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_status.dart';
import '../../core/api/deepseek_api.dart';
import '../../core/billing/billing.dart';
import '../../core/db/chat_repository.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/models/models.dart';
import '../../core/prompts/system_prompt.dart';
import '../../core/storage/key_store.dart';
import '../../core/storage/local_file_policy.dart';
import '../../core/storage/settings_controller.dart';
import '../../core/tools/client_tools.dart';
import '../../l10n/app_strings.dart';

class StreamingDraft {
  const StreamingDraft({
    required this.messageId,
    required this.content,
    required this.reasoning,
  });

  final String messageId;
  final String content;
  final String reasoning;
}

/// Файл, который сейчас загружается в Files API. Показывается в композере
/// сразу, ещё до получения `file_id`, чтобы пользователь видел прогресс.
class PendingUpload {
  const PendingUpload({
    required this.id,
    required this.path,
    required this.filename,
    required this.isImage,
  });

  final String id;
  final String path;
  final String filename;
  final bool isImage;
}

class ChatController extends ChangeNotifier {
  ChatController({
    required this.repository,
    required this.api,
    required this.keyStore,
    required this.settings,
    required this.conversation,
    this.onConversationChanged,
    this.apiStatus,
  });

  final ChatRepository repository;
  final DeepSeekApi api;
  final KeyStore keyStore;
  final SettingsController settings;
  final void Function(Conversation)? onConversationChanged;
  final ApiStatusController? apiStatus;

  static const _uuid = Uuid();

  Conversation conversation;

  /// Сообщения текущей ветки (от корня до листа).
  List<ChatMessage> messages = [];
  bool loading = true;
  bool streaming = false;
  bool uploading = false;
  String? conversationError;

  List<Attachment> pendingAttachments = [];
  List<PendingUpload> pendingUploads = [];
  List<Map<String, dynamic>> liveToolCalls = [];

  List<ChatMessage> _all = [];
  Map<String, int> _allIndex = {};
  Map<String, ChatMessage> _byId = {};
  Map<String?, List<ChatMessage>> _children = {};
  double? _totalCostCache;
  int? _totalTokensCache;

  ChatSession? _session;
  Timer? _notifyTimer;
  Timer? _liveTimer;
  Timer? _draftTimer;
  Future<void> _draftQueue = Future<void>.value();
  String? _liveMessageId;
  StringBuffer? _liveContent;
  StringBuffer? _liveReasoning;
  bool _disposed = false;
  bool _liveDraftDisposed = false;

  /// Живой текст активного ответа. Слушает только виджет активного
  /// сообщения, поэтому исторические сообщения не перестраиваются на
  /// каждый delta.
  final ValueNotifier<StreamingDraft?> liveDraft =
      ValueNotifier<StreamingDraft?>(null);
  bool _busy = false;
  bool _cancelPending = false;
  bool _finalizing = false;
  int _streamGeneration = 0;
  int _transportRetries = 0;

  bool get _toolsActive => settings.tools && !conversation.webSearch;

  // ---------------------------------------------------------------- загрузка

  Future<void> load() async {
    try {
      await _load();
    } catch (error) {
      loading = false;
      conversationError = friendlyError(
        error,
        fallback: AppStrings.current.t('chat.loadFailed'),
      );
      _safeNotify();
    }
  }

  Future<void> _load() async {
    final all = await repository.allMessages(conversation.id);
    _applyAll(all);

    // После краха во время стрима могли остаться незавершённые сообщения
    // не только в текущей ветке, но и в соседних. Нормализуем все.
    final staleStreaming = _all
        .where((message) => message.status == MessageStatus.streaming)
        .toList(growable: false);
    for (final stale in staleStreaming) {
      final cancelled = stale.copyWith(status: MessageStatus.cancelled);
      _trackMessage(cancelled);
      await repository.saveMessage(cancelled);
    }
    if (staleStreaming.isNotEmpty) _rebuildPath();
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
    _allIndex = {for (var i = 0; i < all.length; i++) all[i].id: i};
    _totalCostCache = null;
    _totalTokensCache = null;
    _byId = {for (final message in all) message.id: message};

    final children = <String?, List<ChatMessage>>{};
    for (final message in all) {
      (children[message.parentId] ??= []).add(message);
    }
    for (final list in children.values) {
      list.sort(_compareMessages);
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
    _totalCostCache = null;
    _totalTokensCache = null;
    _byId[message.id] = message;
    final index = _allIndex[message.id] ?? -1;
    if (index == -1) {
      _allIndex[message.id] = _all.length;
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
    siblings.sort(_compareMessages);
    _children[message.parentId] = siblings;
  }

  static int _compareMessages(ChatMessage a, ChatMessage b) {
    final byDate = a.createdAt.compareTo(b.createdAt);
    if (byDate != 0) return byDate;
    final byVariant = a.variant.compareTo(b.variant);
    if (byVariant != 0) return byVariant;
    return a.id.compareTo(b.id);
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
    if (streaming || _finalizing) return;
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
      conversationError = AppStrings.current.t('chat.keyMissing');
      _safeNotify();
      return;
    }

    final uploadId = _uuid.v4();
    pendingUploads = [
      ...pendingUploads,
      PendingUpload(
        id: uploadId,
        path: path,
        filename: filename,
        isImage: isImage,
      ),
    ];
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
      conversationError = friendlyError(
        error,
        fallback: AppStrings.current.t('chat.uploadFailed'),
      );
    } finally {
      pendingUploads = pendingUploads
          .where((upload) => upload.id != uploadId)
          .toList();
      uploading = pendingUploads.isNotEmpty;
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
      final updated = List<Attachment>.from(message.attachments);
      final pending = <int, String>{};
      for (var j = 0; j < message.attachments.length; j++) {
        final attachment = message.attachments[j];
        if (attachment.fileId.isNotEmpty ||
            !attachment.isImage ||
            attachment.localPath == null) {
          continue;
        }

        // Импортированный чат не должен уметь отправить произвольный файл.
        // Разрешаем только изображения из управляемого каталога.
        final safePath = await LocalFilePolicy.safeImportedImage(
          attachment.localPath,
        );
        if (safePath == null) continue;
        pending[j] = safePath;
      }

      if (pending.isNotEmpty) {
        final entries = pending.entries.toList(growable: false);
        // Не запускаем десятки upload-запросов одновременно: это быстро
        // упирается в rate limit и перегружает сеть/память.
        const maxConcurrent = 3;
        var start = 0;
        while (start < entries.length) {
          if (_disposed || _cancelPending) break;
          final end = start + maxConcurrent < entries.length
              ? start + maxConcurrent
              : entries.length;
          final chunk = entries.sublist(start, end);
          final results = await Future.wait(
            chunk.map((entry) async {
              final attachment = message.attachments[entry.key];
              try {
                final uploaded = await api.uploadFile(
                  apiKey: apiKey,
                  path: entry.value,
                  filename: attachment.filename,
                  mime: attachment.mime,
                  isImage: true,
                );
                return MapEntry(
                  entry.key,
                  Attachment(
                    fileId: uploaded.fileId,
                    filename: attachment.filename,
                    mime: attachment.mime,
                    bytes: uploaded.bytes,
                    isImage: true,
                    localPath: entry.value,
                  ),
                );
              } catch (_) {
                return MapEntry(entry.key, attachment);
              }
            }),
          );
          for (final result in results) {
            updated[result.key] = result.value;
            if (result.value.fileId.isNotEmpty) changed = true;
          }
          start = end;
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

  /// Синхронно занимает «замок» операции. Вызывается до первого await,
  /// поэтому двойной тап не успевает создать два запроса.
  bool _beginOperation() {
    if (_disposed || _busy || streaming || _finalizing) return false;
    _busy = true;
    _cancelPending = false;
    return true;
  }

  Future<bool> send(String text, {List<Attachment>? attachments}) async {
    final trimmed = text.trim();
    final files = attachments ?? pendingAttachments;
    if (trimmed.isEmpty && files.isEmpty) return false;
    if (uploading) {
      conversationError = AppStrings.current.t('chat.uploadWait');
      _safeNotify();
      return false;
    }
    if (!_beginOperation()) return false;

    try {
      if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
        conversationError = AppStrings.current.t('chat.resolveToolFirst');
        _safeNotify();
        return false;
      }

      final apiKey = await keyStore.read();
      if (_disposed) return false;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _safeNotify();
        return false;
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
      if (_disposed) return false;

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
      if (_disposed) return false;

      pendingAttachments = [];
      await _setCurrent(assistant.id);
      final previewSource = trimmed.isEmpty ? files.first.filename : trimmed;
      await _applyAutoTitle(previewSource);
      await repository.touchConversation(
        conversation.id,
        preview: _previewFor(previewSource),
      );
      _setLocalPreview(previewSource);
      _safeNotify();

      await _startStream(apiKey);
      return true;
    } catch (error) {
      if (!_disposed) {
        final session = _session;
        _session = null;
        if (session != null) await session.stop();
        conversationError = friendlyError(
          error,
          fallback: AppStrings.current.t('chat.sendFailed'),
        );
        streaming = false;
        _finalizing = false;
        _clearLive();
        _safeNotify();
      }
      return false;
    } finally {
      _busy = false;
    }
  }

  Future<void> stop() async {
    // Если терминальное событие уже обрабатывается, не перетираем его
    // статусом cancelled: финальный ответ должен сохраниться.
    if (_finalizing) return;

    // Инвалидируем и уже запущенный стрим, и подготовку, которая ещё ждёт
    // завершения загрузки вложений.
    _cancelPending = true;
    _streamGeneration++;
    final session = _session;
    _session = null;
    if (session != null) await session.stop();
    if (!streaming) {
      await _flushDraft();
      final streamingIndex = messages.lastIndexWhere(
        (m) => m.status == MessageStatus.streaming,
      );
      if (streamingIndex != -1) {
        await _persistLastAssistant(
          MessageStatus.cancelled,
          content: _liveContent?.toString(),
          reasoning: _liveReasoning?.toString(),
        );
        _clearLive();
        _safeNotify();
      }
      return;
    }
    streaming = false;
    liveToolCalls = [];
    final content = _liveContent?.toString();
    final reasoning = _liveReasoning?.toString();
    await _flushDraft();
    await _persistLastAssistant(
      MessageStatus.cancelled,
      content: content,
      reasoning: reasoning,
    );
    _clearLive();
    _safeNotify();
  }

  Future<void> regenerate() async {
    if (!_beginOperation()) return;

    try {
      final apiKey = await keyStore.read();
      if (_disposed) return;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _safeNotify();
        return;
      }

      final lastAssistant = messages.lastIndexWhere(
        (m) => m.role == MessageRole.assistant,
      );
      if (lastAssistant == -1) return;
      final target = messages[lastAssistant];
      final variant =
          await repository.maxVariant(conversation.id, target.seq) + 1;

      conversationError = null;
      _transportRetries = 0;
      final next = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        seq: target.seq,
        role: MessageRole.assistant,
        status: MessageStatus.streaming,
        parentId: target.parentId,
        variant: variant,
        createdAt: DateTime.now(),
      );
      await repository.saveMessage(next);
      _trackMessage(next);
      await _setCurrent(next.id);
      _safeNotify();

      await _startStream(apiKey);
    } finally {
      _busy = false;
    }
  }

  // --------------------------------------------------- настройки диалога

  /// Редактирует сообщение пользователя, создавая новую ветку.
  /// Старая ветка остаётся доступной через переключатель вариантов.
  Future<void> editMessage(String messageId, String text) async {
    final original = _byId[messageId];
    final trimmed = text.trim();
    if (original == null || original.role != MessageRole.user) return;
    if (trimmed.isEmpty && original.attachments.isEmpty) {
      conversationError = AppStrings.current.t('chat.editEmpty');
      _safeNotify();
      return;
    }
    if (streaming || _finalizing) return;
    if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
      conversationError = AppStrings.current.t('chat.resolveToolFirst');
      _safeNotify();
      return;
    }
    if (!_beginOperation()) return;

    try {
      final apiKey = await keyStore.read();
      if (_disposed) return;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _safeNotify();
        return;
      }

      conversationError = null;
      _transportRetries = 0;
      final now = DateTime.now();
      final variant =
          await repository.maxVariant(conversation.id, original.seq) + 1;

      final userMessage = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        seq: original.seq,
        role: MessageRole.user,
        content: trimmed,
        attachments: original.attachments,
        parentId: original.parentId,
        variant: variant,
        createdAt: now,
      );
      await repository.saveMessage(userMessage);
      _trackMessage(userMessage);
      if (_disposed) return;

      final assistant = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        seq: original.seq + 1,
        role: MessageRole.assistant,
        status: MessageStatus.streaming,
        parentId: userMessage.id,
        createdAt: now,
      );
      await repository.saveMessage(assistant);
      _trackMessage(assistant);
      if (_disposed) return;

      await _setCurrent(assistant.id);
      final previewSource = trimmed.isEmpty
          ? original.attachments.first.filename
          : trimmed;
      await repository.touchConversation(
        conversation.id,
        preview: _previewFor(previewSource),
      );
      _setLocalPreview(previewSource);
      _safeNotify();

      await _startStream(apiKey);
    } finally {
      _busy = false;
    }
  }

  Future<void> applyLocalTitle(String title) async {
    conversation = conversation.copyWith(title: title, titleAuto: false);
    await repository.touchConversation(
      conversation.id,
      title: title,
      titleAuto: false,
    );
    _safeNotify();
  }

  Future<void> setThinking(bool value) async {
    if (streaming || _finalizing || conversation.thinking == value) return;
    conversation = conversation.copyWith(thinking: value);
    await repository.touchConversation(conversation.id, thinking: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setEffort(String value) async {
    if (streaming || _finalizing || conversation.effort == value) return;
    conversation = conversation.copyWith(effort: value);
    await repository.touchConversation(conversation.id, effort: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setModel(String value) async {
    if (streaming || _finalizing || conversation.model == value) return;
    conversation = conversation.copyWith(model: value);
    await repository.touchConversation(conversation.id, model: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setWebSearch(bool value) async {
    if (streaming || _finalizing || conversation.webSearch == value) return;
    conversation = conversation.copyWith(webSearch: value);
    await repository.touchConversation(conversation.id, webSearch: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  // -------------------------------------------------------------- стриминг

  Future<void> _startStream(String apiKey) async {
    if (_disposed) return;

    _draftTimer?.cancel();
    final generation = ++_streamGeneration;
    if (_cancelPending) {
      streaming = false;
      await _persistLastAssistant(MessageStatus.cancelled);
      _safeNotify();
      return;
    }

    streaming = true;
    conversationError = null;
    liveToolCalls = [];
    _safeNotify();

    try {
      await _ensureImagesUploaded(apiKey);

      // Пока грузились вложения, пользователь мог нажать Stop или уйти в
      // другой чат. В этом случае запрос уже не нужен.
      if (_disposed) return;
      if (generation != _streamGeneration || _cancelPending) {
        streaming = false;
        await _persistLastAssistant(MessageStatus.cancelled);
        _safeNotify();
        return;
      }

      final placeholderId = conversation.currentMessageId;
      ChatMessage? currentUser;
      for (final message in messages.reversed) {
        if (message.role == MessageRole.user) {
          currentUser = message;
          break;
        }
      }
      // Pro не принимает изображения. Flash используется только для запроса,
      // в котором есть изображение; модель чата при этом не меняется.
      final hasImage =
          currentUser?.attachments.any((attachment) => attachment.isImage) ??
          false;
      final requestModel = hasImage && conversation.model != 'deepseek-flash'
          ? 'deepseek-flash'
          : conversation.model;

      final payload = <Map<String, dynamic>>[];
      for (final message in messages) {
        if (message.id == placeholderId) continue;
        if (message.role == MessageRole.system) continue;
        if (message.content.trim().isEmpty &&
            message.attachments.isEmpty &&
            message.functionCalls.isEmpty) {
          continue;
        }
        payload.addAll(
          _toApiMessages(
            message,
            includeImages: requestModel == 'deepseek-flash',
          ),
        );
      }

      // Системный промт отправляется в каждом запросе: API не помнит
      // предыдущих раундов. Список инструментов подставляется по текущим
      // настройкам и режиму веб-поиска.
      final systemPrompt = renderSystemPrompt(
        template: effectiveSystemPrompt(
          settings.systemPrompt,
          AppStrings.current.locale.languageCode,
        ),
        localTools: _toolsActive,
        webSearch: conversation.webSearch,
        languageCode: AppStrings.current.locale.languageCode,
      );
      if (systemPrompt.isNotEmpty) {
        payload.insert(0, {'role': 'system', 'content': systemPrompt});
      }

      final content = StringBuffer();
      final reasoning = StringBuffer();
      final index = messages.length - 1;
      _liveMessageId = messages[index].id;
      _liveContent = content;
      _liveReasoning = reasoning;
      liveDraft.value = null;
      apiStatus?.beginRequest();
      var reportedFirstToken = false;
      void reportFirstToken() {
        if (reportedFirstToken) return;
        reportedFirstToken = true;
        apiStatus?.firstToken();
      }

      final session = api.startChat(
        ChatTurnRequest(
          apiKey: apiKey,
          model: requestModel,
          thinking: conversation.thinking,
          effort: conversation.effort,
          webSearch: conversation.webSearch,
          tools: _toolsActive
              ? clientToolsFor(AppStrings.current.locale.languageCode)
              : const [],
          messages: payload,
          maxTokens: settings.maxTokens,
        ),
      );
      _session = session;
      _startDraftPersistence(index, content, reasoning, generation);

      session.events.listen(
        (event) async {
          // События старой сессии после Stop/перезапуска игнорируем.
          if (generation != _streamGeneration) return;
          switch (event) {
            case ReasoningDelta(:final text):
              reportFirstToken();
              reasoning.write(text);
              _scheduleLive();
            case ContentDelta(:final text):
              reportFirstToken();
              content.write(text);
              _scheduleLive();
            case ToolStepStarted(:final call):
              _upsertLiveCall(call);
            case ToolStepCompleted(:final call):
              _upsertLiveCall(call);
            case ChatFinished(
              :final blocksJson,
              :final citationsJson,
              :final usage,
              :final toolCalls,
              :final finishReason,
            ):
              apiStatus?.requestSucceeded();
              _session = null;
              _finalizing = true;
              streaming = false;
              liveToolCalls = [];
              try {
                await _flushDraft();
                if (generation != _streamGeneration) return;
                final hasToolCalls = toolCalls != null && toolCalls.isNotEmpty;
                await _persistAssistant(
                  index,
                  content: content.toString(),
                  reasoning: reasoning.toString(),
                  status: hasToolCalls
                      ? MessageStatus.awaitingTool
                      : MessageStatus.done,
                  error: _finishWarning(finishReason),
                  blocksJson: blocksJson,
                  citationsJson: citationsJson,
                  usage: _priceUsage(usage, index, model: requestModel),
                  toolCallsJson: hasToolCalls ? jsonEncode(toolCalls) : null,
                );
              } catch (error) {
                if (generation == _streamGeneration) {
                  conversationError = friendlyError(
                    error,
                    fallback: AppStrings.current.t('chat.responseSaveFailed'),
                  );
                }
              } finally {
                _finalizing = false;
                _clearLive();
                _safeNotify();
              }
            case ChatFailed(
              :final message,
              :final retryable,
              :final statusCode,
              :final isNetwork,
              :final isTimeout,
            ):
              apiStatus?.requestFailed(
                statusCode: statusCode,
                isNetwork: isNetwork,
                isTimeout: isTimeout,
              );
              _session = null;
              _draftTimer?.cancel();
              final nothingYet = content.isEmpty && reasoning.isEmpty;
              if (retryable &&
                  nothingYet &&
                  _transportRetries < 2 &&
                  !_disposed &&
                  !_cancelPending) {
                _transportRetries++;
                _clearLive();
                await Future<void>.delayed(
                  Duration(milliseconds: 700 * _transportRetries),
                );
                if (_disposed || !streaming || _cancelPending) return;
                await _startStream(apiKey);
                return;
              }
              _finalizing = true;
              streaming = false;
              liveToolCalls = [];
              conversationError = message;
              try {
                await _flushDraft();
                if (generation != _streamGeneration) return;
                await _persistAssistant(
                  index,
                  content: content.toString(),
                  reasoning: reasoning.toString(),
                  status: MessageStatus.error,
                  error: message,
                );
                // Текст ошибки уже сохранён в сообщении. Баннер-дубль не нужен.
                conversationError = null;
              } catch (error) {
                if (generation == _streamGeneration) {
                  conversationError = friendlyError(
                    error,
                    fallback: AppStrings.current.t('chat.errorSaveFailed'),
                  );
                }
              } finally {
                _finalizing = false;
                _clearLive();
                _safeNotify();
              }
          }
        },
        onError: (Object error) async {
          if (generation != _streamGeneration) return;
          apiStatus?.requestFailed(
            error: error,
            isNetwork: error is SocketException,
            isTimeout: error is TimeoutException,
          );
          _session = null;
          _finalizing = true;
          streaming = false;
          liveToolCalls = [];
          final text = friendlyError(
            error,
            fallback: AppStrings.current.t('chat.connectionLost'),
          );
          conversationError = text;
          try {
            await _flushDraft();
            if (generation != _streamGeneration) return;
            await _persistAssistant(
              index,
              content: content.toString(),
              reasoning: reasoning.toString(),
              status: MessageStatus.error,
              error: text,
            );
            conversationError = null;
          } catch (error) {
            if (generation == _streamGeneration) {
              conversationError = friendlyError(
                error,
                fallback: AppStrings.current.t('chat.connectionLost'),
              );
            }
          } finally {
            _finalizing = false;
            _clearLive();
            _safeNotify();
          }
        },
      );
    } catch (error) {
      if (_disposed || generation != _streamGeneration) return;
      _session = null;
      streaming = false;
      liveToolCalls = [];
      conversationError = friendlyError(
        error,
        fallback: AppStrings.current.t('chat.requestFailed'),
      );
      final partialContent = _liveContent?.toString();
      final partialReasoning = _liveReasoning?.toString();
      try {
        await _persistLastAssistant(
          MessageStatus.error,
          content: partialContent,
          reasoning: partialReasoning,
        );
      } catch (_) {
        // Ошибку БД уже показали через conversationError.
      }
      _clearLive();
      _safeNotify();
    }
  }

  List<Map<String, dynamic>> _toApiMessages(
    ChatMessage message, {
    bool includeImages = true,
  }) {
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
      // Повреждённый JSON не должен ломать всю отправку сообщения.
      final blocks = message.blocksJson;
      if (blocks != null &&
          blocks.isNotEmpty &&
          !message.id.startsWith('imp_')) {
        final parsed = ChatMessage.tryParseServerToolCalls(blocks);
        if (parsed != null) {
          map['server_tool_calls'] = parsed;
        }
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
            'content': AppStrings.current.t('chat.toolNoAnswer'),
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
        if (!includeImages && attachment.isImage) continue;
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
    if (!_beginOperation()) return;

    try {
      final message = _byId[messageId];
      if (message == null) {
        conversationError = AppStrings.current.t('chat.toolGone');
        _safeNotify();
        return;
      }
      final calls = message.functionCalls;
      Map<String, dynamic> call = const {};
      for (final item in calls) {
        if (item['id'] == callId) {
          call = item;
          break;
        }
      }
      if (call.isEmpty) {
        conversationError = AppStrings.current.t('chat.toolCallGone');
        _safeNotify();
        return;
      }

      ToolExecution result;
      if (!allow) {
        result = ToolExecution(false, AppStrings.current.t('chat.toolDenied'));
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
      if (_disposed) return;

      final results = [
        ...message.toolResults,
        {'id': callId, 'content': result.content, 'ok': result.ok},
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
    } finally {
      _busy = false;
    }
  }

  Future<void> _continueAfterTools(String parentId) async {
    final apiKey = await keyStore.read();
    if (apiKey == null) {
      conversationError = AppStrings.current.t('chat.keyMissing');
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
      preview: content.isEmpty ? null : _previewFor(content),
    );
    if (content.isNotEmpty) _setLocalPreview(content);
  }

  static String _previewFor(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 200) return compact;
    return '${compact.substring(0, 200)}…';
  }

  void _setLocalPreview(String text) {
    final preview = _previewFor(text);
    if (preview.isEmpty || preview == conversation.preview) return;
    conversation = conversation.copyWith(preview: preview);
    onConversationChanged?.call(conversation);
  }

  static String? _finishWarning(String? finishReason) => switch (finishReason) {
    'length' => AppStrings.current.t('chat.lengthWarning'),
    'content_filter' => AppStrings.current.t('chat.filterWarning'),
    _ => null,
  };

  Future<void> _persistLastAssistant(
    MessageStatus status, {
    String? content,
    String? reasoning,
  }) async {
    if (_disposed) return;
    final index = messages.lastIndexWhere(
      (m) => m.role == MessageRole.assistant,
    );
    if (index == -1) return;
    final message = messages[index].copyWith(
      status: status,
      content: content,
      reasoning: reasoning,
    );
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
    final cached = _totalCostCache;
    if (cached != null) return cached;
    var total = 0.0;
    for (final message in _all) {
      total += message.usage?.costUsd ?? 0;
    }
    return _totalCostCache = total;
  }

  int get totalTokens {
    final cached = _totalTokensCache;
    if (cached != null) return cached;
    var total = 0;
    for (final message in _all) {
      total += message.usage?.totalTokens ?? 0;
    }
    return _totalTokensCache = total;
  }

  TokenUsage? _priceUsage(TokenUsage? usage, int index, {String? model}) {
    if (usage == null || usage.isEmpty) return null;
    final at = index >= 0 && index < messages.length
        ? messages[index].createdAt
        : DateTime.now();
    final pricedModel = model ?? conversation.model;
    final costUsd = estimateCostUsd(
      promptTokens: usage.promptTokens,
      completionTokens: usage.completionTokens,
      cacheHitTokens: usage.cacheHitTokens,
      cacheMissTokens: usage.cacheMissTokens,
      model: pricedModel,
      at: at,
    );
    return usage.withCost(costUsd: costUsd, model: pricedModel);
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

  void _startDraftPersistence(
    int index,
    StringBuffer content,
    StringBuffer reasoning,
    int generation,
  ) {
    _draftTimer?.cancel();
    _draftTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || generation != _streamGeneration || !streaming) return;
      _draftQueue = _draftQueue
          .then(
            (_) => _writeDraft(
              index,
              content.toString(),
              reasoning.toString(),
              generation,
            ),
          )
          .catchError((Object _) {});
    });
  }

  Future<void> _writeDraft(
    int index,
    String content,
    String reasoning,
    int generation,
  ) async {
    if (_disposed || generation != _streamGeneration || !streaming) return;
    if (index < 0 || index >= messages.length) return;
    final message = messages[index].copyWith(
      content: content,
      reasoning: reasoning,
    );
    messages[index] = message;
    _trackMessage(message);
    await repository.saveMessage(message);
  }

  Future<void> _flushDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    await _draftQueue;
  }

  void _scheduleNotify() {
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 50), () {
      _notifyTimer = null;
      _safeNotify();
    });
  }

  void _scheduleLive() {
    if (_liveTimer != null) return;
    // Материализуем строку не чаще 10 раз в секунду и только для
    // активного сообщения. Остальной список не перестраивается.
    // Для длинных ответов немного снижаем частоту: markdown-парсинг
    // растущего текста дороже, а визуально разница незаметна.
    final length = _liveContent?.length ?? 0;
    final delay = length > 20000
        ? 400
        : length > 12000
        ? 280
        : length > 4000
        ? 160
        : 90;
    _liveTimer = Timer(Duration(milliseconds: delay), () {
      _liveTimer = null;
      _publishLive();
    });
  }

  void _publishLive() {
    final messageId = _liveMessageId;
    final content = _liveContent;
    final reasoning = _liveReasoning;
    if (_disposed ||
        messageId == null ||
        content == null ||
        reasoning == null) {
      return;
    }
    liveDraft.value = StreamingDraft(
      messageId: messageId,
      content: content.toString(),
      reasoning: reasoning.toString(),
    );
  }

  void _clearLive() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _liveMessageId = null;
    _liveContent = null;
    _liveReasoning = null;
    if (!_liveDraftDisposed) liveDraft.value = null;
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelPending = true;
    _streamGeneration++;
    _notifyTimer?.cancel();
    _draftTimer?.cancel();
    // Не вызываем liveDraft.dispose(): виджет активного сообщения может
    // ещё снимать listener при собственном dispose. ValueNotifier не держит
    // нативных ресурсов и будет собран вместе с контроллером.
    _liveDraftDisposed = true;
    _liveTimer?.cancel();
    _liveMessageId = null;
    _liveContent = null;
    _liveReasoning = null;
    _session?.stop();
    _session = null;
    super.dispose();
  }
}
