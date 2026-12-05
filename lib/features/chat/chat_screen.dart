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

class _ChatScreenState extends State<ChatScreen> {
  final _textController = TextEditingController();
  bool _listening = false;
  bool _micRationaleShown = false;
  String _baseText = '';

  @override
  void dispose() {
    widget.services.voice.stop();
    _textController.dispose();
    super.dispose();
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
                      onPick: controller.send,
                      thinking: controller.conversation.thinking,
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final message = messages[messages.length - 1 - index];
                        final isLast = index == 0;
                        final variants = controller.branchCount(message.id);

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
                                ? (delta) =>
                                      controller.switchBranch(current.id, delta)
                                : null,
                            onResolveTool: (call, allow) =>
                                _resolveTool(current, call, allow),
                            onShareText: (text) => SharePlus.instance.share(
                              ShareParams(text: text),
                            ),
                            onRegenerate:
                                isLast &&
                                    current.role == MessageRole.assistant &&
                                    !controller.streaming
                                ? controller.regenerate
                                : null,
                          );
                        }

                        if (message.status == MessageStatus.streaming) {
                          // Перестраивается только активный пузырь, а не
                          // весь список и исторические markdown-сообщения.
                          return ValueListenableBuilder<StreamingDraft?>(
                            key: ValueKey(message.id),
                            valueListenable: controller.liveDraft,
                            builder: (context, draft, _) {
                              final current =
                                  draft != null && draft.messageId == message.id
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
              controller: _textController,
              listening: _listening,
              onMicTap: _toggleMic,
              onSend: controller.send,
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

  final void Function(String text) onPick;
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
                  _Suggestion(text: text, onTap: () => onPick(text)),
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
