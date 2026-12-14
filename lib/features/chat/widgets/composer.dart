import 'dart:io';

import 'package:flutter/material.dart';

import '../../../app/widgets/adaptive_layout.dart';
import '../../../app/widgets/rotation_instant.dart';
import '../../../app/widgets/press_scale.dart';
import '../../../core/feedback/app_feedback.dart';
import '../../../core/models/models.dart';
import '../../../core/text/input_text.dart';
import '../../../l10n/app_strings.dart';
import '../chat_controller.dart';

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.thinking,
    required this.model,
    required this.effort,
    required this.webSearch,
    required this.streaming,
    required this.uploading,
    required this.attachments,
    required this.uploads,
    required this.onSend,
    required this.onStop,
    required this.onThinkingChanged,
    required this.onModelChanged,
    required this.onEffortChanged,
    required this.onWebSearchChanged,
    required this.onPickAttachment,
    required this.onRemoveAttachment,
    required this.controller,
    required this.listening,
    required this.onMicTap,
    this.compact = false,
    this.thinkingSupported = true,
    this.webSearchSupported = true,
    this.attachmentsSupported = true,
    this.toolsEnabled = true,
  });

  final bool thinking;
  final String model;
  final String effort;
  final bool webSearch;
  final bool thinkingSupported;
  final bool webSearchSupported;
  final bool attachmentsSupported;

  /// Включены ли инструменты в настройках. Нужно для подсказки о том, что
  /// веб-поиск временно отключает Workspace и файлы.
  final bool toolsEnabled;
  final bool streaming;
  final bool uploading;
  final List<Attachment> attachments;
  final List<PendingUpload> uploads;
  final Future<bool> Function(String text) onSend;
  final VoidCallback onStop;
  final ValueChanged<bool> onThinkingChanged;
  final ValueChanged<String> onModelChanged;
  final ValueChanged<String> onEffortChanged;
  final ValueChanged<bool> onWebSearchChanged;
  final VoidCallback onPickAttachment;
  final ValueChanged<Attachment> onRemoveAttachment;
  final TextEditingController controller;
  final bool listening;
  final VoidCallback onMicTap;

  /// Ландшафт телефона с открытой клавиатурой: места мало, поэтому
  /// уменьшаем отступы и ограничиваем высоту поля.
  final bool compact;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer>
    with SkipLayoutAnimationOnRotation {
  final _focus = FocusNode();
  final _thinkingKey = GlobalKey();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final original = widget.controller.text;
    final text = stripInvisibleFormatting(original).trim();
    if ((text.isEmpty && widget.attachments.isEmpty) ||
        widget.streaming ||
        widget.uploading) {
      return;
    }
    AppFeedback.send();
    final accepted = await widget.onSend(text);
    if (!mounted || !accepted) return;
    // Не стираем текст, если пользователь успел начать печатать новое
    // сообщение, пока шла подготовка предыдущего.
    if (widget.controller.text != original) return;
    widget.controller.clear();
    setState(() {});
  }

  String get _modelLabel => switch (widget.model) {
    'deepseek-v4-pro' => 'Pro',
    _ => 'Flash',
  };

  Future<void> _showEffortMenu() async {
    final l10n = context.l10n;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final anchorContext = _thinkingKey.currentContext;
    var rect = Rect.fromCenter(
      center: overlay.size.center(Offset.zero),
      width: 1,
      height: 1,
    );
    if (anchorContext != null) {
      final box = anchorContext.findRenderObject() as RenderBox?;
      if (box != null) {
        final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
        rect = topLeft & box.size;
      }
    }
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: 'low', child: Text(l10n.t('chat.effortLow'))),
        PopupMenuItem(value: 'high', child: Text(l10n.t('chat.effortHigh'))),
        PopupMenuItem(value: 'max', child: Text(l10n.t('chat.effortMax'))),
      ],
    );
    if (selected != null) {
      AppFeedback.selection();
      widget.onEffortChanged(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    final size = MediaQuery.sizeOf(context);
    final expanded = AppBreakpoints.isExpanded(size);
    // В горизонтальной ориентации телефона шестистрочное поле съедает
    // почти весь экран при открытой клавиатуре.
    final maxLines = widget.compact
        ? 2
        : size.height < 520
        ? 3
        : 6;

    final hasAttachments =
        widget.attachments.isNotEmpty ||
        widget.uploads.isNotEmpty ||
        widget.uploading;
    final isDark = theme.brightness == Brightness.dark;
    final glassTop = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: isDark ? 0.82 : 0.9,
    );
    final glassBottom = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: isDark ? 0.58 : 0.68,
    );

    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    // В портрете при крупном шрифте показываем все переключатели
    // несколькими строками. В ландшафте места мало, поэтому оставляем
    // горизонтальную прокрутку.
    final wrapTools = largeText && size.height >= 520;

    final tools = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (widget.thinkingSupported)
          _Pill(
            key: _thinkingKey,
            icon: Icons.psychology_outlined,
            label: 'DeepThink',
            selected: widget.thinking,
            onTap: () {
              AppFeedback.selection();
              widget.onThinkingChanged(!widget.thinking);
            },
            onLongPress: widget.thinking
                ? () {
                    AppFeedback.medium();
                    _showEffortMenu();
                  }
                : null,
          ),
        if (widget.webSearchSupported)
          _Pill(
            icon: Icons.travel_explore,
            label: l10n.t('chat.toolPanel'),
            selected: widget.webSearch,
            onTap: () {
              AppFeedback.selection();
              widget.onWebSearchChanged(!widget.webSearch);
            },
          ),
        _ModelPill(
          label: _modelLabel,
          onSelected: (value) {
            AppFeedback.selection();
            widget.onModelChanged(value);
          },
        ),
      ],
    );

    final micButton = IconButton(
      tooltip: l10n.t(
        widget.listening ? 'chat.stopRecording' : 'chat.voiceInput',
      ),
      onPressed: () {
        AppFeedback.light();
        widget.onMicTap();
      },
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 40),
      icon: Icon(
        widget.listening ? Icons.mic : Icons.mic_none_rounded,
        size: 20,
        color: widget.listening ? theme.colorScheme.error : muted,
      ),
      visualDensity: VisualDensity.compact,
    );
    final attachButton = widget.attachmentsSupported
        ? IconButton(
            tooltip: l10n.t('chat.attach'),
            onPressed: widget.streaming
                ? null
                : () {
                    AppFeedback.light();
                    widget.onPickAttachment();
                  },
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 40),
            icon: const Icon(Icons.attach_file_rounded, size: 20),
            color: muted,
            visualDensity: VisualDensity.compact,
          )
        : const SizedBox(width: 4);
    final sendButton = ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        return _SendButton(
          streaming: widget.streaming,
          enabled:
              !widget.uploading &&
              (!isBlankText(value.text) || widget.attachments.isNotEmpty),
          onSend: _send,
          onStop: widget.onStop,
        );
      },
    );

    return AnimatedContainer(
      duration: skipLayoutAnimationOnRotation
          ? Duration.zero
          : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      margin: EdgeInsets.fromLTRB(
        expanded ? 20 : 12,
        widget.compact ? 2 : 4,
        expanded ? 20 : 12,
        widget.compact ? 4 : 10,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [glassTop, glassBottom],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.07 : 0.65),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.07),
            blurRadius: 20,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        children: [
          AnimatedSize(
            duration: skipLayoutAnimationOnRotation
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: hasAttachments
                ? SizedBox(
                    height: 76,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                      children: [
                        for (final attachment in widget.attachments)
                          _AttachmentChip(
                            attachment: attachment,
                            onRemove: () =>
                                widget.onRemoveAttachment(attachment),
                          ),
                        for (final upload in widget.uploads)
                          _UploadingChip(upload: upload),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          // Подсказка не зависит от выбранной модели: иначе переключение
          // Flash/Pro добавляло строку и сдвигало всю нижнюю панель.
          if (!widget.compact && widget.attachments.any((a) => a.isImage))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text(
                l10n.t('chat.imageUsesFlash'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            )
          else if (!widget.compact &&
              widget.webSearchSupported &&
              widget.webSearch &&
              widget.model != 'deepseek-flash')
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text(
                l10n.t('chat.searchUsesFlash'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          if (!widget.compact &&
              widget.toolsEnabled &&
              widget.webSearchSupported &&
              widget.webSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.t('chat.webSearchToolsUnavailable'),
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      AppFeedback.selection();
                      widget.onWebSearchChanged(false);
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(l10n.t('chat.webSearchToolsDisable')),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, widget.compact ? 4 : 10, 14, 0),
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              minLines: 1,
              maxLines: maxLines,
              textCapitalization: TextCapitalization.sentences,
              keyboardType: TextInputType.multiline,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15.5),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                hintText: l10n.t('chat.askHint'),
                hintStyle: TextStyle(color: muted, fontSize: 15),
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              4,
              widget.compact ? 2 : 6,
              8,
              widget.compact ? 4 : 8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wrapTools)
                  // Отдельная строка на всю ширину: даже «Веб-поиск»
                  // при шрифте 200% переносится целиком, а не обрезается.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                    child: Align(alignment: Alignment.centerLeft, child: tools),
                  ),
                Row(
                  children: [
                    micButton,
                    attachButton,
                    if (wrapTools)
                      const Spacer()
                    else
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          // Ряд пилюль не прокручивается: он всегда целиком
                          // в пределах ширины. Если не влезает, FittedBox
                          // равномерно уменьшает его — ничего не обрезается
                          // и не уезжает вбок.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: tools,
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    sendButton,
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentChip extends StatelessWidget {
  const _AttachmentChip({required this.attachment, required this.onRemove});

  final Attachment attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = attachment.localPath;
    final isImage = attachment.isImage && path != null && path.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.dividerColor),
              color: theme.colorScheme.surface,
            ),
            clipBehavior: Clip.antiAlias,
            child: isImage
                ? Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    cacheWidth: 124,
                    cacheHeight: 124,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined, size: 18),
                  )
                : Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.description_outlined, size: 18),
                        const SizedBox(height: 4),
                        // Flexible, иначе при шрифте 200% подпись распирает
                        // фиксированный чип и RenderFlex переполняется.
                        Flexible(
                          child: Text(
                            attachment.filename,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 8.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: Semantics(
              button: true,
              label: context.l10n.t('chat.removeAttachment'),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () {
                    AppFeedback.selection();
                    onRemove();
                  },
                  customBorder: const CircleBorder(),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: const Icon(Icons.close, size: 12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UploadingChip extends StatelessWidget {
  const _UploadingChip({required this.upload});

  final PendingUpload upload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasPreview = upload.isImage && upload.path.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox(
        width: 62,
        height: 62,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.dividerColor),
                  color: theme.colorScheme.surface,
                ),
                child: hasPreview
                    ? Image.file(
                        File(upload.path),
                        fit: BoxFit.cover,
                        cacheWidth: 124,
                        cacheHeight: 124,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined, size: 18),
                      )
                    : const Padding(
                        padding: EdgeInsets.all(6),
                        child: Center(
                          child: Icon(Icons.description_outlined, size: 16),
                        ),
                      ),
              ),
              Container(color: Colors.black.withValues(alpha: 0.3)),
              Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ),
              Positioned(
                left: 5,
                right: 5,
                bottom: 4,
                child: Text(
                  upload.filename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 8, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      toggled: selected,
      label: label,
      child: PressScale(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          // Не перехватываем фокус у поля ввода: иначе на части устройств
          // нажатие на DeepThink/веб-поиск закрывало клавиатуру.
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: isDark ? 0.18 : 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.5)
                    : theme.dividerColor,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: selected ? accent : muted),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: selected ? accent : muted,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelPill extends StatelessWidget {
  const _ModelPill({required this.label, required this.onSelected});

  final String label;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: muted,
      fontWeight: FontWeight.w500,
      fontSize: 12,
    );

    return PopupMenuButton<String>(
      onSelected: onSelected,
      tooltip: l10n.t('common.model'),
      position: PopupMenuPosition.over,
      // Не забираем фокус у поля ввода: иначе клавиатура закрывается и вся
      // нижняя панель прыгает вниз при открытии выбора модели.
      requestFocus: false,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'deepseek-flash',
          child: Text(l10n.t('settings.modelFlash')),
        ),
        PopupMenuItem(
          value: 'deepseek-v4-pro',
          child: Text(l10n.t('settings.modelPro')),
        ),
      ],
      child: PressScale(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.memory, size: 15, color: muted),
              const SizedBox(width: 5),
              // Ширина подписи фиксируется по самому длинному варианту
              // («Flash»). Иначе при переключении Flash/Pro пилюля меняет
              // размер, и вместе с ней смещаются соседние элементы и весь
              // ряд — это и было «поехавшее» поведение.
              Stack(
                alignment: Alignment.center,
                children: [
                  Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Text('Flash', style: labelStyle),
                  ),
                  Text(label, style: labelStyle, maxLines: 1, softWrap: false),
                ],
              ),
              Icon(Icons.expand_more, size: 14, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.streaming,
    required this.enabled,
    required this.onSend,
    required this.onStop,
  });

  final bool streaming;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final onAccent = theme.colorScheme.onPrimary;
    final muted = theme.colorScheme.onSurfaceVariant;
    if (streaming) {
      return SizedBox(
        width: 40,
        height: 40,
        child: Semantics(
          button: true,
          label: context.l10n.t('chat.stop'),
          child: PressScale(
            pressedScale: 0.9,
            child: Material(
              color: accent.withValues(alpha: 0.15),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  AppFeedback.medium();
                  onStop();
                },
                child: Icon(Icons.stop_rounded, color: accent, size: 22),
              ),
            ),
          ),
        ),
      );
    }

    final active = enabled;
    return SizedBox(
      width: 40,
      height: 40,
      child: Semantics(
        button: true,
        enabled: active,
        label: context.l10n.t('common.send'),
        child: PressScale(
          pressedScale: 0.9,
          enabled: active,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: active ? accent : accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              boxShadow: [
                if (active)
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: active ? onSend : null,
                child: Icon(
                  Icons.arrow_upward_rounded,
                  color: active ? onAccent : muted.withValues(alpha: 0.45),
                  size: 21,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
