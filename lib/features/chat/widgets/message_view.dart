import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../../app/widgets/app_bottom_sheet.dart';
import '../../../core/billing/billing.dart';
import '../../../core/feedback/app_feedback.dart';
import '../../../core/network/safe_link_launcher.dart';
import '../../../core/storage/settings_controller.dart';
import '../../../core/voice/tts_service.dart';
import '../../../core/workspace/workspace_service.dart';
import '../../../core/models/models.dart';
import '../../../l10n/app_strings.dart';
import 'image_gallery.dart';
import 'math_markdown.dart';
import 'thinking_panel.dart';
import 'tool_calls_panel.dart';
import 'tool_request_card.dart';

class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.message,
    required this.streaming,
    required this.settings,
    required this.tts,
    this.liveToolCalls = const [],
    this.onRegenerate,
    this.variantCount = 1,
    this.variantIndex = 0,
    this.onSwitchVariant,
    this.onResolveTool,
    this.onShareText,
    this.onEdit,
    this.workspace,
    this.resolvingToolId,
  });

  final ChatMessage message;
  final String? resolvingToolId;
  final bool streaming;
  final SettingsController settings;
  final TtsService tts;
  final WorkspaceService? workspace;
  final List<Map<String, dynamic>> liveToolCalls;
  final VoidCallback? onRegenerate;
  final int variantCount;
  final int variantIndex;
  final void Function(int delta)? onSwitchVariant;
  final void Function(
    Map<String, dynamic> call,
    bool allow, {
    String? approvedContent,
  })?
  onResolveTool;
  final void Function(String text)? onShareText;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    if (message.role == MessageRole.user) {
      return _UserBubble(
        message: message,
        variantCount: variantCount,
        variantIndex: variantIndex,
        onSwitchVariant: onSwitchVariant,
        onEdit: onEdit,
      );
    }
    return _AssistantMessage(
      message: message,
      streaming: streaming,
      settings: settings,
      tts: tts,
      liveToolCalls: liveToolCalls,
      onRegenerate: onRegenerate,
      variantCount: variantCount,
      variantIndex: variantIndex,
      onSwitchVariant: onSwitchVariant,
      onResolveTool: onResolveTool,
      onShareText: onShareText,
      workspace: workspace,
      resolvingToolId: resolvingToolId,
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({
    required this.message,
    this.variantCount = 1,
    this.variantIndex = 0,
    this.onSwitchVariant,
    this.onEdit,
  });

  final ChatMessage message;
  final int variantCount;
  final int variantIndex;
  final void Function(int delta)? onSwitchVariant;
  final VoidCallback? onEdit;

  bool get _hasText => message.content.trim().isNotEmpty;

  Future<void> _showActions(BuildContext context) async {
    final l10n = context.l10n;
    final action = await showAppBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onEdit != null)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(l10n.t('common.edit')),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
            if (_hasText)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(l10n.t('common.copy')),
                onTap: () => Navigator.pop(context, 'copy'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (action == 'edit') {
      AppFeedback.selection();
      onEdit?.call();
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.content));
      AppFeedback.light();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.t('common.copied'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final images = message.attachments.where((a) => a.isImage).toList();
    // Пути всех картинок сообщения — для листания в полноэкранном просмотре.
    final galleryPaths = [
      for (final image in images)
        if ((image.localPath ?? '').isNotEmpty) image.localPath!,
    ];
    final files = message.attachments.where((a) => !a.isImage).toList();
    final hasText = _hasText;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: onEdit == null && !hasText
                ? null
                : () {
                    AppFeedback.selection();
                    _showActions(context);
                  },
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.84,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (images.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: hasText || files.isNotEmpty ? 8 : 0,
                        ),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final image in images.take(4))
                              _ImageThumb(image: image, paths: galleryPaths),
                          ],
                        ),
                      ),
                    for (final file in files)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _FileChip(attachment: file),
                      ),
                    if (hasText)
                      SelectableText(
                        message.content,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (variantCount > 1)
            _VariantSwitcher(
              index: variantIndex,
              count: variantCount,
              color: theme.colorScheme.onSurfaceVariant,
              onSwitch: onSwitchVariant,
            ),
          if (onEdit != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasText)
                  _IconAction(
                    icon: Icons.copy_rounded,
                    tooltip: context.l10n.t('common.copy'),
                    color: theme.colorScheme.onSurfaceVariant,
                    onTap: () async {
                      await Clipboard.setData(
                        ClipboardData(text: message.content),
                      );
                      AppFeedback.light();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.l10n.t('common.copied')),
                        ),
                      );
                    },
                  ),
                _IconAction(
                  icon: Icons.edit_outlined,
                  tooltip: context.l10n.t('common.edit'),
                  color: theme.colorScheme.onSurfaceVariant,
                  onTap: () {
                    AppFeedback.selection();
                    onEdit!();
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ImageThumb extends StatelessWidget {
  const _ImageThumb({required this.image, required this.paths});

  final Attachment image;
  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    final path = image.localPath;
    if (path == null || path.isEmpty) {
      return _FileChip(attachment: image);
    }
    final index = paths.indexOf(path);
    return Semantics(
      image: true,
      label: image.filename,
      button: index >= 0,
      child: GestureDetector(
        onTap: index < 0
            ? null
            : () =>
                  showImageGallery(context, paths: paths, initialIndex: index),
        child: SizedBox(
          width: 140,
          height: 140,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: 280,
              cacheHeight: 280,
              errorBuilder: (_, __, ___) => _FileChip(attachment: image),
            ),
          ),
        ),
      ),
    );
  }
}

class _FileChip extends StatelessWidget {
  const _FileChip({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.description_outlined, size: 14, color: muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              attachment.filename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({
    required this.message,
    required this.streaming,
    required this.settings,
    required this.tts,
    required this.liveToolCalls,
    this.onRegenerate,
    this.variantCount = 1,
    this.variantIndex = 0,
    this.onSwitchVariant,
    this.onResolveTool,
    this.onShareText,
    this.workspace,
    this.resolvingToolId,
  });

  final ChatMessage message;
  final String? resolvingToolId;
  final bool streaming;
  final SettingsController settings;
  final TtsService tts;
  final List<Map<String, dynamic>> liveToolCalls;
  final VoidCallback? onRegenerate;
  final int variantCount;
  final int variantIndex;
  final void Function(int delta)? onSwitchVariant;
  final void Function(
    Map<String, dynamic> call,
    bool allow, {
    String? approvedContent,
  })?
  onResolveTool;
  final void Function(String text)? onShareText;
  final WorkspaceService? workspace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final hasContent = message.content.trim().isNotEmpty;
    final isStreamingThis =
        streaming && message.status == MessageStatus.streaming;

    final storedCalls = message.toolCalls;
    final calls = isStreamingThis && liveToolCalls.isNotEmpty
        ? liveToolCalls
        : storedCalls;
    // «Ищу в интернете…» — только когда реально пришёл шаг серверного
    // инструмента. Иначе при обычном DeepThink показываем «Думаю…».
    final showLive = isStreamingThis && liveToolCalls.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.hasReasoning)
            ThinkingPanel(
              text: message.reasoning,
              streaming: isStreamingThis && !hasContent,
            ),
          if (calls.isNotEmpty) ToolCallsPanel(calls: calls, live: showLive),
          if (message.functionCalls.isNotEmpty && onResolveTool != null)
            ToolRequestCard(
              message: message,
              onResolve: (call, allow, {approvedContent}) =>
                  onResolveTool!(call, allow, approvedContent: approvedContent),
              onShare: onShareText,
              workspace: workspace,
              resolvingCallId: resolvingToolId,
              autonomousAgent: settings.secretMode,
              autonomousCodeRun: settings.autonomousCodeRun,
              allowWorkspacePackages: settings.allowWorkspacePackages,
            ),
          if (message.status == MessageStatus.error)
            _ErrorBlock(message: message, onRegenerate: onRegenerate)
          else if (hasContent)
            AssistantMarkdown(
              text: message.content,
              citations: message.citations,
              streaming: isStreamingThis,
            )
          else if (isStreamingThis)
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                ),
                const SizedBox(width: 10),
                Text(
                  context.l10n.t(
                    showLive
                        ? 'chat.searching'
                        : message.hasReasoning
                        ? 'chat.preparing'
                        : 'chat.thinking',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            )
          else if (message.status == MessageStatus.cancelled)
            Text(
              context.l10n.t('chat.stopped'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          if (message.status != MessageStatus.error &&
              message.error != null &&
              message.error!.trim().isNotEmpty)
            _WarningBlock(message: message.error!),
          if (message.citations.isNotEmpty)
            _Sources(citations: message.citations),
          if (variantCount > 1 && !isStreamingThis)
            _VariantSwitcher(
              index: variantIndex,
              count: variantCount,
              onSwitch: onSwitchVariant,
              color: muted,
            ),
          if (!isStreamingThis && message.status != MessageStatus.error)
            _Actions(
              messageId: message.id,
              content: message.content,
              usage: message.usage,
              settings: settings,
              tts: tts,
              onRegenerate: onRegenerate,
            ),
        ],
      ),
    );
  }
}

class _VariantSwitcher extends StatelessWidget {
  const _VariantSwitcher({
    required this.index,
    required this.count,
    required this.color,
    this.onSwitch,
  });

  final int index;
  final int count;
  final Color color;
  final void Function(int delta)? onSwitch;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ArrowButton(
            icon: Icons.chevron_left,
            color: color,
            onTap: onSwitch == null ? null : () => onSwitch!(-1),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '${index + 1}/$count',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color, fontSize: 11.5),
            ),
          ),
          _ArrowButton(
            icon: Icons.chevron_right,
            color: color,
            onTap: onSwitch == null ? null : () => onSwitch!(1),
          ),
        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.icon, required this.color, this.onTap});

  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = icon == Icons.chevron_left
        ? context.l10n.t('chat.previousBranch')
        : context.l10n.t('chat.nextBranch');
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                AppFeedback.selection();
                onTap!();
              },
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}

/// Текст, который останется видимым после markdown-рендера. Нужен только
/// как дешёвая проверка «рендерер не съел всё целиком».
String _visibleMarkdownText(String markdown) {
  // Не вырезаем блоки кода: они отлично рендерятся и должны считаться
  // видимым содержимым. Нас интересует только случай, когда после
  // удаления HTML-тегов и markdown-пунктуации не остаётся ничего.
  var text = markdown.replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), ' ');
  text = text.replaceAll(RegExp(r'[#>*_~`\-+|]'), ' ');
  return text.trim();
}

class AssistantMarkdown extends StatefulWidget {
  const AssistantMarkdown({
    super.key,
    required this.text,
    required this.citations,
    required this.streaming,
  });

  final String text;
  final List<Citation> citations;
  final bool streaming;

  @override
  State<AssistantMarkdown> createState() => _AssistantMarkdownState();
}

/// Небольшой LRU-кэш отрисованного markdown.
///
/// ListView уничтожает ушедшие из вида элементы, и при возврате markdown
/// парсился бы заново. Кэш живёт между элементами, поэтому повторный показ
/// сообщения не запускает парсер: это главная причина рывков при прокрутке
/// длинных чатов.
final Map<int, Widget> _renderedMarkdown = <int, Widget>{};
final Map<int, int> _renderedMarkdownChars = <int, int>{};
int _renderedMarkdownTotalChars = 0;
const int _markdownCacheLimit = 40;
const int _markdownCacheMaxLength = 12000;
const int _markdownCacheMaxTotalChars = 240000;

Widget _rememberMarkdown(int key, Widget widget, int chars) {
  // Перезапись сдвигает запись в конец: так вытесняется самый старый.
  final previous = _renderedMarkdown.remove(key);
  if (previous != null) {
    _renderedMarkdownTotalChars -= _renderedMarkdownChars.remove(key) ?? 0;
  }
  _renderedMarkdown[key] = widget;
  _renderedMarkdownChars[key] = chars;
  _renderedMarkdownTotalChars += chars;
  while (_renderedMarkdown.length > _markdownCacheLimit ||
      _renderedMarkdownTotalChars > _markdownCacheMaxTotalChars) {
    final oldest = _renderedMarkdown.keys.first;
    _renderedMarkdown.remove(oldest);
    _renderedMarkdownTotalChars -= _renderedMarkdownChars.remove(oldest) ?? 0;
    if (_renderedMarkdown.isEmpty) break;
  }
  return widget;
}

class _AssistantMarkdownState extends State<AssistantMarkdown> {
  String? _cachedText;
  List<Citation>? _cachedCitations;
  bool? _cachedStreaming;
  ThemeData? _cachedTheme;
  Widget? _cachedWidget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Виджет исторического сообщения переживает rebuild'ы списка. Без этого
    // кэша markdown/LaTeX/цитаты парсятся заново на каждую перестройку.
    if (_cachedWidget != null &&
        identical(_cachedText, widget.text) &&
        identical(_cachedCitations, widget.citations) &&
        _cachedStreaming == widget.streaming &&
        identical(_cachedTheme, theme)) {
      return _cachedWidget!;
    }

    // Элемент списка мог быть уничтожен при прокрутке — забираем готовую
    // отрисовку из общего кэша, не парся текст повторно.
    final cacheKey = Object.hash(
      identityHashCode(widget.text),
      identityHashCode(widget.citations),
      widget.streaming,
      identityHashCode(theme),
    );
    if (!widget.streaming) {
      final shared = _renderedMarkdown.remove(cacheKey);
      if (shared != null) {
        // Возвращаем запись в конец, чтобы её не вытеснили следующей.
        _renderedMarkdown[cacheKey] = shared;
        _cachedText = widget.text;
        _cachedCitations = widget.citations;
        _cachedStreaming = widget.streaming;
        _cachedTheme = theme;
        _cachedWidget = shared;
        return shared;
      }
    }

    // Markdown рендерится и во время стрима: иначе пользователь видит
    // сырые `**звёздочки**` до самого конца ответа. Контроллер обновляет
    // живой текст не чаще 10 раз в секунду, поэтому парсинг не лагает.
    final styleSheet = buildChatMarkdownStyleSheet(context);
    Widget result;
    if (widget.text.trim().isNotEmpty &&
        _visibleMarkdownText(widget.text).isEmpty) {
      // Страховка на случай нового вида разметки, которую рендерер
      // вырезает целиком: показываем исходник как обычный текст.
      result = SelectableText(widget.text, style: styleSheet.p);
    } else if (widget.streaming && widget.text.length > 16000) {
      result = Text(widget.text, style: styleSheet.p);
    } else {
      result = MarkdownWithMath(
        data: _withCitationMarkers(widget.text, widget.citations),
        styleSheet: styleSheet,
        selectable: !widget.streaming,
        // На длинном живом ответе math-разбор отключаем до финализации.
        mathEnabled: !widget.streaming || widget.text.length <= 12000,
      );
    }

    _cachedText = widget.text;
    _cachedCitations = widget.citations;
    _cachedStreaming = widget.streaming;
    _cachedTheme = theme;
    // Запоминаем только готовые короткие ответы: живой текст меняется каждый
    // тик, а очень длинные виджеты занимали бы слишком много памяти.
    _cachedWidget =
        !widget.streaming && widget.text.length <= _markdownCacheMaxLength
        ? _rememberMarkdown(cacheKey, result, widget.text.length)
        : result;
    return _cachedWidget!;
  }

  /// Вставляет номера источников в текст по индексам из `annotations`.
  String _withCitationMarkers(String text, List<Citation> citations) {
    if (citations.isEmpty) return text;

    final numbers = <String, int>{};
    for (final citation in citations) {
      numbers.putIfAbsent(citation.url, () => numbers.length + 1);
    }

    final ordered = [...citations]
      ..sort((a, b) => b.endIndex.compareTo(a.endIndex));

    var result = text;
    for (final citation in ordered) {
      if (!_isSafeHttpUrl(citation.url)) continue;
      final index = citation.endIndex.clamp(0, result.length);
      final number = numbers[citation.url]!;
      final marker = _superscript(number);
      final link = '[$marker](${_escapeMarkdownUrl(citation.url)})';
      result = result.substring(0, index) + link + result.substring(index);
    }
    return result;
  }

  bool _isSafeHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  String _escapeMarkdownUrl(String value) {
    return value
        .replaceAll('\\', '%5C')
        .replaceAll('(', '%28')
        .replaceAll(')', '%29')
        .replaceAll('<', '%3C')
        .replaceAll('>', '%3E')
        .replaceAll('"', '%22')
        .replaceAll(' ', '%20')
        .replaceAll('\r', '')
        .replaceAll('\n', '');
  }

  String _superscript(int number) {
    const digits = '⁰¹²³⁴⁵⁶⁷⁸⁹';
    if (number >= 0 && number <= 9) return digits[number];
    return number.toString();
  }
}

/// Стиль markdown для ответов ассистента.
///
/// Вынесен из виджета, чтобы тест мог проверить отсутствие
/// `codeblockDecoration` (двойной рамки вокруг блока кода).
final Expando<MarkdownStyleSheet> _markdownStyleCache =
    Expando<MarkdownStyleSheet>('chatMarkdownStyle');

MarkdownStyleSheet buildChatMarkdownStyleSheet(BuildContext context) {
  final theme = Theme.of(context);
  final cached = _markdownStyleCache[theme];
  if (cached != null) return cached;
  final result = _buildChatMarkdownStyleSheet(context, theme);
  _markdownStyleCache[theme] = result;
  return result;
}

MarkdownStyleSheet _buildChatMarkdownStyleSheet(
  BuildContext context,
  ThemeData theme,
) {
  final isDark = theme.brightness == Brightness.dark;
  final muted = theme.colorScheme.onSurfaceVariant;

  return MarkdownStyleSheet(
    p: theme.textTheme.bodyMedium?.copyWith(fontSize: 15, height: 1.5),
    h1: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
    h2: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    h3: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    a: TextStyle(color: theme.colorScheme.primary),
    em: const TextStyle(fontStyle: FontStyle.italic),
    strong: const TextStyle(fontWeight: FontWeight.w700),
    blockSpacing: 10,
    listIndent: 22,
    listBullet: theme.textTheme.bodyMedium,
    blockquote: theme.textTheme.bodyMedium?.copyWith(color: muted),
    blockquoteDecoration: BoxDecoration(
      border: Border(
        left: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.6),
          width: 3,
        ),
      ),
    ),
    blockquotePadding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
    code: TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      color: isDark ? const Color(0xFFE6D9A2) : const Color(0xFF8A3B00),
    ),
    // Рамку и фон блока кода рисует CodeBlockBuilder из code_block.dart.
    // Если оставить decoration и здесь, flutter_markdown_plus обернёт
    // `pre` ещё одним Container — получится двойная рамка.
    codeblockPadding: const EdgeInsets.all(12),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: theme.dividerColor)),
    ),
  );
}

class _Sources extends StatelessWidget {
  const _Sources({required this.citations});

  final List<Citation> citations;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final seen = <String>{};
    final unique = <Citation>[];
    for (final citation in citations) {
      if (seen.add(citation.url)) unique.add(citation);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.t('chat.sources'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < unique.length; i++)
            InkWell(
              onTap: () async {
                final opened = await openSafeExternalLink(unique[i].url);
                if (!opened && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.l10n.t('common.linkUnavailable')),
                    ),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${i + 1}. ${unique[i].title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WarningBlock extends StatelessWidget {
  const _WarningBlock({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.tertiary.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 15, color: scheme.tertiary),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onTertiaryContainer,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.message, this.onRegenerate});

  final ChatMessage message;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, size: 18, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message.error ?? context.l10n.t('chat.answerFailed'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          if (onRegenerate != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRegenerate,
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(context.l10n.t('chat.retryAnswer')),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onErrorContainer,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.messageId,
    required this.content,
    required this.settings,
    required this.tts,
    this.usage,
    this.onRegenerate,
  });

  final String messageId;
  final String content;
  final SettingsController settings;
  final TtsService tts;
  final TokenUsage? usage;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          if (content.trim().isNotEmpty)
            _IconAction(
              icon: Icons.copy_rounded,
              tooltip: l10n.t('common.copy'),
              color: muted,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: content));
                AppFeedback.light();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.t('common.copied'))),
                );
              },
            ),
          if (content.trim().isNotEmpty)
            _IconAction(
              icon: tts.isSpeaking(messageId)
                  ? Icons.stop_circle_outlined
                  : Icons.volume_up_outlined,
              tooltip: l10n.t(
                tts.isSpeaking(messageId) ? 'chat.stopSpeaking' : 'chat.speak',
              ),
              color: tts.isSpeaking(messageId)
                  ? Theme.of(context).colorScheme.primary
                  : muted,
              onTap: () {
                AppFeedback.selection();
                tts.toggle(messageId, content);
              },
            ),
          if (onRegenerate != null)
            _IconAction(
              icon: Icons.refresh_rounded,
              tooltip: l10n.t('chat.regenerate'),
              color: muted,
              onTap: () {
                AppFeedback.medium();
                onRegenerate!();
              },
            ),
          const Spacer(),
          if (usage != null && !usage!.isEmpty)
            // При крупном системном шрифте стоимость не должна выталкивать
            // кнопки за границу экрана — обрезаем её ellipsis'ом.
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  '${formatTokens(usage!.totalTokens)} '
                  '${l10n.plural('chat.tokens', usage!.totalTokens)} · '
                  '${formatCost(usd: usage!.costUsd, code: settings.currency, rates: settings.rates)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: muted.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 17),
      color: color,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    );
  }
}
