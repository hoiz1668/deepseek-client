import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import 'chats_controller.dart';

class ChatsDrawer extends StatelessWidget {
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
                conversation.pinned
                    ? Icons.push_pin_outlined
                    : Icons.push_pin,
              ),
              title: Text(
                conversation.pinned ? 'Открепить' : 'Закрепить',
              ),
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
        content: const Text('Переписка будет удалена с устройства безвозвратно.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed == true) await onDelete(conversation);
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
                        'Пока нет чатов',
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: chats.conversations.length,
                      itemBuilder: (context, index) {
                        final conversation = chats.conversations[index];
                        final selected = conversation.id == currentId;
                        return Padding(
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
                                    style: theme.textTheme.bodyMedium?.copyWith(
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
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                            onTap: () => onSelect(conversation.id),
                            onLongPress: () => _showActions(context, conversation),
                            trailing: IconButton(
                              iconSize: 18,
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _showActions(context, conversation),
                              icon: Icon(Icons.more_vert, color: muted),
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
