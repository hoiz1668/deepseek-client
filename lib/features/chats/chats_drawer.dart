import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/widgets/app_bottom_sheet.dart';
import '../../app/widgets/keyhole_logo.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/models/models.dart';
import '../../core/text/plain_preview.dart';
import '../../l10n/app_strings.dart';
import 'chats_controller.dart';

class ChatsDrawer extends StatefulWidget {
  const ChatsDrawer({
    super.key,
    required this.chats,
    required this.currentId,
    required this.onSelect,
    required this.onNewChat,
    required this.onSettings,
    required this.onStats,
    required this.onWorkspace,
    required this.onRename,
    required this.onDelete,
    required this.onTogglePin,
    this.hasKey = true,
    this.onAddKey,
    this.updateVersion,
    this.onOpenUpdate,
    this.embedded = false,
  });

  /// true — панель постоянно видна в двухпанельном планшетном layout.
  /// false — обычная выдвижная шторка телефона.
  final bool embedded;

  final ChatsController chats;
  final String? currentId;
  final ValueChanged<String> onSelect;
  final VoidCallback onNewChat;
  final VoidCallback onSettings;
  final VoidCallback onStats;
  final VoidCallback onWorkspace;
  final Future<void> Function(Conversation conversation, String title) onRename;
  final Future<void> Function(Conversation conversation) onDelete;
  final Future<void> Function(Conversation conversation) onTogglePin;
  final bool hasKey;
  final VoidCallback? onAddKey;
  final String? updateVersion;
  final VoidCallback? onOpenUpdate;

  @override
  State<ChatsDrawer> createState() => _ChatsDrawerState();
}

class _ChatsDrawerState extends State<ChatsDrawer> {
  /// Чаты, которые сейчас сворачиваются после подтверждения удаления.
  final Set<String> _deleting = {};

  static const _deleteAnimationDuration = Duration(milliseconds: 360);

  ChatsController get chats => widget.chats;
  String? get currentId => widget.currentId;
  ValueChanged<String> get onSelect => widget.onSelect;
  VoidCallback get onNewChat => widget.onNewChat;
  VoidCallback get onSettings => widget.onSettings;
  VoidCallback get onStats => widget.onStats;
  VoidCallback get onWorkspace => widget.onWorkspace;
  Future<void> Function(Conversation, String) get onRename => widget.onRename;
  Future<void> Function(Conversation) get onDelete => widget.onDelete;
  Future<void> Function(Conversation) get onTogglePin => widget.onTogglePin;

  Future<void> _showActions(
    BuildContext context,
    Conversation conversation,
  ) async {
    final action = await showAppBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(context.l10n.t('chats.rename')),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: Icon(
                conversation.pinned ? Icons.push_pin_outlined : Icons.push_pin,
              ),
              title: Text(
                context.l10n.t(
                  conversation.pinned ? 'chats.unpin' : 'chats.pin',
                ),
              ),
              onTap: () => Navigator.pop(context, 'pin'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(context.l10n.t('chats.delete')),
              textColor: Theme.of(context).colorScheme.error,
              iconColor: Theme.of(context).colorScheme.error,
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );

    if (!context.mounted || action == null) return;
    switch (action) {
      case 'rename':
        await _rename(context, conversation);
      case 'pin':
        await onTogglePin(conversation);
      case 'delete':
        await _confirmDelete(context, conversation);
    }
  }

  Future<void> _rename(BuildContext context, Conversation conversation) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RenameChatDialog(initial: conversation.title),
    );
    if (result != null) {
      await onRename(conversation, result);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    Conversation conversation,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('chats.deleteTitle')),
        content: Text(l10n.t('chats.deleteBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    AppFeedback.medium();
    final delete = onDelete;
    setState(() => _deleting.add(conversation.id));
    // Сначала даём строке свернуться, затем удаляем из БД и списка.
    await Future<void>.delayed(_deleteAnimationDuration);
    try {
      await delete(conversation);
    } finally {
      if (mounted) {
        setState(() => _deleting.remove(conversation.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    final panel = SafeArea(
      // В двухпанельном режиме правый край панели граничит с чатом,
      // поэтому отступ нужен только от левого системного жеста/выреза.
      right: !widget.embedded,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const KeyholeLogo(size: 32),
                const SizedBox(width: 10),
                Text(
                  'Ownkey Chat',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Badge(
                  isLabelVisible: widget.updateVersion != null,
                  smallSize: 8,
                  child: IconButton(
                    tooltip: l10n.t('common.settings'),
                    onPressed: onSettings,
                    icon: const Icon(Icons.settings_outlined, size: 21),
                  ),
                ),
              ],
            ),
          ),
          if (widget.updateVersion != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Material(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.system_update_alt,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(
                    l10n.t('update.available', {
                      'version': widget.updateVersion!,
                    }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: widget.onOpenUpdate,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: _SearchField(onChanged: chats.search),
          ),
          if (!widget.hasKey && widget.onAddKey != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Material(
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.key_off_outlined,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    l10n.t('chats.keyMissing'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    l10n.t('chats.keyMissingHint'),
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  trailing: Text(
                    l10n.t('chats.addKey'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: widget.onAddKey,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: onNewChat,
                icon: const Icon(Icons.add, size: 18),
                label: Text(l10n.t('chats.newChat')),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: chats.loading
                ? const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : chats.conversations.isEmpty
                ? Center(
                    child: Text(
                      l10n.t(
                        chats.query.isEmpty ? 'chats.empty' : 'chats.noResults',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: chats.conversations.length,
                    itemBuilder: (context, index) {
                      final conversation = chats.conversations[index];
                      final selected = conversation.id == currentId;
                      final deleting = _deleting.contains(conversation.id);
                      // У чата без сообщений показываем черновик: он уже
                      // виден в истории, но иначе строка выглядела бы пустой.
                      // Старые записи в БД могут содержать Markdown, поэтому
                      // чистим превью и при отображении.
                      final preview = conversation.preview.isNotEmpty
                          ? plainPreview(conversation.preview)
                          : conversation.draft.isNotEmpty
                          ? '${l10n.t('chats.draft')}: '
                                '${plainPreview(conversation.draft)}'
                          : '';

                      Widget buildTile() {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: ListTile(
                            // На планшете панель шире, а палец дальше:
                            // обычная высота плитки удобнее.
                            dense: !widget.embedded,
                            selected: selected,
                            selectedTileColor: theme.colorScheme.primary
                                .withValues(alpha: 0.12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.only(
                              left: 12,
                              right: 4,
                            ),
                            title: Row(
                              children: [
                                if (conversation.pinned) ...[
                                  Icon(Icons.push_pin, size: 12, color: muted),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    conversation.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: preview.isEmpty
                                ? null
                                : Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: muted,
                                    ),
                                  ),
                            onTap: () => onSelect(conversation.id),
                            onLongPress: () =>
                                _showActions(context, conversation),
                            trailing: IconButton(
                              iconSize: 18,
                              visualDensity: VisualDensity.compact,
                              tooltip: l10n.t('chats.actions'),
                              onPressed: () =>
                                  _showActions(context, conversation),
                              icon: Icon(Icons.more_vert, color: muted),
                            ),
                          ),
                        );
                      }

                      // Анимацию создаём только для реально удаляемой
                      // строки, а не для каждой видимой карточки списка.
                      if (!deleting) {
                        return KeyedSubtree(
                          key: ValueKey(conversation.id),
                          child: buildTile(),
                        );
                      }
                      return KeyedSubtree(
                        key: ValueKey(conversation.id),
                        child: IgnorePointer(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 1, end: 0),
                            duration: _deleteAnimationDuration,
                            curve: Curves.easeInOutCubic,
                            builder: (context, value, child) {
                              return ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: value,
                                  child: Transform.translate(
                                    offset: Offset(-28 * (1 - value), 0),
                                    child: Transform.scale(
                                      scale: 0.96 + 0.04 * value,
                                      alignment: Alignment.centerLeft,
                                      child: Opacity(
                                        opacity: value,
                                        child: child,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: buildTile(),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          ListTile(
            dense: true,
            leading: Icon(Icons.code, size: 18, color: muted),
            title: Text(
              l10n.t('workspace.open'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            onTap: onWorkspace,
          ),
          ListTile(
            dense: true,
            leading: Icon(Icons.insights_outlined, size: 18, color: muted),
            title: Text(
              l10n.t('stats.open'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            onTap: onStats,
          ),
          ListTile(
            dense: true,
            leading: Icon(Icons.key_outlined, size: 18, color: muted),
            title: Text(
              l10n.t('chats.keySettings'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            onTap: onSettings,
          ),
        ],
      ),
    );

    if (widget.embedded) {
      // Постоянная панель должна выглядеть частью экрана, а не карточкой
      // поверх него: Drawer добавляет собственные тени и ширину.
      return Material(
        color:
            theme.drawerTheme.backgroundColor ??
            theme.colorScheme.surfaceContainerLow,
        child: panel,
      );
    }
    return Drawer(child: panel);
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.onChanged});

  final Future<void> Function(String query) onChanged;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      widget.onChanged(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    return TextField(
      controller: _controller,
      onChanged: _onChanged,
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        hintText: l10n.t('chats.searchHint'),
        hintStyle: theme.textTheme.bodyMedium?.copyWith(color: muted),
        prefixIcon: Icon(Icons.search, size: 18, color: muted),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close, size: 16),
                tooltip: l10n.t('chats.clearSearch'),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  _controller.clear();
                  setState(() {});
                  widget.onChanged('');
                },
              ),
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.4,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: theme.colorScheme.primary.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}

/// Диалог переименования чата. Контроллер живёт вместе с State диалога,
/// поэтому не уничтожается до завершения анимации закрытия маршрута.
class _RenameChatDialog extends StatefulWidget {
  const _RenameChatDialog({required this.initial});

  final String initial;

  @override
  State<_RenameChatDialog> createState() => _RenameChatDialogState();
}

class _RenameChatDialogState extends State<_RenameChatDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.t('chats.renameTitle')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(hintText: l10n.t('chats.nameHint')),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.t('common.cancel')),
        ),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty ? null : _submit,
          child: Text(l10n.t('common.save')),
        ),
      ],
    );
  }
}
