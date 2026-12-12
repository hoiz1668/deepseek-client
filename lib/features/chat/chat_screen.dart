import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_services.dart';
import '../../app/widgets/app_bottom_sheet.dart';
import '../../app/widgets/keyhole_logo.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../app/widgets/press_scale.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/files/attachment_rules.dart';
import '../../core/models/models.dart';
import '../../core/tools/client_tools.dart';
import '../../l10n/app_strings.dart';
import '../chat/chat_controller.dart';
import 'widgets/composer.dart';
import 'widgets/message_view.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    required this.services,
    this.initialDraft = '',
    this.onDraftChanged,
  });

  final ChatController controller;
  final AppServices services;

  /// Неотправленный текст, сохранённый при предыдущем открытии этого чата.
  final String initialDraft;
  final ValueChanged<String>? onDraftChanged;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  late final TextEditingController _textController;
  final _scroll = ScrollController();
  // Composer переезжает между обычной и прокручиваемой обёрткой при
  // появлении клавиатуры. GlobalKey сохраняет FocusNode и состояние,
  // иначе поле теряло бы фокус и клавиатура закрывалась.
  final _composerKey = GlobalKey();
  bool _listening = false;
  bool _micRationaleShown = false;
  String _baseText = '';

  /// Пользователь находится у нижней кромки — новые токены можно
  /// докручивать. Если он ушёл читать историю, автоскролл выключается.
  bool _follow = true;
  bool _autoScrolling = false;
  int _autoScrollGeneration = 0;
  bool _scrollScheduled = false;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialDraft);
    _textController.addListener(_onDraftTextChanged);
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onContentChanged);
    widget.controller.liveDraft.addListener(_onContentChanged);
    _scroll.addListener(_onScroll);
    _scheduleScrollSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onContentChanged);
    widget.controller.liveDraft.removeListener(_onContentChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    widget.services.voice.stop();
    _textController.removeListener(_onDraftTextChanged);
    _textController.dispose();
    super.dispose();
  }

  void _onDraftTextChanged() {
    widget.onDraftChanged?.call(_textController.text);
  }

  @override
  void didChangeMetrics() {
    // Клавиатура меняет высоту вьюпорта: если пользователь был внизу,
    // остаёмся внизу, а не оставляем его посреди истории.
    _scheduleScrollSync();
  }

  void _onContentChanged() => _scheduleScrollSync();

  void _scheduleScrollSync() {
    if (_scrollScheduled || !mounted) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (mounted) _syncToBottom();
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients || _autoScrolling) return;
    final position = _scroll.position;
    // Список перевёрнут: 0 — это низ, последнее сообщение.
    final atBottom = position.pixels <= 32;
    if (atBottom == _follow) return;
    setState(() => _follow = atBottom);
  }

  void _syncToBottom({bool animate = true}) {
    if (!_scroll.hasClients) return;
    if (!_follow) return;
    final position = _scroll.position;
    // Перевёрнутый список: низ — это offset 0, а не maxScrollExtent.
    final delta = position.pixels.abs();
    if (delta < 0.5) return;
    // Раскрытая панель размышлений или очень длинный ответ могут дать
    // скачок на несколько экранов. Анимировать такой путь через весь
    // список дорого: Flutter строит промежуточные сообщения и парсит
    // markdown. В этом случае прыгаем сразу.
    if (delta > position.viewportDimension * 4) {
      _autoScrolling = false;
      _scroll.jumpTo(0);
      return;
    }
    // Не перезапускаем анимацию на каждом тике стрима: иначе она
    // отменяется каждые ~90 мс и список дёргается.
    if (_autoScrolling) return;

    final generation = ++_autoScrollGeneration;
    _autoScrolling = true;
    if (!animate) {
      _autoScrolling = false;
      _scroll.jumpTo(0);
      return;
    }
    _scroll
        .animateTo(
          0,
          // Большие скачки (раскрылась панель размышлений) прокручиваем
          // плавнее, чем добавление пары строк.
          duration: Duration(milliseconds: (delta / 4).clamp(140, 400).round()),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (generation != _autoScrollGeneration) return;
          _autoScrolling = false;
          if (mounted && _follow) _scheduleScrollSync();
        });
  }

  void _scrollToBottom() {
    setState(() => _follow = true);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    // Перевёрнутый список: низ — это offset 0.
    final distance = position.pixels.abs();
    // Дальний переход не анимируем: иначе Flutter проезжает через все
    // промежуточные сообщения и парсит их markdown. Короткий переход
    // оставляем плавным.
    if (distance > position.viewportDimension * 4) {
      _autoScrollGeneration++;
      _autoScrolling = false;
      _scroll.jumpTo(0);
      _scheduleScrollSync();
      return;
    }
    final generation = ++_autoScrollGeneration;
    _autoScrolling = true;
    _scroll
        .animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (generation != _autoScrollGeneration) return;
          _autoScrolling = false;
        });
  }

  bool _onScrollStart(ScrollStartNotification notification) {
    // Пользователь начал тянуть список вверх — прекращаем автоскролл.
    if (notification.dragDetails == null) return false;
    _autoScrollGeneration++;
    _autoScrolling = false;
    if (_follow) setState(() => _follow = false);
    return false;
  }

  Future<void> _toggleMic() async {
    final l10n = context.l10n;
    if (_listening) {
      await widget.services.voice.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }

    if (!_micRationaleShown) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.t('chat.voiceInput')),
          content: Text(l10n.t('chat.voiceRationale')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.t('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.t('common.continue')),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      _micRationaleShown = true;
    }

    final started = await widget.services.voice.listen(
      onResult: (text, isFinal) {
        if (!mounted) return;
        final combined = _baseText.isEmpty ? text : '$_baseText $text';
        _textController.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
        setState(() {});
        if (isFinal) setState(() => _listening = false);
      },
      onError: (error) {
        if (!mounted) return;
        setState(() => _listening = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.t('chat.voiceFailed'))));
      },
    );

    if (!mounted) return;
    if (!started) {
      setState(() => _listening = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.t('chat.micSetup'))));
      return;
    }
    _baseText = _textController.text.trim();
    setState(() => _listening = true);
  }

  Future<bool> _handleSend(String text) async {
    _follow = true;
    final accepted = await widget.controller.send(text);
    // Сообщение ушло — черновик больше не нужен, даже если экран уже
    // успели закрыть и composer не успел очистить поле.
    if (accepted) widget.onDraftChanged?.call('');
    _scheduleScrollSync();
    return accepted;
  }

  Future<void> _editMessage(ChatMessage message) async {
    final l10n = context.l10n;
    final controller = TextEditingController(text: message.content);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('chat.editMessage')),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            hintText: l10n.t('chat.messageText'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l10n.t('chat.sendEdited')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    _follow = true;
    await widget.controller.editMessage(message.id, result);
    _scheduleScrollSync();
  }

  Future<void> _resolveTool(
    ChatMessage message,
    Map<String, dynamic> call,
    bool allow,
  ) async {
    final callId = call['id'] as String? ?? '';
    final name = call['name'] as String? ?? '';
    if (callId.isEmpty) return;

    if (allow && name == 'read_local_file') {
      final l10n = context.l10n;
      try {
        final files = await FilePicker.pickFiles();
        if (files.isEmpty) return;
        final path = files.first.path;
        if (path == null) return;
        final file = File(path);
        final length = await file.length();
        if (length > ClientTools.maxFileBytes) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.t('chat.fileTooBig'))));
          return;
        }
        final text = await file.readAsString();
        if (!mounted) return;
        // Отдельное подтверждение после выбора файла: текст «причины» от
        // модели не должен быть единственным основанием для отправки.
        final truncated = text.length > ClientTools.maxFileChars
            ? l10n.t('chat.fileTruncated')
            : '';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l10n.t('chat.sendFileTitle')),
            content: Text(
              l10n.t('chat.sendFileBody', {
                'name': files.first.name,
                'chars': text.length,
                'truncated': truncated,
              }),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.t('common.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.t('common.send')),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        await widget.controller.resolveTool(
          message.id,
          callId,
          fileContent: text,
          fileName: files.first.name,
        );
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.t('chat.readFileFailed'))));
      }
      return;
    }

    await widget.controller.resolveTool(message.id, callId, allow: allow);
  }

  Future<void> _showAttachSheet(BuildContext context) async {
    final l10n = context.l10n;
    final choice = await showAppBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l10n.t('chat.photoGallery')),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'gallery');
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l10n.t('chat.takePhoto')),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'camera');
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: Text(l10n.t('chat.attachment')),
              subtitle: Text(l10n.t('chat.attachmentTypes')),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'file');
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                l10n.t('chat.attachmentNotice'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;

    switch (choice) {
      case 'gallery':
        await _pickImage(context, fromCamera: false);
      case 'camera':
        await _pickImage(context, fromCamera: true);
      case 'file':
        await _pickFile(context);
    }
  }

  Future<void> _pickImage(
    BuildContext context, {
    required bool fromCamera,
  }) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 2048,
      );
      if (file == null) return;
      await widget.controller.addAttachment(
        path: file.path,
        filename: file.name,
        mime: file.mimeType,
        isImage: true,
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(
              error,
              fallback: context.l10n.t('chat.pickPhotoFailed'),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _pickFile(BuildContext context) async {
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      for (final file in files) {
        final path = file.path;
        if (path == null) continue;
        await widget.controller.addAttachment(
          path: path,
          filename: file.name,
          isImage: AttachmentRules.isImage(file.name),
        );
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(
              error,
              fallback: context.l10n.t('chat.pickFileFailed'),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller,
        controller.settings,
        widget.services.tts,
      ]),
      builder: (context, _) {
        if (controller.loading) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }

        final messages = controller.messages;
        final streamingIndex = messages.lastIndexWhere(
          (m) => m.status == MessageStatus.streaming,
        );
        final horizontalPadding = AppBreakpoints.horizontalPadding(
          MediaQuery.sizeOf(context),
        );

        // В ландшафте с очень высокой клавиатурой у composer остаётся
        // пара десятков dp. Сжимаем его и разрешаем прокрутку, чтобы
        // кнопка отправки не уезжала под клавиатуру.
        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 320;
            // На планшете лента и composer не растягиваются на всю ширину:
            // максимальная длина строки остаётся комфортной для чтения.
            return ReadableWidth(
              maxWidth: AppBreakpoints.chatMaxWidth,
              child: Column(
                children: [
                  Expanded(
                    child: messages.isEmpty
                        ? _Welcome(
                            onPick: _handleSend,
                            thinking: controller.conversation.thinking,
                          )
                        : Stack(
                            children: [
                              NotificationListener<ScrollStartNotification>(
                                onNotification: _onScrollStart,
                                child: ListView.builder(
                                  controller: _scroll,
                                  // Чат перевёрнут: новые сообщения внизу,
                                  // offset 0 — это низ. При подгрузке старых
                                  // сообщений они добавляются сверху, а offset
                                  // не меняется: видимое сообщение остаётся на
                                  // месте без ручной коррекции.
                                  reverse: true,
                                  padding: EdgeInsets.fromLTRB(
                                    horizontalPadding,
                                    12,
                                    horizontalPadding,
                                    8,
                                  ),
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  // После вставки старых сообщений индексы
                                  // сдвигаются. Без этого callback Flutter
                                  // считает ключи изменившимися и заново
                                  // строит видимые элементы.
                                  findChildIndexCallback: (key) {
                                    if (key is! ValueKey<String>) return null;
                                    final chronological = controller
                                        .indexOfMessage(key.value);
                                    if (chronological < 0) return null;
                                    return messages.length - 1 - chronological;
                                  },
                                  itemCount:
                                      messages.length +
                                      (controller.hasOlderMessages ? 1 : 0),
                                  itemBuilder: (context, index) {
                                    // В перевёрнутом списке последний элемент
                                    // визуально находится сверху.
                                    if (controller.hasOlderMessages &&
                                        index == messages.length) {
                                      return _LoadOlderTile(
                                        loading: controller.loadingOlder,
                                        onTap: controller.loadOlder,
                                      );
                                    }
                                    final messageIndex =
                                        messages.length - 1 - index;
                                    final message = messages[messageIndex];
                                    final isLast =
                                        messageIndex == messages.length - 1;
                                    final variants = controller.branchCount(
                                      message.id,
                                    );

                                    Widget buildMessageView(
                                      ChatMessage current,
                                    ) {
                                      return MessageView(
                                        message: current,
                                        streaming: controller.streaming,
                                        settings: controller.settings,
                                        tts: widget.services.tts,
                                        workspace: widget.services.workspace,
                                        resolvingToolId:
                                            controller.resolvingToolId,
                                        liveToolCalls: controller.liveToolCalls,
                                        variantCount: variants,
                                        variantIndex: variants > 1
                                            ? controller.branchIndex(current.id)
                                            : 0,
                                        onSwitchVariant: variants > 1
                                            ? (delta) {
                                                // Не трогаем позицию списка: смена
                                                // ветки не должна уводить чат в конец.
                                                controller.switchBranch(
                                                  current.id,
                                                  delta,
                                                );
                                              }
                                            : null,
                                        onEdit:
                                            current.role == MessageRole.user &&
                                                !controller.streaming
                                            ? () => _editMessage(current)
                                            : null,
                                        onResolveTool: (call, allow) =>
                                            _resolveTool(current, call, allow),
                                        onShareText: (text) => SharePlus
                                            .instance
                                            .share(ShareParams(text: text)),
                                        onRegenerate:
                                            isLast &&
                                                current.role ==
                                                    MessageRole.assistant &&
                                                !controller.streaming
                                            ? () {
                                                setState(() => _follow = true);
                                                controller.regenerate();
                                                _scheduleScrollSync();
                                              }
                                            : null,
                                      );
                                    }

                                    if (message.status ==
                                        MessageStatus.streaming) {
                                      // Перестраивается только активный пузырь, а
                                      // не весь список и исторические сообщения.
                                      return RepaintBoundary(
                                        key: ValueKey(message.id),
                                        child:
                                            ValueListenableBuilder<
                                              StreamingDraft?
                                            >(
                                              valueListenable:
                                                  controller.liveDraft,
                                              builder: (context, draft, _) {
                                                final current =
                                                    draft != null &&
                                                        draft.messageId ==
                                                            message.id
                                                    ? message.copyWith(
                                                        content: draft.content,
                                                        reasoning:
                                                            draft.reasoning,
                                                      )
                                                    : message;
                                                return buildMessageView(
                                                  current,
                                                );
                                              },
                                            ),
                                      );
                                    }

                                    return RepaintBoundary(
                                      key: ValueKey(message.id),
                                      child: buildMessageView(message),
                                    );
                                  },
                                ),
                              ),
                              Positioned(
                                right: 8,
                                bottom: 6,
                                child: IgnorePointer(
                                  ignoring: _follow || messages.isEmpty,
                                  child: AnimatedOpacity(
                                    opacity: _follow || messages.isEmpty
                                        ? 0
                                        : 1,
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOutCubic,
                                    child: _ScrollToBottomButton(
                                      onTap: _scrollToBottom,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child:
                        streamingIndex == -1 &&
                            controller.conversationError != null
                        ? _ErrorBanner(
                            message: controller.conversationError!,
                            onRetry: controller.retryAction == ChatRetry.none
                                ? null
                                : () => controller.retry(),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  Builder(
                    builder: (context) {
                      final composer = Composer(
                        key: _composerKey,
                        thinking: controller.conversation.thinking,
                        model: controller.conversation.model,
                        effort: controller.conversation.effort,
                        webSearch: controller.conversation.webSearch,
                        streaming: controller.streaming,
                        uploading: controller.uploading,
                        attachments: controller.pendingAttachments,
                        uploads: controller.pendingUploads,
                        controller: _textController,
                        listening: _listening,
                        onMicTap: _toggleMic,
                        onSend: _handleSend,
                        onStop: controller.stop,
                        onThinkingChanged: controller.setThinking,
                        onModelChanged: controller.setModel,
                        onEffortChanged: controller.setEffort,
                        onWebSearchChanged: controller.setWebSearch,
                        onPickAttachment: () => _showAttachSheet(context),
                        onRemoveAttachment: controller.removeAttachment,
                        compact: compact,
                      );
                      if (!compact) return composer;
                      // Если клавиатура оставила совсем мало места, composer
                      // можно прокрутить, но кнопка отправки не пропадает.
                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight,
                        ),
                        child: SingleChildScrollView(
                          reverse: true,
                          child: composer,
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _LoadOlderTile extends StatelessWidget {
  const _LoadOlderTile({required this.loading, required this.onTap});

  final bool loading;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton.icon(
                onPressed: () => onTap(),
                icon: const Icon(Icons.expand_less, size: 18),
                label: Text(context.l10n.t('chat.loadEarlier')),
              ),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick, required this.thinking});

  final Future<bool> Function(String text) onPick;
  final bool thinking;

  static const _suggestions = [
    'chat.suggestion1',
    'chat.suggestion2',
    'chat.suggestion3',
    'chat.suggestion4',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    final size = MediaQuery.sizeOf(context);
    final horizontal = AppBreakpoints.isExpanded(size) ? 32.0 : 24.0;
    // При открытой клавиатуре центрировать высокий блок некуда: нижние
    // подсказки оказались бы под composer. Прижимаем контент к верху.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    // ConstrainedBox внутри вертикального ScrollView получает ширину
    // вьюпорта, поэтому без Center он не центрируется на планшете.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SizedBox(
              width: double.infinity,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight > 32
                      ? constraints.maxHeight - 32
                      : 0,
                ),
                child: Column(
                  mainAxisAlignment: keyboardOpen
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 8),
                    const KeyholeLogo(size: 56),
                    const SizedBox(height: 18),
                    Text(
                      l10n.t('chat.welcomeTitle'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.t(thinking ? 'chat.thinkingOn' : 'chat.thinkingOff'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final key in _suggestions)
                          _Suggestion(
                            text: l10n.t(key),
                            onTap: () {
                              onPick(l10n.t(key));
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PressScale(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.dividerColor),
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.35,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () {
              AppFeedback.selection();
              onTap();
            },
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(text, style: theme.textTheme.bodySmall),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  const _ScrollToBottomButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: context.l10n.t('chat.scrollToBottom'),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        shape: CircleBorder(side: BorderSide(color: theme.dividerColor)),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            AppFeedback.light();
            onTap();
          },
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: Icon(Icons.arrow_downward_rounded, size: 20),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 16, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onErrorContainer,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(context.l10n.t('common.retry')),
            ),
        ],
      ),
    );
  }
}
