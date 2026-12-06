import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_services.dart';
import '../../app/theme.dart';
import '../../app/widgets/press_scale.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/models/models.dart';
import '../../core/tools/client_tools.dart';
import '../chat/chat_controller.dart';
import 'widgets/composer.dart';
import 'widgets/message_view.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    required this.services,
  });

  final ChatController controller;
  final AppServices services;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scroll = ScrollController();
  bool _listening = false;
  bool _micRationaleShown = false;
  String _baseText = '';

  /// Пользователь находится у нижней кромки — новые токены можно
  /// докручивать. Если он ушёл читать историю, автоскролл выключается.
  bool _follow = true;
  bool _autoScrolling = false;
  int _autoScrollGeneration = 0;
  bool _scrollScheduled = false;
  bool _initialScrollDone = false;

  @override
  void initState() {
    super.initState();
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
    _textController.dispose();
    super.dispose();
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
    final atBottom = position.maxScrollExtent - position.pixels <= 32;
    if (atBottom == _follow) return;
    setState(() => _follow = atBottom);
  }

  void _syncToBottom({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final max = position.maxScrollExtent;

    if (!_initialScrollDone) {
      if (max <= 0) return;
      _initialScrollDone = true;
      _scroll.jumpTo(max);
      return;
    }
    if (!_follow) return;
    final delta = (max - position.pixels).abs();
    if (delta < 0.5) return;

    final generation = ++_autoScrollGeneration;
    _autoScrolling = true;
    if (!animate) {
      _autoScrolling = false;
      _scroll.jumpTo(max);
      return;
    }
    _scroll
        .animateTo(
          max,
          // Большие скачки (раскрылась панель размышлений) прокручиваем
          // плавнее, чем добавление пары строк.
          duration: Duration(milliseconds: (delta / 4).clamp(140, 400).round()),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (generation != _autoScrollGeneration) return;
          _autoScrolling = false;
        });
  }

  void _scrollToBottom() {
    setState(() => _follow = true);
    if (!_scroll.hasClients) return;
    final generation = ++_autoScrollGeneration;
    _autoScrolling = true;
    _scroll
        .animateTo(
          _scroll.position.maxScrollExtent,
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
    if (_listening) {
      await widget.services.voice.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }

    if (!_micRationaleShown) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Голосовой ввод'),
          content: const Text(
            'Для голосового ввода нужен доступ к микрофону. '
            'Аудио обрабатывает системный сервис распознавания речи; '
            'на некоторых устройствах он может работать через облако.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Продолжить'),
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось распознать речь')),
        );
      },
    );

    if (!mounted) return;
    if (!started) {
      setState(() => _listening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Разрешите доступ к микрофону в настройках приложения'),
        ),
      );
      return;
    }
    _baseText = _textController.text.trim();
    setState(() => _listening = true);
  }

  Future<bool> _handleSend(String text) async {
    _follow = true;
    final accepted = await widget.controller.send(text);
    _scheduleScrollSync();
    return accepted;
  }

  Future<void> _editMessage(ChatMessage message) async {
    final controller = TextEditingController(text: message.content);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Редактировать сообщение'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            hintText: 'Текст сообщения',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Отправить'),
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
    if (callId.isEmpty) return;
    final name = call['name'] as String? ?? '';

    if (allow && name == 'read_local_file') {
      try {
        final files = await FilePicker.pickFiles();
        if (files.isEmpty) return;
        final path = files.first.path;
        if (path == null) return;
        final file = File(path);
        final length = await file.length();
        if (length > ClientTools.maxFileBytes) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Файл слишком большой для передачи модели (максимум 512 КБ).',
              ),
            ),
          );
          return;
        }
        final text = await file.readAsString();
        if (!mounted) return;
        // Отдельное подтверждение после выбора файла: текст «причины» от
        // модели не должен быть единственным основанием для отправки.
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Отправить файл в DeepSeek?'),
            content: Text(
              'Файл «${files.first.name}» (${text.length} символов) будет '
              'передан модели целиком. Выбирайте только тот файл, который '
              'готовы отправить.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Отправить'),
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось прочитать файл как текст')),
        );
      }
      return;
    }

    await widget.controller.resolveTool(message.id, callId, allow: allow);
  }

  Future<void> _showAttachSheet(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Фото из галереи'),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'gallery');
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Сделать фото'),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'camera');
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: const Text('Файл или документ'),
              subtitle: const Text(
                'PDF, Word, PowerPoint, таблицы, текст, книги',
              ),
              onTap: () {
                AppFeedback.selection();
                Navigator.pop(context, 'file');
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'Выбранный файл или фото будет загружен в DeepSeek для обработки.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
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
              fallback: 'Не удалось выбрать фото. Попробуйте ещё раз.',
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
      const imageExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp'};
      for (final file in files) {
        final path = file.path;
        if (path == null) continue;
        final extension = (file.extension ?? '').toLowerCase();
        await widget.controller.addAttachment(
          path: path,
          filename: file.name,
          isImage: imageExtensions.contains(extension),
        );
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(
              error,
              fallback: 'Не удалось выбрать файл. Попробуйте ещё раз.',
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

        return Column(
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
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final message = messages[index];
                              final isLast = index == messages.length - 1;
                              final variants = controller.branchCount(
                                message.id,
                              );

                              Widget buildMessageView(ChatMessage current) {
                                return MessageView(
                                  message: current,
                                  streaming: controller.streaming,
                                  settings: controller.settings,
                                  tts: widget.services.tts,
                                  liveToolCalls: controller.liveToolCalls,
                                  variantCount: variants,
                                  variantIndex: variants > 1
                                      ? controller.branchIndex(current.id)
                                      : 0,
                                  onSwitchVariant: variants > 1
                                      ? (delta) {
                                          setState(() => _follow = true);
                                          controller.switchBranch(
                                            current.id,
                                            delta,
                                          );
                                          _scheduleScrollSync();
                                        }
                                      : null,
                                  onEdit:
                                      current.role == MessageRole.user &&
                                          !controller.streaming
                                      ? () => _editMessage(current)
                                      : null,
                                  onResolveTool: (call, allow) =>
                                      _resolveTool(current, call, allow),
                                  onShareText: (text) => SharePlus.instance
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

                              if (message.status == MessageStatus.streaming) {
                                // Перестраивается только активный пузырь, а
                                // не весь список и исторические сообщения.
                                return ValueListenableBuilder<StreamingDraft?>(
                                  key: ValueKey(message.id),
                                  valueListenable: controller.liveDraft,
                                  builder: (context, draft, _) {
                                    final current =
                                        draft != null &&
                                            draft.messageId == message.id
                                        ? message.copyWith(
                                            content: draft.content,
                                            reasoning: draft.reasoning,
                                          )
                                        : message;
                                    return buildMessageView(current);
                                  },
                                );
                              }

                              return KeyedSubtree(
                                key: ValueKey(message.id),
                                child: buildMessageView(message),
                              );
                            },
                          ),
                        ),
                        if (!_follow && messages.isNotEmpty)
                          Positioned(
                            right: 8,
                            bottom: 6,
                            child: _ScrollToBottomButton(
                              onTap: _scrollToBottom,
                            ),
                          ),
                      ],
                    ),
            ),
            if (streamingIndex == -1 && controller.conversationError != null)
              _ErrorBanner(
                message: controller.conversationError!,
                onRetry: controller.messages.isEmpty
                    ? null
                    : () => controller.regenerate(),
              ),
            if (controller.conversation.webSearch && controller.settings.tools)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  'Веб-поиск включён: инструменты временно недоступны.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.6),
                  ),
                ),
              ),
            Composer(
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
            ),
          ],
        );
      },
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick, required this.thinking});

  final Future<bool> Function(String text) onPick;
  final bool thinking;

  static const _suggestions = [
    'Объясни квантовую запутанность простыми словами',
    'Составь план тренировок на неделю для новичка',
    'Помоги разобраться с ошибкой в коде на Dart',
    'Что важно учесть при выборе смартфона?',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkMuted
        : AppColors.lightMuted;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  colors: [Color(0xFF4D6BFE), Color(0xFF7A5CFF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Colors.white,
                size: 28,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Чем помочь?',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              thinking
                  ? 'DeepThink включён — модель сначала подумает, потом ответит'
                  : 'DeepThink выключен — быстрый ответ без размышлений',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final text in _suggestions)
                  _Suggestion(
                    text: text,
                    onTap: () {
                      onPick(text);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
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
      child: InkWell(
        onTap: () {
          AppFeedback.selection();
          onTap();
        },
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.35,
            ),
          ),
          child: Text(text, style: theme.textTheme.bodySmall),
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
    return Material(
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
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF3A2226),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF5E3036)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 16, color: Color(0xFFFF8A80)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: const Color(0xFFFFC9C4)),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFFFC9C4),
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Повторить'),
            ),
        ],
      ),
    );
  }
}
