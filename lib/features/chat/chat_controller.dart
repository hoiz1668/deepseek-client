import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_status.dart';
import '../../core/api/chat_provider.dart';
import '../../core/api/deepseek_api.dart';
import '../../core/api/provider_registry.dart';
import '../../core/background/background_run_coordinator.dart';
import '../../core/billing/billing.dart';
import '../../core/db/chat_repository.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/files/attachment_rules.dart';
import '../../core/models/models.dart';
import '../../core/prompts/system_prompt.dart';
import '../../core/storage/key_store.dart';
import '../../core/storage/local_file_policy.dart';
import '../../core/storage/settings_controller.dart';
import '../../core/text/input_text.dart';
import '../../core/text/plain_preview.dart';
import '../../core/tools/client_tools.dart';
import '../../core/workspace/python_packages.dart';
import '../../core/workspace/workspace_service.dart';
import '../../l10n/app_strings.dart';

/// Что должна повторить кнопка «Повторить» в баннере ошибки.
///
/// Ошибка загрузки файла и ошибка ответа — разные операции: нельзя
/// запускать платную генерацию вместо повторной загрузки.
enum ChatRetry { none, upload }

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
    this.mime,
  });

  final String id;
  final String path;
  final String filename;
  final bool isImage;
  final String? mime;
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
    this.workspace,
    this.backgroundRuns,
    this.providers,
    bool draft = false,
  }) : _isDraft = draft;

  final ChatRepository repository;
  final DeepSeekApi api;
  final KeyStore keyStore;
  final SettingsController settings;
  final void Function(Conversation)? onConversationChanged;
  final ApiStatusController? apiStatus;
  final WorkspaceService? workspace;
  final BackgroundRunCoordinator? backgroundRuns;
  ProviderRegistry? providers;

  /// Профиль провайдера, закреплённый за этим чатом. Если чат относится к
  /// неизвестному/удалённому пользовательскому провайдеру, возвращает null:
  /// отправлять запрос с ключом неизвестно куда нельзя.
  ChatProvider? get provider {
    final found = providers?.byId(conversation.providerId);
    if (found != null) return found;
    if (conversation.providerId == ProviderRegistry.officialId) {
      return ProviderRegistry.deepSeek;
    }
    return null;
  }

  void updateProviders(ProviderRegistry? registry) {
    providers = registry;
  }

  Future<String?> _readProviderKey() async {
    if (conversation.providerId == ProviderRegistry.officialId) {
      return keyStore.read();
    }
    return keyStore.readProvider(conversation.providerId);
  }

  bool _ensureProvider() {
    if (provider != null) return true;
    conversationError = AppStrings.current.t('chat.providerMissing');
    _retryAction = ChatRetry.none;
    _safeNotify();
    return false;
  }

  static const _uuid = Uuid();

  /// Сколько последних сообщений держим в памяти при открытии чата.
  /// Полная ветка при необходимости подгружается из БД только на время
  /// формирования запроса к API.
  /// Сколько сообщений подгружается при открытии чата.
  ///
  /// SQLCipher отдаёт окно тем дольше, чем больше строк: на 535 сообщениях
  /// запрос занимал ~400 мс. Хвоста из 150 сообщений достаточно, чтобы
  /// открыть чат мгновенно; остальное — кнопкой «Загрузить ещё».
  static const int _initialWindow = 150;
  static const int _olderPageSize = 300;

  /// Верхняя граница контекста, который отправляем в API.
  /// 1.5M UTF-16 code units — это заметно меньше 1M токенов DeepSeek,
  /// но уже не даёт одному запросу съесть сотни мегабайт памяти.
  static const int _maxRequestChars = 1500000;

  /// Не пишем в SQLCipher каждый тик: минимальный прирост текста.
  static const int _draftMinChars = 256;

  /// Ограничения одного агентного хода берутся из настроек и защищают от
  /// бесконечных циклов инструментов и неожиданно большого счёта.
  int get _maxToolRounds => settings.agentMaxSteps;
  double get _maxTurnCostUsd => settings.agentMaxCostUsd;
  int get _maxTurnTokens => settings.agentMaxTokens;

  Conversation conversation;

  /// Сообщения текущей ветки в загруженном окне (от самого старого
  /// загруженного предка до листа).
  List<ChatMessage> messages = [];
  bool loading = true;
  bool streaming = false;
  bool uploading = false;
  bool hasOlderMessages = false;
  bool loadingOlder = false;
  String? conversationError;

  List<Attachment> pendingAttachments = [];
  List<PendingUpload> pendingUploads = [];
  List<Map<String, dynamic>> liveToolCalls = [];

  /// Последняя операция, которую можно повторить из баннера ошибки.
  ChatRetry _retryAction = ChatRetry.none;
  ChatRetry get retryAction => _retryAction;

  /// Параметры вложения, загрузка которого упала. Храним, чтобы кнопка
  /// «Повторить» повторяла именно upload, а не генерацию ответа.
  PendingUpload? _failedUpload;

  List<ChatMessage> _all = [];
  Map<String, int> _allIndex = {};
  Map<String, ChatMessage> _byId = {};
  Map<String?, List<ChatMessage>> _children = {};
  Map<String, int> _pathIndex = {};
  double _totalCostCache = 0;
  int _totalTokensCache = 0;
  bool _usageTotalsLoaded = false;
  bool _isDraft;
  bool _loaded = false;

  ChatSession? _session;
  Timer? _notifyTimer;
  Timer? _liveTimer;
  Timer? _draftTimer;
  Future<void> _draftQueue = Future<void>.value();
  bool _draftWriteInFlight = false;
  int _lastDraftContentLength = 0;
  int _lastDraftReasoningLength = 0;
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
  bool _autoResolving = false;

  /// id вызова инструмента, который сейчас выполняется. Используется UI,
  /// чтобы показать прогресс и не дать нажать «Разрешить» дважды.
  String? resolvingToolId;
  int _streamGeneration = 0;
  int _transportRetries = 0;
  int _toolRounds = 0;
  double _turnCostUsd = 0;
  int _turnTokens = 0;

  /// Токены служебных запросов веб-поиска, выполненных между ответами
  /// модели. Прибавляются к usage следующего ответа, чтобы расход и лимиты
  /// агентного хода учитывали и поиск.
  TokenUsage? _pendingSearchUsage;

  bool get _toolsActive => settings.tools;

  /// true только для пустого черновика, созданного этой сессией. Именно
  /// это, а не `messages.isEmpty`, даёт право удалить разговор при переходе
  /// на другой чат.
  bool get canDiscardDraft =>
      _isDraft &&
      _loaded &&
      !loading &&
      conversationError == null &&
      messages.isEmpty &&
      _all.isEmpty;

  // ---------------------------------------------------------------- загрузка

  Future<void> load() async {
    try {
      await _load();
    } catch (error) {
      if (_disposed) return;
      loading = false;
      conversationError = friendlyError(
        error,
        fallback: AppStrings.current.t('chat.loadFailed'),
      );
      _retryAction = ChatRetry.none;
      _safeNotify();
    }
  }

  Future<void> _load() async {
    final maxSeq = await repository.maxSeq(conversation.id);
    if (_disposed) return;
    final anchorSeq = conversation.currentMessageId == null
        ? maxSeq
        : await repository.seqOf(conversation.currentMessageId!) ?? maxSeq;
    if (_disposed) return;
    final anchor = anchorSeq ?? maxSeq;
    final rawMin = anchor == null ? null : anchor - _initialWindow + 1;
    final minSeq = rawMin == null ? null : (rawMin < 0 ? 0 : rawMin);
    final all = await repository.allMessages(conversation.id, minSeq: minSeq);
    if (_disposed) return;
    _applyAll(all, hasOlder: minSeq != null && minSeq > 0);

    // После краха во время стрима могли остаться незавершённые сообщения
    // не только в текущей ветке, но и в соседних. Нормализуем загруженное
    // окно; более старые ветки нормализуются при подгрузке.
    await _normalizeStale(_all);
    if (_disposed) return;
    if (messages.isNotEmpty &&
        conversation.currentMessageId != messages.last.id) {
      conversation = conversation.copyWith(currentMessageId: messages.last.id);
      await repository.touchConversation(
        conversation.id,
        currentMessageId: messages.last.id,
      );
    }
    if (_disposed) return;
    _loaded = true;
    _isDraft = _isDraft && messages.isEmpty;
    loading = false;
    _safeNotify();
    // Итог по расходу нужен только панели статистики: считаем его в фоне,
    // не задерживая показ чата.
    unawaited(_refreshUsageTotals());
  }

  Future<void> _normalizeStale(Iterable<ChatMessage> source) async {
    final staleStreaming = source
        .where((message) => message.status == MessageStatus.streaming)
        .toList(growable: false);
    for (final stale in staleStreaming) {
      if (_disposed) return;
      final cancelled = stale.copyWith(status: MessageStatus.cancelled);
      _trackMessage(cancelled);
      await repository.saveMessage(cancelled);
    }
    if (staleStreaming.isNotEmpty && !_disposed) _rebuildPath();
  }

  Future<void> _refreshUsageTotals() async {
    try {
      final usage = await repository.usageTotals(conversation.id);
      _totalTokensCache = usage.tokens;
      _totalCostCache = usage.cost;
      _usageTotalsLoaded = true;
    } catch (_) {
      // Счётчик в шапке не должен ломать открытие чата.
    }
  }

  Future<void> loadOlder() async {
    // Индексы активного стрима привязаны к текущему окну; подгрузка старых
    // сообщений во время генерации сдвинула бы их.
    if (_disposed ||
        streaming ||
        _finalizing ||
        loadingOlder ||
        !hasOlderMessages) {
      return;
    }
    loadingOlder = true;
    _safeNotify();
    try {
      final oldest = _all.isEmpty
          ? null
          : _all.map((message) => message.seq).reduce((a, b) => a < b ? a : b);
      if (oldest == null || oldest <= 0) {
        hasOlderMessages = false;
        return;
      }
      final older = await repository.messagesBefore(
        conversation.id,
        oldest,
        limit: _olderPageSize,
      );
      if (_disposed) return;
      if (older.isEmpty) {
        hasOlderMessages = false;
        return;
      }
      _prependOlder(older, hasOlder: older.length >= _olderPageSize);
      // Нормализуем только новую страницу: старая часть окна уже проверена
      // при предыдущих подгрузках. Это заметно дешевле на больших чатах.
      await _normalizeStale(older);
      if (_disposed) return;
    } catch (error) {
      if (!_disposed) {
        conversationError = friendlyError(
          error,
          fallback: AppStrings.current.t('chat.loadFailed'),
        );
        _retryAction = ChatRetry.none;
      }
    } finally {
      loadingOlder = false;
      if (!_disposed) _safeNotify();
    }
  }

  void _applyAll(List<ChatMessage> all, {bool hasOlder = false}) {
    _all = all;
    _allIndex = {for (var i = 0; i < all.length; i++) all[i].id: i};
    _byId = {for (final message in all) message.id: message};
    hasOlderMessages = hasOlder;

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

  /// Добавляет страницу старых сообщений без полной пересборки дерева.
  ///
  /// `_allIndex` пересобираем (индексы сдвигаются на длину страницы), но
  /// `_byId` и `_children` обновляем только новыми сообщениями. Раньше
  /// каждая подгрузка заново раскладывала по картам весь загруженный чат.
  void _prependOlder(List<ChatMessage> older, {required bool hasOlder}) {
    _all = [...older, ..._all];
    _allIndex = {for (var i = 0; i < _all.length; i++) _all[i].id: i};
    for (final message in older) {
      _byId[message.id] = message;
      final siblings = _children[message.parentId] ?? <ChatMessage>[];
      final index = siblings.indexWhere((item) => item.id == message.id);
      if (index == -1) {
        siblings.add(message);
      } else {
        siblings[index] = message;
      }
      siblings.sort(_compareMessages);
      _children[message.parentId] = siblings;
    }
    hasOlderMessages = hasOlder;
    _rebuildPath();
  }

  void _rebuildPath() {
    var current = conversation.currentMessageId;
    if (current == null || !_byId.containsKey(current)) {
      current = _deepestLeafId();
    }

    final path = <ChatMessage>[];
    final seen = <String>{};
    while (current != null && seen.add(current)) {
      final message = _byId[current];
      if (message == null) break;
      path.add(message);
      current = message.parentId;
    }
    messages = path.reversed.toList();
    _pathIndex = {for (var i = 0; i < messages.length; i++) messages[i].id: i};
  }

  /// Индекс сообщения в текущей ветке для `findChildIndexCallback`.
  int indexOfMessage(String id) => _pathIndex[id] ?? -1;

  String? _deepestLeafId() {
    final roots = _children[null];
    String? start;
    if (roots != null && roots.isNotEmpty) {
      start = roots.last.id;
    } else {
      // Окно может не содержать корень диалога. Берём самый поздний
      // загруженный лист, иначе чат выглядел бы пустым.
      final leaves = _all
          .where((message) => (_children[message.id]?.isEmpty ?? true))
          .toList(growable: false);
      if (leaves.isNotEmpty) {
        leaves.sort(_compareMessages);
        start = leaves.last.id;
      } else if (_all.isNotEmpty) {
        start = _all.last.id;
      }
    }
    if (start == null) return null;

    var node = _byId[start]!;
    final seen = <String>{};
    while (seen.add(node.id)) {
      final kids = _children[node.id];
      if (kids == null || kids.isEmpty) return node.id;
      node = kids.last;
    }
    return node.id;
  }

  void _trackMessage(ChatMessage message) {
    if (_disposed) return;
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

  /// Обновление промежуточного черновика без сортировки siblings и сброса
  /// кэшей: это происходит раз в несколько секунд и не должно быть дороже
  /// самого ответа.
  void _replaceDraftMessage(int index, ChatMessage message) {
    if (_disposed) return;
    if (index >= 0 && index < messages.length) {
      messages[index] = message;
    }
    final allIndex = _allIndex[message.id];
    if (allIndex != null) _all[allIndex] = message;
    _byId[message.id] = message;
    final siblings = _children[message.parentId];
    if (siblings != null) {
      final siblingIndex = siblings.indexWhere((m) => m.id == message.id);
      if (siblingIndex != -1) siblings[siblingIndex] = message;
    }
  }

  void _replaceMessageInMemory(ChatMessage message) {
    if (_disposed) return;
    final allIndex = _allIndex[message.id];
    if (allIndex == null) return; // сообщение вне загруженного окна
    _all[allIndex] = message;
    _byId[message.id] = message;
    final pathIndex = messages.indexWhere((m) => m.id == message.id);
    if (pathIndex != -1) messages[pathIndex] = message;
    final siblings = _children[message.parentId];
    if (siblings != null) {
      final siblingIndex = siblings.indexWhere((m) => m.id == message.id);
      if (siblingIndex != -1) siblings[siblingIndex] = message;
    }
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
    final seen = <String>{};
    while (seen.add(leaf.id)) {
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
    final profile = provider;
    if (profile == null) {
      _ensureProvider();
      return;
    }
    final image = isImage || AttachmentRules.isImage(filename);
    if (image && !profile.supportsImages) {
      conversationError = AppStrings.current.t(
        'chat.attachmentsUnsupportedProvider',
      );
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _safeNotify();
      return;
    }
    if (!image && !profile.capabilities.filesApi) {
      conversationError = AppStrings.current.t(
        'chat.documentsUnsupportedProvider',
      );
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _safeNotify();
      return;
    }

    final apiKey = await _readProviderKey();
    if (apiKey == null) {
      conversationError = AppStrings.current.t('chat.keyMissing');
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _safeNotify();
      return;
    }

    // Проверяем файл до создания чипа и до сети: иначе сервер сам ответит
    // 400/413, а пользователь будет ждать и не поймёт, что не так.
    final problem = await _attachmentProblem(
      path: path,
      filename: filename,
      isImage: image,
      profile: profile,
    );
    if (problem != null) {
      conversationError = problem;
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _safeNotify();
      return;
    }

    // Копируем выбранный снаружи файл в управляемый каталог приложения:
    // так его можно безопасно удалить при очистке чата без доступа cleaner
    // ко всему временному каталогу.
    var effectivePath = path;
    if (!await LocalFilePolicy.isManagedPath(path)) {
      final stored = await LocalFilePolicy.storePickedFile(path, filename);
      if (stored != null) effectivePath = stored;
    }

    // Провайдер без Files API: изображение остаётся локальным и уйдёт в
    // запрос как base64 `image_url`. Загружать его некуда.
    if (!profile.capabilities.filesApi) {
      final int bytes;
      try {
        bytes = await File(effectivePath).length();
      } catch (_) {
        conversationError = AppStrings.current.t('chat.uploadFailed');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      pendingAttachments = [
        ...pendingAttachments,
        Attachment(
          fileId: '',
          filename: filename,
          mime: mime,
          bytes: bytes,
          isImage: true,
          localPath: effectivePath,
        ),
      ];
      conversationError = null;
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _safeNotify();
      return;
    }

    final uploadId = _uuid.v4();
    pendingUploads = [
      ...pendingUploads,
      PendingUpload(
        id: uploadId,
        path: effectivePath,
        filename: filename,
        isImage: image,
        mime: mime,
      ),
    ];
    uploading = true;
    conversationError = null;
    _retryAction = ChatRetry.none;
    _failedUpload = null;
    _safeNotify();
    try {
      final attachment = await api.uploadFile(
        apiKey: apiKey,
        path: effectivePath,
        filename: filename,
        mime: mime,
        isImage: image,
        provider: profile,
      );
      pendingAttachments = [...pendingAttachments, attachment];
    } catch (error) {
      conversationError = friendlyError(
        error,
        fallback: AppStrings.current.t('chat.uploadFailed'),
      );
      _retryAction = ChatRetry.upload;
      _failedUpload = PendingUpload(
        id: uploadId,
        path: effectivePath,
        filename: filename,
        isImage: image,
        mime: mime,
      );
    } finally {
      pendingUploads = pendingUploads
          .where((upload) => upload.id != uploadId)
          .toList();
      uploading = pendingUploads.isNotEmpty;
      _safeNotify();
    }
  }

  /// Проверяет лимиты вложения до сети. Возвращает текст ошибки или null.
  Future<String?> _attachmentProblem({
    required String path,
    required String filename,
    required bool isImage,
    required ChatProvider profile,
  }) async {
    final int size;
    try {
      size = await File(path).length();
    } catch (_) {
      // Файл мог исчезнуть между выбором и загрузкой. Пусть upload
      // покажет свою обычную ошибку.
      return null;
    }
    if (isImage && !profile.capabilities.filesApi) {
      // Base64 в JSON-запросе не должен раздувать память: для inline-картинок
      // держим более скромный лимит, чем для Files API.
      if (size > AttachmentRules.inlineImageMaxBytes) {
        final l10n = AppStrings.current;
        final language = l10n.locale.languageCode;
        return l10n.t('chat.attachmentTooLarge', {
          'name': filename,
          'size': formatAttachmentSize(size, languageCode: language),
          'max': formatAttachmentSize(
            AttachmentRules.inlineImageMaxBytes,
            languageCode: language,
          ),
        });
      }
    }
    if (isImage) {
      try {
        final handle = await File(path).open();
        final header = await handle.read(16);
        await handle.close();
        if (!AttachmentRules.isImageContentValid(filename, header)) {
          return AppStrings.current.t('chat.attachmentInvalidImage', {
            'name': filename,
          });
        }
      } catch (_) {
        return AppStrings.current.t('chat.attachmentInvalidImage', {
          'name': filename,
        });
      }
    }
    final problem = AttachmentRules.validate(
      filename: filename,
      sizeBytes: size,
    );
    if (problem == null) return null;
    final l10n = AppStrings.current;
    final language = l10n.locale.languageCode;
    switch (problem) {
      case AttachmentProblem.unsupportedType:
        return l10n.t('chat.attachmentUnsupported', {'name': filename});
      case AttachmentProblem.nameTooLong:
        return l10n.t('chat.attachmentNameTooLong');
      case AttachmentProblem.tooLarge:
        return l10n.t('chat.attachmentTooLarge', {
          'name': filename,
          'size': formatAttachmentSize(size, languageCode: language),
          'max': formatAttachmentSize(
            AttachmentRules.maxBytesFor(filename),
            languageCode: language,
          ),
        });
      case AttachmentProblem.invalidImage:
        return l10n.t('chat.attachmentInvalidImage', {'name': filename});
    }
  }

  /// Повторяет именно ту операцию, которая упала: загрузку вложения или
  /// ничего, если ошибка не предполагает автоматического повтора.
  Future<void> retry() async {
    switch (_retryAction) {
      case ChatRetry.upload:
        final failed = _failedUpload;
        if (failed == null) return;
        _failedUpload = null;
        _retryAction = ChatRetry.none;
        conversationError = null;
        _safeNotify();
        await addAttachment(
          path: failed.path,
          filename: failed.filename,
          mime: failed.mime,
          isImage: failed.isImage,
        );
      case ChatRetry.none:
        break;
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
  ///
  /// [path] — именно тот путь, который уйдёт в API (может быть шире окна
  /// UI). Благодаря этому мы не сканируем и не держим лишние сообщения.
  Future<void> _ensureImagesUploaded(
    String apiKey,
    List<ChatMessage> path,
  ) async {
    final profile = provider;
    // Без Files API изображения не загружаются, а уходят в запрос как base64.
    if (profile == null || !profile.capabilities.filesApi) return;
    for (var i = 0; i < path.length; i++) {
      if (_disposed) return;
      final message = path[i];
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
        try {
          final file = File(safePath);
          final size = await file.length();
          final problem = AttachmentRules.validate(
            filename: attachment.filename,
            sizeBytes: size,
          );
          if (problem != null ||
              !AttachmentRules.isImage(attachment.filename)) {
            continue;
          }
          final handle = await file.open();
          final header = await handle.read(16);
          await handle.close();
          if (!AttachmentRules.isImageContentValid(
            attachment.filename,
            header,
          )) {
            continue;
          }
        } catch (_) {
          continue;
        }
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
                final mime =
                    AttachmentRules.imageMimeFor(attachment.filename) ??
                    'image/png';
                final uploaded = await api.uploadFile(
                  apiKey: apiKey,
                  path: entry.value,
                  filename: attachment.filename,
                  mime: mime,
                  isImage: true,
                  provider: profile,
                );
                return MapEntry(
                  entry.key,
                  Attachment(
                    fileId: uploaded.fileId,
                    filename: attachment.filename,
                    mime: mime,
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
          if (_disposed) return;
          for (final result in results) {
            updated[result.key] = result.value;
            if (result.value.fileId.isNotEmpty) changed = true;
          }
          start = end;
        }
      }

      if (changed) {
        path[i] = message.copyWith(attachments: updated);
        _replaceMessageInMemory(path[i]);
        await repository.saveMessage(path[i]);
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

  void _resetTurnBudget() {
    _toolRounds = 0;
    _turnCostUsd = 0;
    _turnTokens = 0;
    _pendingSearchUsage = null;
  }

  /// Возвращает текст причины, если агентный ход исчерпал лимит.
  String? _agentBudgetProblem() {
    if (_toolRounds >= _maxToolRounds) {
      return AppStrings.current.t('chat.agentStepLimit', {
        'steps': _maxToolRounds,
      });
    }
    if (_turnCostUsd >= _maxTurnCostUsd) {
      return AppStrings.current.t('chat.agentCostLimit');
    }
    if (_turnTokens >= _maxTurnTokens) {
      return AppStrings.current.t('chat.agentTokenLimit', {
        'tokens': _maxTurnTokens,
      });
    }
    return null;
  }

  /// Быстрая проверка сети перед платным запросом: в авиарежиме не ждём
  /// 30–90-секундный таймаут, а сразу показываем понятную ошибку.
  Future<bool> _hasNetwork() async {
    final status = apiStatus;
    if (status == null) return true;
    return status.hasNetwork();
  }

  Future<bool> send(String text, {List<Attachment>? attachments}) async {
    final trimmed = stripInvisibleFormatting(text).trim();
    final files = attachments ?? pendingAttachments;
    if (trimmed.isEmpty && files.isEmpty) return false;
    if (uploading) {
      conversationError = AppStrings.current.t('chat.uploadWait');
      _retryAction = ChatRetry.none;
      _safeNotify();
      return false;
    }
    if (!_beginOperation()) return false;

    try {
      if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
        conversationError = AppStrings.current.t('chat.resolveToolFirst');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return false;
      }

      if (!_ensureProvider()) return false;
      final apiKey = await _readProviderKey();
      if (_disposed) return false;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return false;
      }
      if (!await _hasNetwork()) {
        if (_disposed) return false;
        conversationError = AppStrings.current.t('error.noConnection');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return false;
      }
      if (_disposed) return false;

      conversationError = null;
      _retryAction = ChatRetry.none;
      _failedUpload = null;
      _transportRetries = 0;
      _resetTurnBudget();
      final now = DateTime.now();
      final baseSeq = await repository.nextSeq(conversation.id);
      if (_disposed) return false;

      final parentId = conversation.currentMessageId ?? _deepestLeafId();
      final userMessage = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        seq: baseSeq,
        role: MessageRole.user,
        content: trimmed,
        attachments: files,
        parentId: parentId,
        createdAt: now,
      );
      await repository.saveMessage(userMessage);
      _isDraft = false;
      _trackMessage(userMessage);
      if (_disposed) return false;

      final assistant = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        seq: baseSeq + 1,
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
        _retryAction = ChatRetry.none;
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
    await backgroundRuns?.cancel(conversationId: conversation.id);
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
    if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
      conversationError = AppStrings.current.t('chat.resolveToolFirst');
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    if (!_beginOperation()) return;

    try {
      if (!_ensureProvider()) return;
      final apiKey = await _readProviderKey();
      if (_disposed) return;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      if (!await _hasNetwork()) {
        if (_disposed) return;
        conversationError = AppStrings.current.t('error.noConnection');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      if (_disposed) return;

      final lastAssistant = messages.lastIndexWhere(
        (m) => m.role == MessageRole.assistant,
      );
      if (lastAssistant == -1) return;
      final target = messages[lastAssistant];

      conversationError = null;
      _retryAction = ChatRetry.none;
      _transportRetries = 0;
      _resetTurnBudget();

      // Неудачная попытка — не полноценная ветка: переиспользуем её строку,
      // чтобы счётчик вариантов не рос и в истории не оставалось «мёртвой»
      // ветки с одним текстом ошибки.
      if (target.status == MessageStatus.error) {
        final retry = target.copyWith(
          content: '',
          reasoning: '',
          status: MessageStatus.streaming,
          clearError: true,
          clearBlocksJson: true,
          clearCitationsJson: true,
          clearUsage: true,
          clearToolCallsJson: true,
          clearToolResultsJson: true,
        );
        await repository.saveMessage(retry);
        _trackMessage(retry);
        await _setCurrent(retry.id);
        _safeNotify();
        await _startStream(apiKey);
        return;
      }

      final variant =
          await repository.maxVariant(conversation.id, target.seq) + 1;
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
    final trimmed = stripInvisibleFormatting(text).trim();
    if (original == null || original.role != MessageRole.user) return;
    if (trimmed.isEmpty && original.attachments.isEmpty) {
      conversationError = AppStrings.current.t('chat.editEmpty');
      // Ошибка валидации не должна повторяться как платная генерация.
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    if (streaming || _finalizing) return;
    if (messages.any((m) => m.status == MessageStatus.awaitingTool)) {
      conversationError = AppStrings.current.t('chat.resolveToolFirst');
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    if (!_beginOperation()) return;

    try {
      if (!_ensureProvider()) return;
      final apiKey = await _readProviderKey();
      if (_disposed) return;
      if (apiKey == null) {
        conversationError = AppStrings.current.t('chat.keyMissing');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      if (!await _hasNetwork()) {
        if (_disposed) return;
        conversationError = AppStrings.current.t('error.noConnection');
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      if (_disposed) return;

      conversationError = null;
      _retryAction = ChatRetry.none;
      _transportRetries = 0;
      _resetTurnBudget();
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
    conversation = conversation.copyWith(
      title: title,
      titleAuto: false,
      updatedAt: DateTime.now(),
    );
    await repository.touchConversation(
      conversation.id,
      title: title,
      titleAuto: false,
    );
    // Заголовок в шапке читается из conversation. Без этого уведомления
    // AppBar оставался со старым названием до переключения чата.
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setThinking(bool value) async {
    if (streaming || _finalizing || conversation.thinking == value) return;
    conversation = conversation.copyWith(thinking: value);
    await repository.touchConversation(conversation.id, thinking: value);
    // Запоминаем выбор и как значение по умолчанию: иначе после включения
    // DeepThink в чате новый чат снова открывался бы с выключенным
    // размышлением, и казалось, что тумблер не работает.
    try {
      await settings.setThinking(value);
    } catch (_) {
      // Тестовые/урезанные реализации SettingsController могут не иметь сеттера.
    }
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  Future<void> setEffort(String value) async {
    if (streaming || _finalizing || conversation.effort == value) return;
    conversation = conversation.copyWith(effort: value);
    await repository.touchConversation(conversation.id, effort: value);
    try {
      await settings.setEffort(value);
    } catch (_) {}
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
    if (value && !(provider?.supportsWebSearch ?? true)) return;
    if (streaming || _finalizing || conversation.webSearch == value) return;
    conversation = conversation.copyWith(webSearch: value);
    await repository.touchConversation(conversation.id, webSearch: value);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  /// Для пустого черновика подхватывает провайдера и модель из настроек:
  /// чат ещё не начат, поэтому смешивать историю и биллинг не с чем.
  /// Существующие чаты провайдера не меняют.
  Future<void> adoptProviderIfDraft({
    required String providerId,
    required String model,
  }) async {
    if (!canDiscardDraft) return;
    if (conversation.providerId == providerId && conversation.model == model) {
      return;
    }
    final nextProvider = providers?.byId(providerId);
    conversation = conversation.copyWith(
      providerId: providerId,
      model: model,
      webSearch:
          conversation.webSearch && (nextProvider?.supportsWebSearch ?? true),
    );
    await repository.saveConversation(conversation);
    onConversationChanged?.call(conversation);
    _safeNotify();
  }

  // -------------------------------------------------------------- стриминг

  /// Полная ветка нужна API, но не должна постоянно жить в памяти UI.
  Future<List<ChatMessage>> _loadRequestPath() async {
    final leafId =
        conversation.currentMessageId ??
        (messages.isEmpty ? null : messages.last.id);
    if (leafId != null) {
      try {
        final path = await repository.messagePath(
          conversation.id,
          leafId,
          maxChars: _maxRequestChars,
        );
        if (path.isNotEmpty) return path;
      } catch (_) {
        // Повреждённое дерево не должно блокировать отправку: ниже
        // используем загруженное окно.
      }
    }
    return List<ChatMessage>.from(messages);
  }

  /// Оставляет последние сообщения, укладывающиеся в разумный бюджет.
  /// Начинаем с user-сообщения, чтобы не отправить «висячий» tool result.
  List<ChatMessage> _trimPathForRequest(
    List<ChatMessage> path,
    String? placeholderId,
  ) {
    final candidates = <ChatMessage>[];
    for (final message in path) {
      if (message.id == placeholderId) continue;
      if (message.role == MessageRole.system) continue;
      if (message.content.trim().isEmpty &&
          message.attachments.isEmpty &&
          message.functionCalls.isEmpty) {
        continue;
      }
      candidates.add(message);
    }

    var total = 0;
    final kept = <ChatMessage>[];
    for (var i = candidates.length - 1; i >= 0; i--) {
      final message = candidates[i];
      final size =
          message.content.length +
          message.reasoning.length +
          (message.blocksJson?.length ?? 0) +
          (message.toolCallsJson?.length ?? 0) +
          (message.toolResultsJson?.length ?? 0) +
          256;
      if (kept.isNotEmpty && total + size > _maxRequestChars) break;
      kept.add(message);
      total += size;
    }

    final result = kept.reversed.toList();
    while (result.length > 1 && result.first.role != MessageRole.user) {
      result.removeAt(0);
    }
    return result;
  }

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
      final placeholderId = conversation.currentMessageId;
      final requestPath = _trimPathForRequest(
        await _loadRequestPath(),
        placeholderId,
      );
      if (_disposed) return;
      if (generation != _streamGeneration || _cancelPending) {
        streaming = false;
        await _persistLastAssistant(MessageStatus.cancelled);
        _safeNotify();
        return;
      }
      await _ensureImagesUploaded(apiKey, requestPath);

      // Пока грузились вложения, пользователь мог нажать Stop или уйти в
      // другой чат. В этом случае запрос уже не нужен.
      if (_disposed) return;
      if (generation != _streamGeneration || _cancelPending) {
        streaming = false;
        await _persistLastAssistant(MessageStatus.cancelled);
        _safeNotify();
        return;
      }

      final profile = provider;
      if (profile == null) {
        streaming = false;
        _ensureProvider();
        return;
      }
      final webSearchActive =
          conversation.webSearch && profile.supportsWebSearch;
      // При включённых локальных инструментах веб-поиск выполняется
      // клиентским инструментом web_search отдельным запросом: DeepSeek API
      // запрещает смешивать серверный deepseek_web_search и function-calling.
      final serverWebSearch = webSearchActive && !_toolsActive;
      final clientWebSearch = webSearchActive && _toolsActive;
      ChatMessage? currentUser;
      for (final message in messages.reversed) {
        if (message.role == MessageRole.user) {
          currentUser = message;
          break;
        }
      }
      // Pro не принимает изображения, а серверный веб-поиск доступен только
      // на Flash. Модель чата при этом не меняется: переключение касается
      // только текущего запроса.
      final hasImage =
          currentUser?.attachments.any((attachment) => attachment.isImage) ??
          false;
      final needsFlash = hasImage || webSearchActive;
      final requestModel = needsFlash && conversation.model != 'deepseek-flash'
          ? 'deepseek-flash'
          : conversation.model;

      final payload = <Map<String, dynamic>>[];
      for (final message in requestPath) {
        payload.addAll(
          await _toApiMessages(
            message,
            profile: profile,
            includeImages: requestModel == 'deepseek-flash',
            // В серверном режиме поиска (без локальных инструментов)
            // function-calling не отправляется, поэтому историю вызовов
            // функций передавать не нужно.
            includeFunctionTools: !serverWebSearch,
          ),
        );
      }

      // Системный промт отправляется в каждом запросе: API не помнит
      // предыдущих раундов. Список инструментов подставляется по текущим
      // настройкам и режиму веб-поиска.
      final localToolsActive = _toolsActive;
      final systemPrompt = composeSystemPrompt(
        template: effectiveSystemPrompt(
          settings.systemPrompt,
          AppStrings.current.locale.languageCode,
        ),
        localTools: _toolsActive,
        webSearch: webSearchActive,
        workspacePackages: settings.allowWorkspacePackages,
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
      final runs = backgroundRuns;
      if (runs != null) {
        await runs.begin(
          conversationId: conversation.id,
          title: conversation.title,
        );
        if (_disposed || _cancelPending) {
          await runs.cancel(conversationId: conversation.id);
          return;
        }
        if (generation != _streamGeneration) return;
      }
      apiStatus?.beginRequest(providerId: profile.id);
      var reportedFirstToken = false;
      void reportFirstToken() {
        if (reportedFirstToken) return;
        reportedFirstToken = true;
        apiStatus?.firstToken(providerId: profile.id);
      }

      final session = api.startChat(
        ChatTurnRequest(
          apiKey: apiKey,
          model: requestModel,
          thinking: conversation.thinking,
          effort: conversation.effort,
          webSearch: serverWebSearch,
          tools: localToolsActive
              ? clientToolsFor(
                  AppStrings.current.locale.languageCode,
                  allowWorkspacePackages: settings.allowWorkspacePackages,
                  includeWebSearch: clientWebSearch,
                )
              : const [],
          messages: payload,
          maxTokens: settings.maxTokens,
        ),
        provider: profile,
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
              apiStatus?.requestSucceeded(providerId: profile.id);
              _session = null;
              _finalizing = true;
              streaming = false;
              liveToolCalls = [];
              var autoResolve = false;
              try {
                await _flushDraft();
                if (generation != _streamGeneration) return;
                final hasToolCalls = toolCalls != null && toolCalls.isNotEmpty;
                final pricedUsage = _priceUsage(
                  _withPendingSearchUsage(usage),
                  index,
                  model: requestModel,
                );
                if (pricedUsage != null) {
                  _turnCostUsd += pricedUsage.costUsd;
                  _turnTokens += pricedUsage.totalTokens;
                }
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
                  usage: pricedUsage,
                  toolCallsJson: hasToolCalls ? jsonEncode(toolCalls) : null,
                );
                autoResolve =
                    hasToolCalls &&
                    (settings.secretMode ||
                        toolCalls.any(
                          (call) => isWebSearchClientTool(
                            call['name'] as String? ?? '',
                          ),
                        ));
                if (runs != null) {
                  try {
                    if (hasToolCalls) {
                      final firstName =
                          toolCalls.first['name'] as String? ?? '';
                      await runs.awaitingAction(
                        conversationId: conversation.id,
                        title: conversation.title,
                        actionDescription: AppStrings.current.t(
                          'background.awaitingTool',
                          {'name': firstName},
                        ),
                      );
                    } else {
                      await runs.complete(
                        conversationId: conversation.id,
                        title: conversation.title,
                        preview: content.toString(),
                      );
                    }
                  } catch (_) {
                    // Уведомление не должно ломать сохранение ответа.
                  }
                }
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
                if (autoResolve) {
                  unawaited(_autoResolvePending(messages[index].id));
                }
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
                providerId: profile.id,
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
                try {
                  await backgroundRuns?.fail(
                    conversationId: conversation.id,
                    title: conversation.title,
                    error: message,
                  );
                } catch (_) {}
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
            providerId: profile.id,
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
            try {
              await backgroundRuns?.fail(
                conversationId: conversation.id,
                title: conversation.title,
                error: text,
              );
            } catch (_) {}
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
      try {
        await backgroundRuns?.fail(
          conversationId: conversation.id,
          title: conversation.title,
          error: conversationError ?? '',
        );
      } catch (_) {}
      _clearLive();
      _safeNotify();
    }
  }

  Future<List<Map<String, dynamic>>> _toApiMessages(
    ChatMessage message, {
    required ChatProvider profile,
    bool includeImages = true,
    bool includeFunctionTools = true,
  }) async {
    if (message.role == MessageRole.assistant) {
      final rawCalls = includeFunctionTools
          ? message.functionCalls
          : const <Map<String, dynamic>>[];
      // Повреждённая/старая история могла содержать повторяющиеся id
      // вызовов или результатов — API отвечает 400 на duplicate tool_call_id.
      final seenCallIds = <String>{};
      final calls = <Map<String, dynamic>>[];
      for (final item in rawCalls) {
        final id = item['id'];
        if (id is String && id.isEmpty) continue;
        if (id is String && !seenCallIds.add(id)) continue;
        calls.add(item);
      }
      // Сообщение могло состоять только из вызова функции. Если функции
      // сейчас не отправляются, такая пустая реплика не нужна и может
      // сломать валидацию истории.
      if (!includeFunctionTools &&
          message.content.isEmpty &&
          message.blocksJson == null) {
        return const [];
      }
      final map = <String, dynamic>{
        'role': 'assistant',
        'content': message.content.isEmpty && calls.isNotEmpty
            ? null
            : message.content,
      };
      // reasoning_content — поле официального DeepSeek; сторонние
      // OpenAI-совместимые шлюзы могут отвергать незнакомое поле.
      if (profile.capabilities.thinkingObject &&
          (conversation.webSearch || _toolsActive) &&
          message.reasoning.isNotEmpty) {
        map['reasoning_content'] = message.reasoning;
      }
      // Импортированные блоки показываем, но в API не отправляем.
      // Повреждённый JSON не должен ломать всю отправку сообщения.
      final blocks = message.blocksJson;
      if (profile.capabilities.serverTools &&
          blocks != null &&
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
      final results = includeFunctionTools
          ? message.toolResults
          : const <Map<String, dynamic>>[];
      final answeredIds = <String>{};
      for (final toolResult in results) {
        final id = toolResult['id'];
        if (id is! String || !answeredIds.add(id)) continue;
        result.add({
          'role': 'tool',
          'tool_call_id': id,
          'content': toolResult['content'] ?? '',
        });
      }
      for (final call in calls) {
        final id = call['id'];
        if (id is String && !answeredIds.contains(id)) {
          result.add({
            'role': 'tool',
            'tool_call_id': id,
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
        if (!includeImages && attachment.isImage) continue;
        if (profile.capabilities.filesApi && attachment.fileId.isNotEmpty) {
          blocks.add({'type': 'file', 'file_id': attachment.fileId});
          continue;
        }
        if (attachment.isImage && profile.capabilities.imageInput) {
          final inline = await _inlineImageBlock(attachment);
          if (inline != null) blocks.add(inline);
        }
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

  Future<Map<String, dynamic>?> _inlineImageBlock(Attachment attachment) async {
    final path = attachment.localPath;
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      final length = await file.length();
      if (length <= 0 || length > AttachmentRules.inlineImageMaxBytes) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (!AttachmentRules.isImageContentValid(attachment.filename, bytes)) {
        return null;
      }
      final mime =
          AttachmentRules.imageMimeFor(attachment.filename) ??
          _imageMimeFor(attachment.filename);
      final data = base64Encode(bytes);
      return {
        'type': 'image_url',
        'image_url': {'url': 'data:$mime;base64,$data'},
      };
    } catch (_) {
      return null;
    }
  }

  static String _imageMimeFor(String filename) {
    final ext = AttachmentRules.extensionOf(filename);
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      _ => 'image/png',
    };
  }

  // -------------------------------------------------------- вызовы функций

  Future<void> resolveTool(
    String messageId,
    String callId, {
    bool allow = true,
    bool autonomous = false,
    String? fileContent,
    String? fileName,
    String? approvedWorkspaceContent,
  }) async {
    if (_disposed) return;
    if (streaming || _finalizing) {
      conversationError = AppStrings.current.t('chat.toolWait');
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    if (resolvingToolId != null) return;
    resolvingToolId = callId;
    _safeNotify();
    var resumeAuto = false;

    try {
      final message = _byId[messageId];
      if (message == null) {
        conversationError = AppStrings.current.t('chat.toolGone');
        _retryAction = ChatRetry.none;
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
        _retryAction = ChatRetry.none;
        _safeNotify();
        return;
      }
      // Защита от повторного выполнения: старый UI или гонка могли
      // отправить тот же callId, когда результат уже сохранён.
      if (message.toolResults.any((r) => r['id'] == callId)) return;

      ToolExecution result;
      final toolName = call['name'] as String? ?? '';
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
        try {
          if (isWebSearchClientTool(toolName)) {
            result = await _executeWebSearchTool(toolName, arguments);
          } else {
            result = await ClientTools.execute(
              toolName,
              arguments,
              fileContent: fileContent,
              fileName: fileName,
              workspace: workspace,
              allowWorkspacePackages: settings.allowWorkspacePackages,
              packagePins: autonomous
                  ? PythonPackagesManifest.current.installablePackages
                  : null,
              approvedWorkspaceContent: approvedWorkspaceContent,
            );
          }
        } catch (error, stack) {
          debugPrint('Tool $toolName failed: $error\n$stack');
          result = ToolExecution(
            false,
            friendlyError(
              error,
              fallback: AppStrings.current.t('tool.webSearchFailed'),
            ),
          );
        }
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
      _replaceMessageInMemory(updated);
      await repository.saveMessage(updated);
      _safeNotify();

      if (pending.isEmpty) {
        await _continueAfterTools(updated.id);
      } else {
        resumeAuto = pending.any(
          (c) => isWebSearchClientTool(c['name'] as String? ?? ''),
        );
      }
    } finally {
      resolvingToolId = null;
      _safeNotify();
      if (resumeAuto) unawaited(_autoResolvePending(messageId));
    }
  }

  /// Выполняет клиентский инструмент веб-поиска отдельным запросом к
  /// DeepSeek с серверными инструментами. Основной запрос при этом остаётся
  /// обычным function-calling запросом и может параллельно вызывать
  /// Workspace-инструменты.
  Future<ToolExecution> _executeWebSearchTool(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final profile = provider;
    if (profile == null || !profile.supportsWebSearch) {
      return ToolExecution(false, AppStrings.current.t('tool.webSearchFailed'));
    }
    final apiKey = await _readProviderKey();
    if (apiKey == null) {
      return ToolExecution(false, AppStrings.current.t('chat.keyMissing'));
    }
    final english = AppStrings.current.locale.languageCode == 'en';
    final isSearch = name == kWebSearchClientTool;
    final query = isSearch ? (arguments['query'] as String? ?? '').trim() : '';
    final url = isSearch ? '' : (arguments['url'] as String? ?? '').trim();
    if (isSearch && (query.isEmpty || query.length > 2000)) {
      return ToolExecution(
        false,
        AppStrings.current.t('tool.webSearchQueryRequired'),
      );
    }
    if (!isSearch) {
      final uri = Uri.tryParse(url);
      if (url.isEmpty ||
          uri == null ||
          !(uri.scheme == 'http' || uri.scheme == 'https') ||
          uri.host.isEmpty) {
        return ToolExecution(
          false,
          AppStrings.current.t('tool.webSearchUrlInvalid'),
        );
      }
    }
    final systemPrompt = isSearch
        ? (english
              ? 'You are a web search helper for another assistant. Use '
                    'deepseek_web_search to find current information for the '
                    'request. Return a concise factual summary with key '
                    'numbers, dates and source URLs. Do not perform local '
                    'actions and do not invent facts or links.'
              : 'Ты — помощник по веб-поиску для другого ассистента. Используй '
                    'deepseek_web_search, чтобы найти актуальную информацию по '
                    'запросу. Верни краткую фактическую сводку с ключевыми '
                    'числами, датами и ссылками на источники. Не выполняй '
                    'локальные действия и не выдумывай факты или ссылки.')
        : (english
              ? 'You are a web page reader for another assistant. Use '
                    'deepseek_read_url to open the page and return its key '
                    'facts and summary. Do not invent content.'
              : 'Ты — помощник по чтению веб-страниц для другого ассистента. '
                    'Используй deepseek_read_url, чтобы открыть страницу, и '
                    'верни краткое содержание и ключевые факты. Не выдумывай '
                    'содержимое.');
    final userPrompt = isSearch
        ? (english ? 'Search query: $query' : 'Поисковый запрос: $query')
        : (english
              ? 'Open and read URL: $url'
              : 'Открой и прочитай ссылку: $url');
    final session = api.startChat(
      ChatTurnRequest(
        apiKey: apiKey,
        model: 'deepseek-flash',
        thinking: false,
        effort: 'low',
        webSearch: true,
        tools: const [],
        messages: [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
        maxTokens: settings.maxTokens < 4096 ? settings.maxTokens : 4096,
      ),
      provider: profile,
    );
    _session = session;
    final content = StringBuffer();
    String? citationsJson;
    String? blocksJson;
    TokenUsage? usage;
    String? failure;
    try {
      await for (final event in session.events) {
        if (_disposed || _cancelPending) {
          await session.stop();
          return ToolExecution(false, AppStrings.current.t('chat.stopped'));
        }
        switch (event) {
          case ReasoningDelta():
          case ToolStepStarted():
          case ToolStepCompleted():
            break;
          case ContentDelta(:final text):
            content.write(text);
          case ChatFinished(
            citationsJson: final finishedCitations,
            blocksJson: final finishedBlocks,
            usage: final finishedUsage,
          ):
            citationsJson = finishedCitations;
            blocksJson = finishedBlocks;
            usage = finishedUsage;
          case ChatFailed(:final message):
            failure = message;
        }
      }
    } finally {
      if (identical(_session, session)) _session = null;
    }
    if (_disposed) {
      return ToolExecution(false, AppStrings.current.t('chat.stopped'));
    }
    if (failure != null) {
      return ToolExecution(false, failure);
    }
    if (usage != null) _addPendingSearchUsage(usage);
    var text = content.toString().trim();
    if (text.isEmpty) {
      return ToolExecution(false, AppStrings.current.t('tool.webSearchEmpty'));
    }
    const maxResultChars = 12000;
    if (text.length > maxResultChars) {
      text = '${text.substring(0, maxResultChars)}…';
    }
    final sources = _extractSearchSources(citationsJson, blocksJson);
    if (sources.isNotEmpty) {
      final links = sources
          .map((source) => '- [${source.title}](${source.url})')
          .join('\n');
      text =
          '$text\n\n${AppStrings.current.t('tool.webSearchSources')}\n$links';
    }
    return ToolExecution(true, text);
  }

  List<({String title, String url})> _extractSearchSources(
    String? citationsJson,
    String? blocksJson,
  ) {
    final seen = <String>{};
    final result = <({String title, String url})>[];
    void add(String? rawUrl, String? rawTitle) {
      final url = rawUrl?.trim() ?? '';
      if (url.isEmpty || !seen.add(url)) return;
      final title = rawTitle?.trim() ?? '';
      result.add((title: title.isEmpty ? url : title, url: url));
    }

    if (citationsJson != null && citationsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(citationsJson);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map) continue;
            final citation = Citation.tryParse(item.cast<String, dynamic>());
            if (citation != null) add(citation.url, citation.title);
          }
        }
      } catch (_) {}
    }
    if (blocksJson != null && blocksJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(blocksJson);
        if (decoded is List) {
          for (final step in decoded) {
            if (step is! Map) continue;
            final calls = step['calls'];
            if (calls is! List) continue;
            for (final call in calls) {
              if (call is! Map) continue;
              final sources = call['sources'];
              if (sources is List) {
                for (final source in sources) {
                  if (source is Map) {
                    add(source['url'] as String?, source['title'] as String?);
                  }
                }
              }
              final page = call['page'];
              if (page is Map) {
                add(page['url'] as String?, page['title'] as String?);
              }
            }
          }
        }
      } catch (_) {}
    }
    return result;
  }

  /// Автономный агент: выполняет без диалогов только инструменты Workspace
  /// из allowlist. `save_file` и `read_local_file` остаются ручными, а
  /// запуск кода (`workspace_run`) — только при отдельном разрешении.
  /// Клиентский веб-поиск безопасен и выполняется автоматически всегда.
  Future<void> _autoResolvePending(String messageId) async {
    if (_autoResolving) return;
    _autoResolving = true;
    try {
      while (!_disposed) {
        final message = _byId[messageId];
        if (message == null || message.pendingToolCalls.isEmpty) break;
        final call = message.pendingToolCalls.first;
        final callId = call['id'] as String? ?? '';
        if (callId.isEmpty) break;
        final name = call['name'] as String? ?? '';
        String? packageName;
        String? packageVersion;
        if (name == kAutonomousPackageInstallTool) {
          try {
            final decoded = jsonDecode(call['arguments'] as String? ?? '{}');
            if (decoded is Map) {
              if (decoded['name'] is String) {
                packageName = decoded['name'] as String;
              }
              if (decoded['version'] is String) {
                packageVersion = decoded['version'] as String;
              }
            }
          } catch (_) {
            packageName = null;
            packageVersion = null;
          }
        }
        final allowed =
            isWebSearchClientTool(name) ||
            autonomousToolAllowed(
              name,
              autonomousAgent: settings.secretMode,
              allowCodeRun: settings.autonomousCodeRun,
              allowWorkspacePackages: settings.allowWorkspacePackages,
              packageName: packageName,
              packageVersion: packageVersion,
            );
        if (!allowed) break;
        await resolveTool(messageId, callId, allow: true, autonomous: true);
      }
    } finally {
      _autoResolving = false;
    }
  }

  Future<void> _continueAfterTools(String parentId) async {
    final budgetProblem = _agentBudgetProblem();
    if (budgetProblem != null) {
      conversationError = budgetProblem;
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    _toolRounds++;
    if (!_ensureProvider()) return;
    final apiKey = await _readProviderKey();
    if (_disposed) return;
    if (apiKey == null) {
      conversationError = AppStrings.current.t('chat.keyMissing');
      _retryAction = ChatRetry.none;
      _safeNotify();
      return;
    }
    _transportRetries = 0;
    final nextSeq = await repository.nextSeq(conversation.id);
    if (_disposed) return;
    final assistant = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      seq: nextSeq,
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
      clearBlocksJson: blocksJson == null,
      citationsJson: citationsJson,
      clearCitationsJson: citationsJson == null,
      usage: usage,
      clearUsage: usage == null,
      toolCallsJson: toolCallsJson,
      clearToolCallsJson: toolCallsJson == null,
    );
    messages[index] = message;
    _trackMessage(message);
    await repository.saveMessage(message);
    if (_disposed) return;
    // Не пересчитываем расход всего чата после каждого ответа: на тысячах
    // сообщений это O(n) чтение и разбор JSON в конце каждой генерации.
    // Достаточно добавить стоимость нового ответа к уже известному итогу.
    if (usage != null && _usageTotalsLoaded) {
      _totalTokensCache += usage.totalTokens;
      _totalCostCache += usage.costUsd;
    }
    await repository.touchConversation(
      conversation.id,
      preview: content.isEmpty ? null : _previewFor(content),
    );
    if (content.isNotEmpty) _setLocalPreview(content);
  }

  static String _previewFor(String text) => plainPreview(text);

  void _setLocalPreview(String text) {
    final preview = _previewFor(text);
    if (preview.isEmpty || preview == conversation.preview) return;
    conversation = conversation.copyWith(
      preview: preview,
      updatedAt: DateTime.now(),
    );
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

    conversation = conversation.copyWith(
      title: title,
      titleAuto: false,
      updatedAt: DateTime.now(),
    );
    await repository.touchConversation(
      conversation.id,
      title: title,
      titleAuto: false,
    );
    onConversationChanged?.call(conversation);
  }

  // --------------------------------------------------------------- прочее

  List<ChatMessage> get allMessages => List.unmodifiable(_all);

  double get totalCostUsd {
    if (_usageTotalsLoaded) return _totalCostCache;
    var total = 0.0;
    for (final message in _all) {
      total += message.usage?.costUsd ?? 0;
    }
    return total;
  }

  int get totalTokens {
    if (_usageTotalsLoaded) return _totalTokensCache;
    var total = 0;
    for (final message in _all) {
      total += message.usage?.totalTokens ?? 0;
    }
    return total;
  }

  /// Добавляет к usage ответа токены выполненных поисковых запросов.
  TokenUsage? _withPendingSearchUsage(TokenUsage? base) {
    final extra = _pendingSearchUsage;
    if (extra == null) return base;
    _pendingSearchUsage = null;
    if (extra.isEmpty) return base;
    final main = base ?? const TokenUsage();
    return TokenUsage(
      promptTokens: main.promptTokens + extra.promptTokens,
      completionTokens: main.completionTokens + extra.completionTokens,
      totalTokens: main.totalTokens + extra.totalTokens,
      cacheHitTokens: main.cacheHitTokens + extra.cacheHitTokens,
      cacheMissTokens: main.cacheMissTokens + extra.cacheMissTokens,
    );
  }

  void _addPendingSearchUsage(TokenUsage usage) {
    if (usage.isEmpty) return;
    final current = _pendingSearchUsage;
    _pendingSearchUsage = TokenUsage(
      promptTokens: (current?.promptTokens ?? 0) + usage.promptTokens,
      completionTokens:
          (current?.completionTokens ?? 0) + usage.completionTokens,
      totalTokens: (current?.totalTokens ?? 0) + usage.totalTokens,
      cacheHitTokens: (current?.cacheHitTokens ?? 0) + usage.cacheHitTokens,
      cacheMissTokens: (current?.cacheMissTokens ?? 0) + usage.cacheMissTokens,
    );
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
    _draftWriteInFlight = false;
    _lastDraftContentLength = 0;
    _lastDraftReasoningLength = 0;
    _scheduleDraftCheckpoint(index, content, reasoning, generation);
  }

  void _scheduleDraftCheckpoint(
    int index,
    StringBuffer content,
    StringBuffer reasoning,
    int generation,
  ) {
    if (_disposed || generation != _streamGeneration || !streaming) return;
    _draftTimer?.cancel();
    final length = content.length > reasoning.length
        ? content.length
        : reasoning.length;
    // Чем длиннее ответ, тем дороже полная перезапись в SQLCipher.
    final delay = length > 32000
        ? const Duration(seconds: 6)
        : length > 12000
        ? const Duration(seconds: 4)
        : const Duration(seconds: 2);
    _draftTimer = Timer(delay, () {
      _draftTimer = null;
      if (_disposed || generation != _streamGeneration || !streaming) return;
      final contentLength = content.length;
      final reasoningLength = reasoning.length;
      final delta =
          (contentLength - _lastDraftContentLength).abs() +
          (reasoningLength - _lastDraftReasoningLength).abs();
      if (delta < _draftMinChars) {
        _scheduleDraftCheckpoint(index, content, reasoning, generation);
        return;
      }
      if (_draftWriteInFlight) {
        _scheduleDraftCheckpoint(index, content, reasoning, generation);
        return;
      }
      _lastDraftContentLength = contentLength;
      _lastDraftReasoningLength = reasoningLength;
      _draftWriteInFlight = true;
      _draftQueue = _draftQueue
          .then(
            (_) => _writeDraft(
              index,
              content.toString(),
              reasoning.toString(),
              generation,
            ),
          )
          .catchError((Object _) {})
          .whenComplete(() {
            _draftWriteInFlight = false;
            if (!_disposed && generation == _streamGeneration && streaming) {
              _scheduleDraftCheckpoint(index, content, reasoning, generation);
            }
          });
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
    _replaceDraftMessage(index, message);
    await repository.saveMessage(message);
  }

  Future<void> _flushDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    await _draftQueue;
    _draftWriteInFlight = false;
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
    final text = content.toString();
    liveDraft.value = StreamingDraft(
      messageId: messageId,
      content: text,
      reasoning: reasoning.toString(),
    );
    if (text.isNotEmpty) {
      unawaited(
        (backgroundRuns?.update(text) ?? Future<void>.value()).catchError(
          (Object _) {},
        ),
      );
    }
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
    if (!_liveDraftDisposed) liveDraft.value = null;
    _liveDraftDisposed = true;
    _liveTimer?.cancel();
    _liveMessageId = null;
    _liveContent = null;
    _liveReasoning = null;
    // Немедленно отпускаем ссылки на историю: Home уже мог открыть другой
    // большой чат, а старый HTTP-запрос доигрывал в фоне.
    messages = const [];
    _all = const [];
    _allIndex = const {};
    _byId = const {};
    _children = const {};
    final session = _session;
    _session = null;
    if (session != null) unawaited(session.stop());
    if (backgroundRuns != null) {
      unawaited(
        backgroundRuns!
            .cancel(conversationId: conversation.id)
            .catchError((Object _) {}),
      );
    }
    super.dispose();
  }
}
