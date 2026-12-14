import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../app/widgets/rotation_instant.dart';
import '../../app/widgets/app_bottom_sheet.dart';
import '../../core/billing/billing.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/models/models.dart';
import '../../core/storage/draft_autosave.dart';
import '../../core/update/update_service.dart';
import '../../l10n/app_strings.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_screen.dart';
import '../chat/widgets/usage_sheet.dart';
import '../update/update_dialog.dart';
import '../chats/chats_controller.dart';
import '../chats/chats_drawer.dart';
import '../chats/stats_sheet.dart';
import '../settings/key_setup_sheet.dart';
import '../settings/settings_screen.dart';
import '../status/api_status_indicator.dart';
import '../workspace/workspace_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeError extends StatelessWidget {
  const _HomeError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 36),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                onRetry();
              },
              child: Text(context.l10n.t('common.retry')),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver, SkipLayoutAnimationOnRotation {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  late final AppServices _services;
  late final ChatsController _chats;
  Timer? _statusTimer;

  ChatController? _chat;
  String? _currentId;
  bool _ready = false;
  String? _fatalError;
  Future<void> _chatQueue = Future<void>.value();

  /// Неотправленный текст по id чата. Загружается из зашифрованной БД при
  /// старте и сохраняется с дебаунсом, поэтому переживает force-stop.
  final Map<String, String> _drafts = {};
  late final DraftAutosave _draftAutosave;

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    _chats = ChatsController(
      repository: _services.repository,
      settings: _services.settings,
    );
    _draftAutosave = DraftAutosave(
      save: _services.repository.saveDraft,
      // Короткая пауза перед записью: при force-stop успевает сохраниться
      // почти всё, но набор текста не превращается в запись на каждый символ.
      debounce: const Duration(milliseconds: 300),
      onSaved: (id) {
        // Черновик пустого чата делает его видимым в истории только после
        // записи в БД. Обновляем список, если такого чата ещё нет.
        if (!mounted || _chats.byId(id) != null) return;
        unawaited(_chats.load());
      },
    );
    _services.historyRevision.addListener(_onHistoryChanged);
    _services.backgroundRuns.pendingConversationId.addListener(
      _onPendingConversation,
    );
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
    _initStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _services.historyRevision.removeListener(_onHistoryChanged);
    _services.backgroundRuns.pendingConversationId.removeListener(
      _onPendingConversation,
    );
    unawaited(_draftAutosave.dispose());
    _chat?.dispose();
    _chats.dispose();
    super.dispose();
  }

  Future<void> _initStatus() async {
    final provider = _services.activeProvider;
    final key = await _services.readKeyForProvider(provider.id);
    if (!mounted) return;
    _services.apiStatus.start(apiKey: key, provider: provider);
    _restartStatusTimer();
  }

  void _restartStatusTimer() {
    _statusTimer?.cancel();
    // Активный probe — раз в 5 минут. Пассивный режим обновляет точку
    // после каждого реального запроса, так что этого достаточно.
    _statusTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _services.apiStatus.probe();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _services.apiStatus.probeIfStale();
      _restartStatusTimer();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      _statusTimer?.cancel();
      // force-stop не пришлёт paused, но при обычном сворачивании успеваем
      // сохранить введённый текст.
      unawaited(_draftAutosave.flush());
    }
  }

  void _onHistoryChanged() {
    unawaited(_reloadHistory());
  }

  void _onPendingConversation() {
    if (!mounted || !_ready || _fatalError != null) return;
    final id = _services.backgroundRuns.pendingConversationId.value;
    if (id == null || id.isEmpty) return;
    _services.backgroundRuns.pendingConversationId.value = null;
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeDrawer();
    unawaited(_open(id));
  }

  void _showError(Object error) {
    if (!mounted) return;
    final text = friendlyError(
      error,
      fallback: context.l10n.t('common.retryAction'),
    );
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _reloadHistory() async {
    if (!mounted) return;
    try {
      await _chats.load();
      if (!mounted) return;
      if (_chats.lastError != null) {
        // Не считаем неудачную загрузку удалением текущего чата.
        _showError(_chats.lastError!);
        return;
      }

      final currentId = _currentId;
      if (currentId == null) return;
      if (_chats.byId(currentId) != null) return;

      // Список может быть отфильтрован поиском. Проверяем именно БД, а не
      // результат фильтра, иначе открытый чат можно ошибочно закрыть.
      final stillExists = await _services.repository.conversation(currentId);
      if (stillExists != null) return;

      // Текущий чат удалён (например, «Удалить все чаты») — закрываем его,
      // чтобы новые сообщения не писались в осиротевшую БД.
      _chat?.dispose();
      _chat = null;
      _currentId = null;
      setState(() {});
      if (_chats.conversations.isNotEmpty) {
        await _open(_chats.conversations.first.id);
      } else {
        await _newChat();
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _bootstrap() async {
    try {
      // Черновики поднимаем до уборки и загрузки истории: чат без сообщений
      // с непустым черновиком не должен удаляться при старте.
      try {
        _drafts.addAll(await _services.repository.allDrafts());
      } catch (_) {}
      if (!mounted) return;
      // Пустые черновики прошлых запусков не должны копиться в БД и
      // всплывать в истории. Делаем это до открытия нового чата.
      // Уборка не критична: её сбой не должен мешать запуску приложения.
      try {
        await _services.repository.deleteEmptyConversations();
      } catch (_) {}
      if (!mounted) return;
      await _chats.load();
      if (!mounted) return;
      if (_chats.lastError != null) throw _chats.lastError!;
      var openedPending = false;
      final pending = _services.backgroundRuns.pendingConversationId.value;
      if (pending != null && pending.isNotEmpty) {
        _services.backgroundRuns.pendingConversationId.value = null;
        unawaited(_services.backgroundRuns.cancelResult(pending));
        final exists =
            _chats.byId(pending) != null ||
            await _services.repository.conversation(pending) != null;
        if (exists && mounted) {
          await _open(pending);
          openedPending = true;
        }
      }
      if (!openedPending) {
        if (_chats.conversations.isNotEmpty) {
          await _open(_chats.conversations.first.id);
        } else {
          await _newChat();
        }
      }
      if (!mounted) return;
      if (_fatalError != null) {
        setState(() => _ready = true);
        return;
      }
      if (_chat == null) {
        throw StateError('Не удалось открыть или создать чат.');
      }
      setState(() {
        _ready = true;
        _fatalError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ready = true;
        _fatalError = friendlyError(
          error,
          fallback: context.l10n.t('chat.openHistoryFailed'),
        );
      });
    }
  }

  Future<void> _retryBootstrap() async {
    if (!mounted) return;
    setState(() {
      _ready = false;
      _fatalError = null;
    });
    await _bootstrap();
  }

  /// Все переходы между чатами выполняются строго по одному. Раньше два
  /// быстрых тапа могли одновременно вызвать `_closeEmptyDraft`, и второй
  /// тап удалял ещё не дочитанный первый чат.
  Future<T> _runExclusive<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _chatQueue = _chatQueue
        .then((_) async {
          try {
            result.complete(await action());
          } catch (error, stack) {
            result.completeError(error, stack);
          }
        })
        .catchError((Object _) {});
    return result.future;
  }

  Future<void> _closeEmptyDraft() async {
    final chat = _chat;
    if (chat == null) return;
    await _draftAutosave.flush();
    // Удаляем только пустой черновик без текста. `messages.isEmpty` само
    // по себе означает и «ещё грузится», и «ошибка чтения» — в этих
    // случаях удалять нельзя. Чат с непустым черновиком остаётся в
    // истории и открывается после перезапуска.
    final draft = _drafts[chat.conversation.id] ?? '';
    if (chat.canDiscardDraft && draft.trim().isEmpty) {
      try {
        await _chats.delete(chat.conversation.id);
      } catch (_) {
        // Не удалось удалить пустой черновик — не блокируем переход.
      }
      _drafts.remove(chat.conversation.id);
      _draftAutosave.forget(chat.conversation.id);
    }
    chat.dispose();
    _chat = null;
    _currentId = null;
  }

  Future<void> _open(String id, {bool draft = false}) {
    return _runExclusive(() => _openChat(id, draft: draft));
  }

  Future<void> _openChat(String id, {required bool draft}) async {
    if (_currentId == id) return;
    try {
      await _closeEmptyDraft();
      if (!mounted) return;

      final conversation =
          _chats.byId(id) ?? await _services.repository.conversation(id);
      if (!mounted) return;
      if (conversation == null) {
        setState(() {
          _fatalError = context.l10n.t('chat.notFound');
        });
        return;
      }
      unawaited(_services.backgroundRuns.cancelResult(id));

      final controller = ChatController(
        repository: _services.repository,
        api: _services.api,
        keyStore: _services.keyStore,
        settings: _services.settings,
        conversation: conversation,
        providers: _services.providers,
        apiStatus: _services.apiStatus,
        workspace: _services.workspace,
        backgroundRuns: _services.backgroundRuns,
        draft: draft,
        onConversationChanged: (updated) {
          _chats.upsertLocal(updated);
          if (mounted) setState(() {});
        },
      );

      setState(() {
        _chat = controller;
        _currentId = id;
        _fatalError = null;
      });
      await controller.load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fatalError = friendlyError(
          error,
          fallback: context.l10n.t('chat.loadFailed'),
        );
      });
    }
  }

  Future<void> _newChat() {
    AppFeedback.selection();
    FocusManager.instance.primaryFocus?.unfocus();
    return _runExclusive(_newChatInternal);
  }

  Future<void> _newChatInternal() async {
    try {
      await _closeEmptyDraft();
      if (!mounted) return;
      final conversation = await _chats.create();
      if (!mounted) return;
      await _openChat(conversation.id, draft: true);
      _scaffoldKey.currentState?.closeDrawer();
    } catch (error) {
      if (!mounted) return;
      final text = friendlyError(
        error,
        fallback: context.l10n.t('chat.createFailed'),
      );
      setState(() => _fatalError = text);
      _showError(error);
    }
  }

  Future<void> _rename(Conversation conversation, String title) async {
    try {
      await _chats.rename(conversation.id, title);
      final chat = _chat;
      if (chat != null && chat.conversation.id == conversation.id) {
        await chat.applyLocalTitle(title.trim());
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _delete(Conversation conversation) {
    return _runExclusive(() => _deleteInternal(conversation));
  }

  Future<void> _deleteInternal(Conversation conversation) async {
    try {
      await _chats.delete(conversation.id);
    } catch (error) {
      _showError(error);
      return;
    }
    _drafts.remove(conversation.id);
    _draftAutosave.forget(conversation.id);
    if (_currentId != conversation.id) return;
    _chat?.dispose();
    _chat = null;
    _currentId = null;
    if (!mounted) return;
    if (_chats.conversations.isNotEmpty) {
      await _openChat(_chats.conversations.first.id, draft: false);
    } else {
      await _newChatInternal();
    }
  }

  Future<void> _shareChat(ChatController chat) async {
    AppFeedback.light();
    try {
      final file = await _services.exporter.writeMarkdown(
        chat.conversation,
        chat.messages,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: chat.conversation.title,
        ),
      );
      unawaited(
        Future<void>.delayed(
          const Duration(seconds: 30),
          () => _services.exporter.cleanupExports(),
        ),
      );
      AppFeedback.success();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(error, fallback: context.l10n.t('chat.shareFailed')),
          ),
        ),
      );
    }
  }

  Future<void> _showUsage(ChatController chat) async {
    AppFeedback.selection();
    // Для панели расхода нужны только usage-поля, а не весь текст истории.
    List<ChatMessage> messages;
    try {
      messages = await _services.repository.usageMessages(chat.conversation.id);
    } catch (_) {
      messages = chat.allMessages;
    }
    if (!mounted) return;
    await showAppBottomSheet<void>(
      context: context,
      builder: (context) => UsageSheet(
        conversation: chat.conversation,
        messages: messages,
        settings: _services.settings,
      ),
    );
  }

  Future<void> _showStats() async {
    AppFeedback.selection();
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeDrawer();
    await showAppBottomSheet<void>(
      context: context,
      builder: (context) => StatsSheet(
        repository: _services.repository,
        settings: _services.settings,
      ),
    );
  }

  Future<void> _openWorkspace() async {
    AppFeedback.selection();
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeDrawer();
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const WorkspaceScreen()));
  }

  Future<void> _openSettings() async {
    AppFeedback.light();
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeDrawer();
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    if (!mounted) return;
    await _services.refreshHasKey();
    await _initStatus();
    // Пустой черновик ещё не начал диалог — подхватываем нового провайдера
    // и модель из настроек, чтобы не отправлять запрос старому провайдеру.
    _chat?.updateProviders(_services.providers);
    await _chat?.adoptProviderIfDraft(
      providerId: _services.settings.providerId,
      model: _services.settings.model,
    );
    // После настроек мог измениться список чатов (импорт, удаление).
    if (mounted) {
      await _chats.load();
      if (mounted && _chats.lastError != null) {
        _showError(_chats.lastError!);
      }
    }
  }

  Future<void> _addKey() async {
    AppFeedback.light();
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeDrawer();
    final saved = await showKeySetupDialog(
      context,
      _services,
      title: context.l10n.t('chat.addKeyTitle'),
    );
    if (!saved || !mounted) return;
    await _initStatus();
    _restartStatusTimer();
  }

  Future<void> _openUpdateFromDrawer(AppUpdate update) async {
    _scaffoldKey.currentState?.closeDrawer();
    await showUpdateDialog(
      context,
      update: update,
      service: _services.updates,
      onLater: () => _services.updateController.dismiss(update.version),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required bool showMenu,
  }) {
    final chat = _chat;
    final l10n = context.l10n;
    return AppBar(
      automaticallyImplyLeading: showMenu,
      leading: showMenu
          ? IconButton(
              tooltip: l10n.t('common.allChats'),
              icon: const Icon(Icons.menu),
              onPressed: () {
                AppFeedback.light();
                // Убираем фокус с поля ввода, чтобы клавиатура не мигала
                // при открытии шторки.
                FocusManager.instance.primaryFocus?.unfocus();
                _scaffoldKey.currentState?.openDrawer();
              },
            )
          : null,
      title: Text(
        chat?.conversation.title ?? l10n.t('app.title'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        ApiStatusIndicator(controller: _services.apiStatus),
        if (chat != null)
          ListenableBuilder(
            listenable: Listenable.merge([chat, _services.settings]),
            builder: (context, _) {
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: chat.totalTokens == 0
                    ? const SizedBox.shrink(key: ValueKey('empty-cost'))
                    : Tooltip(
                        key: const ValueKey('cost'),
                        message: l10n.t('chat.usage'),
                        child: TextButton(
                          onPressed: () => _showUsage(chat),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.62),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          // Стоимость — вспомогательная информация. При
                          // крупном системном шрифте не даём ей вытеснить
                          // заголовок и кнопки, но и не обрезаем валюту:
                          // равномерно уменьшаем всю строку.
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                formatCost(
                                  usd: chat.totalCostUsd,
                                  code: _services.settings.currency,
                                  rates: _services.settings.rates,
                                ),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              );
            },
          ),
        if (chat != null)
          IconButton(
            tooltip: l10n.t('chat.shareChat'),
            onPressed: () => _shareChat(chat),
            icon: const Icon(Icons.ios_share_outlined, size: 20),
          ),
        IconButton(
          tooltip: l10n.t('common.newChat'),
          onPressed: _newChat,
          icon: const Icon(Icons.add_comment_outlined, size: 21),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildDrawer({required bool embedded}) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _chats,
        _services.updateController,
        _services.hasKey,
      ]),
      builder: (context, _) {
        final update = _services.updateController.available;
        return ChatsDrawer(
          embedded: embedded,
          chats: _chats,
          currentId: _currentId,
          hasKey: _services.hasKey.value,
          onAddKey: _addKey,
          updateVersion: update?.version,
          onOpenUpdate: update == null
              ? null
              : () => _openUpdateFromDrawer(update),
          onSelect: (id) async {
            AppFeedback.selection();
            FocusManager.instance.primaryFocus?.unfocus();
            _scaffoldKey.currentState?.closeDrawer();
            await _open(id);
          },
          onNewChat: _newChat,
          onSettings: _openSettings,
          onStats: _showStats,
          onWorkspace: _openWorkspace,
          onRename: _rename,
          onDelete: _delete,
          onTogglePin: (conversation) => _chats.togglePin(conversation.id),
        );
      },
    );
  }

  Widget _buildBody() {
    final chat = _chat;
    // Явно поднимаем контент над клавиатурой вместо надежды на
    // Scaffold.resizeToAvoidBottomInset: на части клавиатур (SwiftKey в
    // ландшафте) этого недостаточно.
    return AnimatedPadding(
      duration: skipLayoutAnimationOnRotation
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: !_ready
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : _fatalError != null
            ? _HomeError(message: _fatalError!, onRetry: _retryBootstrap)
            : chat == null
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : ChatScreen(
                key: ValueKey(chat.conversation.id),
                controller: chat,
                services: _services,
                initialDraft: _drafts[chat.conversation.id] ?? '',
                onDraftChanged: (text) {
                  final id = chat.conversation.id;
                  if (text.isEmpty) {
                    _drafts.remove(id);
                  } else {
                    _drafts[id] = text;
                  }
                  _draftAutosave.update(id, text);
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    // Планшет: список чатов всегда под рукой, чат занимает оставшуюся
    // область. Телефон в ландшафте остаётся однопанельным — 264–320 px
    // сайдбара съели бы слишком много и без того небольшой высоты.
    if (AppBreakpoints.isTablet(size)) {
      return Scaffold(
        // Клавиатуру учитывает _buildBody: иначе внешний и внутренний
        // Scaffold применили бы inset дважды.
        resizeToAvoidBottomInset: false,
        body: Row(
          children: [
            SizedBox(
              width: AppBreakpoints.sidebarWidth(size),
              child: _buildDrawer(embedded: true),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: Theme.of(context).dividerColor,
            ),
            Expanded(
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                appBar: _buildAppBar(context, showMenu: false),
                body: _buildBody(),
              ),
            ),
          ],
        ),
      );
    }

    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hideAppBar = AppBreakpoints.hideAppBarForKeyboard(
      size,
      keyboardOpen: keyboardOpen,
    );
    return Scaffold(
      key: _scaffoldKey,
      resizeToAvoidBottomInset: false,
      onDrawerChanged: (opened) {
        // Закрытие шторки сбрасывает фильтр поиска.
        if (!opened) _chats.search('');
      },
      appBar: hideAppBar ? null : _buildAppBar(context, showMenu: true),
      drawer: _buildDrawer(embedded: false),
      // SafeArea всегда на месте: при скрытии/показе шапки поддерево
      // ChatScreen не пересоздаётся и не теряет фокус поля ввода.
      body: SafeArea(top: hideAppBar, bottom: false, child: _buildBody()),
    );
  }
}
