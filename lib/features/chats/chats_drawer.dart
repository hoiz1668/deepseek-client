import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/models/models.dart';
import 'chats_controller.dart';

class ChatsDrawer extends StatefulWidget {
  const ChatsDrawer({
    super.key,
    required this.chats,
    required this.currentId,
    required this.onSelect,
    required this.onNewChat,
    required this.onSettings,
    required this.onRename,
    required this.onDelete,
    required this.onTogglePin,
  });

  final ChatsController chats;
  final String? currentId;
  final ValueChanged<String> onSelect;
  final VoidCallback onNewChat;
  final VoidCallback onSettings;
  final Future<void> Function(Conversation conversation, String title) onRename;
  final Future<void> Function(Conversation conversation) onDelete;
  final Future<void> Function(Conversation conversation) onTogglePin;

  @override
  State<ChatsDrawer> createState() => _ChatsDrawerState();
}

class _ChatsDrawerState extends State<ChatsDrawer> {
  /// Чаты, которые сейчас сворачиваются после подтверждения удаления.
  final Set<String> _deleting = {};

  ChatsController get chats => widget.chats;
  String? get currentId => widget.currentId;
  ValueChanged<String> get onSelect => widget.onSelect;
  VoidCallback get onNewChat => widget.onNewChat;
  VoidCallback get onSettings => widget.onSettings;
  Future<void> Function(Conversation, String) get onRename => widget.onRename;
  Future<void> Function(Conversation) get onDelete => widget.onDelete;
  Future<void> Function(Conversation) get onTogglePin => widget.onTogglePin;

  Future<void> _showActions(
    BuildContext context,
    Conversation conversation,
  ) async {
    final action = await showModalBottomSheet<String>(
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
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Переименовать'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: Icon(
                conversation.pinned ? Icons.push_pin_outlined : Icons.push_pin,
              ),
              title: Text(conversation.pinned ? 'Открепить' : 'Закрепить'),
              onTap: () => Navigator.pop(context, 'pin'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Удалить'),
              textColor: const Color(0xFFFF8A80),
              iconColor: const Color(0xFFFF8A80),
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
    final controller = TextEditingController(text: conversation.title);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Переименовать чат'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Название'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null && result.trim().isNotEmpty) {
      await onRename(conversation, result);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    Conversation conversation,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить чат?'),
        content: const Text(
          'Переписка будет удалена с устройства безвозвратно.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3261E),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    AppFeedback.medium();
    final delete = onDelete;
    setState(() => _deleting.add(conversation.id));
    // Сначала даём строке свернуться, затем удаляем из БД и списка.
    await Future<void>.delayed(const Duration(milliseconds: 300));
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
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkMuted
        : AppColors.lightMuted;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4D6BFE), Color(0xFF7A5CFF)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: const Icon(
                      Icons.auto_awesome,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'DeepChat',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Настройки',
                    onPressed: onSettings,
                    icon: const Icon(Icons.settings_outlined, size: 21),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: _SearchField(onChanged: chats.search),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: onNewChat,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Новый чат'),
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
                        chats.query.isEmpty
                            ? 'Пока нет чатов'
                            : 'Ничего не найдено',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: chats.conversations.length,
                      itemBuilder: (context, index) {
                        final conversation = chats.conversations[index];
                        final selected = conversation.id == currentId;
                        final deleting = _deleting.contains(conversation.id);
                        return KeyedSubtree(
                          key: ValueKey(conversation.id),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(
                              begin: 1,
                              end: deleting ? 0 : 1,
                            ),
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInCubic,
                            builder: (context, value, child) {
                              return ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: value,
                                  child: Transform.translate(
                                    offset: Offset(-24 * (1 - value), 0),
                                    child: Opacity(
                                      opacity: value,
                                      child: child,
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1),
                              child: ListTile(
                                dense: true,
                                selected: selected,
                                selectedTileColor: AppColors.accent.withValues(
                                  alpha: 0.12,
                                ),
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
                                      Icon(
                                        Icons.push_pin,
                                        size: 12,
                                        color: muted,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: Text(
                                        conversation.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontSize: 14,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: conversation.preview.isEmpty
                                    ? null
                                    : Text(
                                        conversation.preview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: muted,
                                              fontSize: 12,
                                            ),
                                      ),
                                onTap: () => onSelect(conversation.id),
                                onLongPress: () =>
                                    _showActions(context, conversation),
                                trailing: IconButton(
                                  iconSize: 18,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      _showActions(context, conversation),
                                  icon: Icon(Icons.more_vert, color: muted),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Divider(height: 1, color: theme.dividerColor),
            ListTile(
              dense: true,
              leading: Icon(Icons.key_outlined, size: 18, color: muted),
              title: Text(
                'Ключ и настройки',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              onTap: onSettings,
            ),
          ],
        ),
      ),
    );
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
    final muted = theme.brightness == Brightness.dark
        ? AppColors.darkMuted
        : AppColors.lightMuted;

    return TextField(
      controller: _controller,
      onChanged: _onChanged,
      style: theme.textTheme.bodySmall?.copyWith(fontSize: 13.5),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Поиск по чатам',
        hintStyle: TextStyle(color: muted, fontSize: 13.5),
        prefixIcon: Icon(Icons.search, size: 18, color: muted),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close, size: 16),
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
            color: AppColors.accent.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}
