import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/chat_repository.dart';
import '../../core/models/models.dart';
import '../../core/storage/attachment_file_cleaner.dart';
import '../../core/storage/settings_controller.dart';
import '../../l10n/app_strings.dart';

class ChatsController extends ChangeNotifier {
  ChatsController({required this.repository, required this.settings});

  final ChatRepository repository;
  final SettingsController settings;

  static const _uuid = Uuid();

  List<Conversation> conversations = [];
  bool loading = true;
  Object? lastError;

  String _query = '';
  int _searchGeneration = 0;

  String get query => _query;

  /// Любая мутация списка должна отменить уже летящий поиск, иначе его
  /// старый ответ может «воскресить» удалённый/переименованный чат.
  void _invalidateSearch() {
    _searchGeneration++;
  }

  Future<void> load() async {
    final generation = ++_searchGeneration;
    final query = _query;
    try {
      final result = query.isEmpty
          ? await repository.conversations()
          : await repository.searchConversations(query);
      if (generation != _searchGeneration) return;
      conversations = result;
      lastError = null;
    } catch (error) {
      if (generation != _searchGeneration) return;
      conversations = const [];
      lastError = error;
    }
    loading = false;
    notifyListeners();
  }

  /// Фильтрует историю по названию, превью и тексту сообщений.
  Future<void> search(String query) async {
    _query = query.trim();
    final generation = ++_searchGeneration;
    try {
      final result = _query.isEmpty
          ? await repository.conversations()
          : await repository.searchConversations(_query);
      if (generation != _searchGeneration) return;
      conversations = result;
      lastError = null;
    } catch (error) {
      if (generation != _searchGeneration) return;
      conversations = const [];
      lastError = error;
    }
    loading = false;
    notifyListeners();
  }

  Future<Conversation> create() async {
    _invalidateSearch();
    final now = DateTime.now();
    final conversation = Conversation(
      id: _uuid.v4(),
      title: AppStrings.current.t('chat.newChatTitle'),
      titleAuto: true,
      model: settings.model,
      providerId: settings.providerId,
      thinking: settings.thinking,
      effort: settings.effort,
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveConversation(conversation);
    // Пустой черновик не показываем в истории до первого сообщения.
    // Строка в БД нужна для сохранения сообщений и переживания перехода
    // между чатами, но в списке она появится только вместе с превью.
    notifyListeners();
    return conversation;
  }

  Future<void> rename(String id, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    _invalidateSearch();
    await repository.touchConversation(id, title: trimmed, titleAuto: false);
    conversations = conversations
        .map(
          (c) => c.id == id
              ? c.copyWith(
                  title: trimmed,
                  titleAuto: false,
                  updatedAt: DateTime.now(),
                )
              : c,
        )
        .toList();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _invalidateSearch();
    final attachmentPaths = await repository.attachmentPathsForConversation(id);
    await repository.deleteConversation(id);
    await AttachmentFileCleaner.deletePaths(attachmentPaths);
    conversations = conversations.where((c) => c.id != id).toList();
    notifyListeners();
  }

  Future<void> togglePin(String id) async {
    final index = conversations.indexWhere((c) => c.id == id);
    if (index == -1) return;
    _invalidateSearch();
    final updated = conversations[index].copyWith(
      pinned: !conversations[index].pinned,
    );
    await repository.saveConversation(updated);
    conversations = [...conversations]..[index] = updated;
    conversations.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    notifyListeners();
  }

  /// Обновляет карточку диалога в списке (после переименования из чата,
  /// нового превью или смены модели).
  void upsertLocal(Conversation conversation) {
    _invalidateSearch();
    final index = conversations.indexWhere((c) => c.id == conversation.id);
    if (index == -1) {
      // Смена модели/DeepThink у пустого черновика без текста не должна
      // добавлять его в историю. Чат появляется там после первого сообщения
      // или после сохранения непустого черновика.
      if (conversation.preview.trim().isEmpty &&
          conversation.draft.trim().isEmpty) {
        return;
      }
      conversations = [conversation, ...conversations];
    } else {
      conversations = [...conversations]..[index] = conversation;
    }
    conversations.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    notifyListeners();
  }

  Conversation? byId(String id) {
    for (final conversation in conversations) {
      if (conversation.id == id) return conversation;
    }
    return null;
  }
}
