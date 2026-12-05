import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import '../db/chat_repository.dart';
import '../models/models.dart';

typedef ImportProgressCallback = void Function(
  int done,
  int total,
  String label,
);

class DeepSeekImportResult {
  const DeepSeekImportResult({
    required this.conversations,
    required this.messages,
    required this.images,
  });

  final int conversations;
  final int messages;
  final int images;
}

/// Импорт официального экспорта DeepSeek (`deepseek_data-*.zip`,
/// `export_format_version: 3`) с сохранением дерева веток и картинок.
class DeepSeekImporter {
  DeepSeekImporter(this.repository);

  final ChatRepository repository;

  Future<DeepSeekImportResult> importZip(
    File file, {
    ImportProgressCallback? onProgress,
  }) async {
    onProgress?.call(0, 0, 'Читаю архив…');
    final bytes = await file.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: false);

    final entries = <String, ArchiveFile>{};
    for (final entry in archive) {
      if (entry.isFile) entries[entry.name] = entry;
    }

    final manifest = entries['manifest.json'];
    if (manifest == null) {
      throw const FormatException('В архиве нет manifest.json');
    }
    final manifestJson = jsonDecode(utf8.decode(manifest.content));
    if (manifestJson is! Map || manifestJson['export_format_version'] != 3) {
      throw const FormatException('Неизвестная версия экспорта DeepSeek');
    }

    final imageRoot = await _imageRoot();
    var conversations = 0;
    var messages = 0;
    var images = 0;

    final sessionEntries = entries.entries
        .where(
          (entry) =>
              entry.key.startsWith('chat_sessions/') &&
              entry.key.endsWith('.json') &&
              !entry.key.contains('_files/'),
        )
        .toList();
    final total = sessionEntries.length;
    var done = 0;

    for (final entry in sessionEntries) {
      try {
        final session = jsonDecode(utf8.decode(entry.value.content));
        if (session is! Map<String, dynamic>) continue;
        final title = (session['title'] as String?)?.trim();
        onProgress?.call(
          done,
          total,
          title == null || title.isEmpty
              ? 'Импортирую диалог ${done + 1} из $total…'
              : 'Импортирую «$title»…',
        );
        final result = await _importSession(session, entries, imageRoot);
        conversations++;
        messages += result.messages;
        images += result.images;
      } catch (_) {
        // Повреждённый диалог пропускаем, остальные импортируем.
      }
      done++;
      onProgress?.call(done, total, 'Импортировано $done из $total');
      // Даём интерфейсу перерисовать прогресс.
      await Future<void>.delayed(Duration.zero);
    }

    return DeepSeekImportResult(
      conversations: conversations,
      messages: messages,
      images: images,
    );
  }

  Future<Directory> _imageRoot() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/imported_images');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<({int messages, int images})> _importSession(
    Map<String, dynamic> session,
    Map<String, ArchiveFile> entries,
    Directory imageRoot,
  ) async {
    final sessionId = (session['id'] as String? ?? '').trim();
    if (sessionId.isEmpty) throw const FormatException('Нет id диалога');

    final rawMessages = session['messages'];
    if (rawMessages is! List) throw const FormatException('Нет сообщений');

    final now = DateTime.now();
    final inserted = _parseDate(session['inserted_at']) ?? now;
    final updated = _parseDate(session['updated_at']) ?? inserted;

    var images = 0;
    final imported = <ChatMessage>[];
    final sessionDir = Directory('${imageRoot.path}/$sessionId');
    if (!sessionDir.existsSync()) sessionDir.createSync(recursive: true);

    var index = 0;
    for (final raw in rawMessages) {
      if (raw is! Map<String, dynamic>) continue;
      final rawId = raw['id'];
      if (rawId == null) continue;

      final fragments = (raw['fragments'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

      final isUser = (raw['role'] as String? ?? '') == 'USER';
      final content = <String>[];
      final reasoning = <String>[];
      final attachments = <Attachment>[];

      for (final fragment in fragments) {
        final type = fragment['type'] as String? ?? '';
        switch (type) {
          case 'REQUEST':
          case 'RESPONSE':
          case 'TEMPLATE_RESPONSE':
            final value = (fragment['content'] as String? ?? '').trim();
            if (value.isNotEmpty) content.add(value);
          case 'THINK':
            final value = (fragment['content'] as String? ?? '').trim();
            if (value.isNotEmpty) reasoning.add(value);
          case 'FILE':
            final files = fragment['files'];
            if (files is! List) break;
            for (final item in files) {
              if (item is! Map<String, dynamic>) continue;
              final attachment = await _attachment(
                item,
                entries,
                sessionDir,
              );
              if (attachment == null) continue;
              if (attachment.isImage) images++;
              attachments.add(attachment);
            }
        }
      }

      final status = _status(raw['status'] as String? ?? 'FINISHED');
      final parentId = raw['parent_id'];
      final message = ChatMessage(
        id: 'imp_${sessionId}_$rawId',
        conversationId: 'imp_$sessionId',
        seq: index++,
        role: isUser ? MessageRole.user : MessageRole.assistant,
        content: content.join('\n\n'),
        reasoning: reasoning.join('\n\n'),
        attachments: attachments,
        blocksJson: isUser ? null : _toolBlocks(fragments, '$rawId'),
        status: status,
        error: status == MessageStatus.error ? 'Импортированный ответ: ${raw['status']}' : null,
        parentId: parentId == null ? null : 'imp_${sessionId}_$parentId',
        createdAt: _parseDate(raw['inserted_at']) ?? now,
      );
      imported.add(message);
    }

    if (imported.isEmpty) throw const FormatException('Пустой диалог');

    final currentRaw = session['current_message_id'];
    var currentId = currentRaw == null ? null : 'imp_${sessionId}_$currentRaw';
    if (currentId == null || imported.every((m) => m.id != currentId)) {
      currentId = imported.last.id;
    }

    Map<String, dynamic> rawLast = const {};
    for (final raw in rawMessages) {
      if (raw is Map<String, dynamic> && raw['role'] == 'ASSISTANT') {
        rawLast = raw;
      }
    }

    final byId = {for (final message in imported) message.id: message};
    final path = <ChatMessage>[];
    var cursor = currentId as String?;
    var guard = 0;
    while (cursor != null && guard++ < 5000) {
      final message = byId[cursor];
      if (message == null) break;
      path.add(message);
      cursor = message.parentId;
    }
    final previewMessage = path.lastWhere(
      (m) => m.content.trim().isNotEmpty,
      orElse: () => imported.last,
    );

    final conversation = Conversation(
      id: 'imp_$sessionId',
      title: (session['title'] as String?)?.trim().isNotEmpty == true
          ? (session['title'] as String).trim()
          : 'Импортированный чат',
      titleAuto: false,
      model: 'deepseek-flash',
      thinking: rawLast['thinking_enabled'] == true,
      effort: 'high',
      webSearch: rawLast['search_enabled'] == true,
      pinned: session['pinned'] == true,
      preview: previewMessage.content,
      currentMessageId: currentId,
      createdAt: inserted,
      updatedAt: updated,
    );

    await repository.saveConversation(conversation);
    for (final message in imported) {
      await repository.saveMessage(message);
    }

    return (messages: imported.length, images: images);
  }

  Future<Attachment?> _attachment(
    Map<String, dynamic> item,
    Map<String, ArchiveFile> entries,
    Directory sessionDir,
  ) async {
    final fileName = (item['file_name'] as String? ?? 'file').trim();
    final fileId = (item['id'] as String? ?? '').trim();
    final isImage = item['is_image'] == true;
    final size = item['file_size'] as int? ?? 0;

    if (!isImage) {
      // Оригинала нет — оставляем метку, в запрос она не пойдёт.
      return Attachment(filename: fileName, fileId: '', bytes: size);
    }

    final exportPath = item['export_path'] as String?;
    if (exportPath == null) return null;
    final entry = entries[exportPath];
    if (entry == null) return null;

    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final path = '${sessionDir.path}/${fileId.isEmpty ? 'img' : fileId}_$safeName';
    final file = File(path);
    await file.writeAsBytes(entry.content, flush: true);

    return Attachment(
      fileId: '',
      filename: fileName,
      bytes: file.lengthSync(),
      isImage: true,
      localPath: path,
    );
  }

  String? _toolBlocks(List<Map<String, dynamic>> fragments, String messageId) {
    final calls = <Map<String, dynamic>>[];
    var index = 0;

    for (final fragment in fragments) {
      final type = fragment['type'] as String? ?? '';
      final id = 'imp-$messageId-${index++}';
      switch (type) {
        case 'TOOL_SEARCH':
          final results = (fragment['results'] as List? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'search',
            'action': {
              'type': 'search',
              'queries': fragment['queries'] ?? const [],
            },
            'status': 'completed',
            'sources': [
              for (final result in results)
                {
                  'url': result['url'],
                  'title': result['title'],
                  'snippet': result['snippet'],
                  'site_name': result['site_name'],
                  'site_icon': result['site_icon'],
                },
            ],
          });
        case 'TOOL_OPEN':
          final url = fragment['url'] as String?;
          if (url == null || url.isEmpty) break;
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'deep_search',
            'action': {'type': 'open_page', 'url': url},
            'status': 'completed',
            'page': {'url': url, 'title': fragment['title']},
          });
        case 'TOOL_FIND':
          calls.add({
            'index': calls.length,
            'id': id,
            'type': 'deepseek_web_search',
            'kind': 'deep_search',
            'action': {
              'type': 'find_in_page',
              'url': '',
              'pattern': fragment['pattern'] ?? '',
            },
            'status': 'completed',
          });
        case 'READ_LINK':
          final results = fragment['results'];
          if (results is! List) break;
          for (final result in results.whereType<Map<String, dynamic>>()) {
            final url = result['url'] as String?;
            if (url == null || url.isEmpty) continue;
            calls.add({
              'index': calls.length,
              'id': '$id-${calls.length}',
              'type': 'deepseek_read_url',
              'kind': 'read_link',
              'action': {'type': 'read_link', 'url': url},
              'status': 'completed',
              'page': {'url': url, 'title': result['title']},
            });
          }
      }
    }

    if (calls.isEmpty) return null;
    return jsonEncode([
      {'index': 0, 'reasoning_content': '', 'calls': calls},
    ]);
  }

  MessageStatus _status(String value) {
    return switch (value) {
      'FINISHED' => MessageStatus.done,
      'INCOMPLETE' || 'WIP' => MessageStatus.cancelled,
      'CONTENT_FILTER' ||
      'FAILED' ||
      'TIMEOUT' ||
      'CONTEXT_LENGTH_EXCEEDED' => MessageStatus.error,
      _ => MessageStatus.done,
    };
  }

  DateTime? _parseDate(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value)?.toLocal();
  }
}
