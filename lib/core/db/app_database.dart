import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart';

/// Локальная база: диалоги и сообщения. Файл SQLite зашифрован SQLCipher;
/// ключ хранится в Android Keystore через [KeyStore.databaseKey].
class AppDatabase {
  AppDatabase._(this.db);

  /// Обёртка для тестов на обычной SQLite (sqflite_common_ffi): схема и
  /// запросы те же, что в SQLCipher-сборке.
  @visibleForTesting
  AppDatabase.forTesting(this.db);

  final Database db;

  @visibleForTesting
  static Future<void> createSchemaForTesting(Database db) =>
      _onCreate(db, schemaVersion);

  @visibleForTesting
  static Future<void> upgradeForTesting(
    Database db,
    int oldVersion,
    int newVersion,
  ) => _onUpgrade(db, oldVersion, newVersion);

  static const int schemaVersion = 12;
  static const List<String> _databaseSuffixes = [
    '',
    '-journal',
    '-wal',
    '-shm',
  ];

  static Future<String> _databasePath() async {
    final dir = await getDatabasesPath();
    return p.join(dir, 'ownkey.db');
  }

  /// true, если на диске уже лежит зашифрованная (не plaintext) база.
  /// Нужно, чтобы при сбое чтения ключа не генерировать новый ключ и не
  /// терять доступ к истории.
  static Future<bool> hasEncryptedDatabase() async {
    final path = await _databasePath();
    final file = File(path);
    final recovery = File(p.join(p.dirname(path), 'ownkey.recovery.db'));
    if (!await file.exists()) {
      // Recovery-файл всегда зашифрован и будет восстановлен при open().
      return await recovery.exists();
    }
    return !await _isPlaintextDatabase(file);
  }

  static Future<AppDatabase> open({required String password}) async {
    final dir = await getDatabasesPath();
    await Directory(dir).create(recursive: true);
    final path = p.join(dir, 'ownkey.db');
    final file = File(path);
    final backupPath = p.join(dir, 'ownkey.plaintext.db');
    final backupFile = File(backupPath);
    final recoveryPath = p.join(dir, 'ownkey.recovery.db');
    final recoveryFile = File(recoveryPath);
    final markerFile = File(_migrationMarkerPath(dir));

    // Если миграция не смогла завершиться, но данные удалось упаковать
    // в зашифрованный recovery-файл, используем его вместо plaintext.
    if (await recoveryFile.exists()) {
      if (!await file.exists()) {
        await _moveDatabaseFiles(recoveryPath, path);
      } else {
        await _deleteDatabaseFiles(recoveryPath);
      }
    }

    // Восстанавливаемся после обрыва миграции. Маркер пишется только
    // после успешного копирования всех строк в зашифрованную БД.
    if (await backupFile.exists()) {
      if (!await file.exists() || !await markerFile.exists()) {
        await _deleteDatabaseFiles(path);
        await _moveDatabaseFiles(backupPath, path);
      } else {
        await _deleteDatabaseFiles(backupPath);
      }
    }
    if (await markerFile.exists()) {
      try {
        await markerFile.delete();
      } catch (_) {}
    }

    // Пользователи предыдущих версий уже имеют plaintext-базу. Один раз
    // переносим её в зашифрованный файл, сохраняя резервную копию до
    // успешного завершения.
    if (await file.exists() && await _isPlaintextDatabase(file)) {
      await _migratePlaintextToEncrypted(
        dir: dir,
        path: path,
        password: password,
      );
    }

    final database = await openDatabase(
      path,
      password: password,
      version: schemaVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return AppDatabase._(database);
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        title_auto INTEGER NOT NULL DEFAULT 1,
        model TEXT NOT NULL,
        provider_id TEXT NOT NULL DEFAULT 'deepseek',
        thinking INTEGER NOT NULL DEFAULT 1,
        effort TEXT NOT NULL DEFAULT 'high',
        web_search INTEGER NOT NULL DEFAULT 0,
        pinned INTEGER NOT NULL DEFAULT 0,
        preview TEXT NOT NULL DEFAULT '',
        draft_text TEXT NOT NULL DEFAULT '',
        current_message_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        seq INTEGER NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        reasoning TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'done',
        error TEXT,
        attachments_json TEXT,
        blocks_json TEXT,
        citations_json TEXT,
        usage_json TEXT,
        variant INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        tool_calls_json TEXT,
        tool_results_json TEXT,
        parent_id TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_messages_conv ON messages(conversation_id, seq)',
    );
    await db.execute(
      'CREATE INDEX idx_messages_conv_active '
      'ON messages(conversation_id, active, seq)',
    );
    await db.execute(
      'CREATE INDEX idx_conversations_sort '
      'ON conversations(pinned DESC, updated_at DESC)',
    );
    await _createFts(db);
    await _createConversationFts(db);
  }

  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE conversations ADD COLUMN web_search INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute('ALTER TABLE messages ADD COLUMN attachments_json TEXT');
      await db.execute('ALTER TABLE messages ADD COLUMN blocks_json TEXT');
      await db.execute('ALTER TABLE messages ADD COLUMN citations_json TEXT');
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE messages ADD COLUMN usage_json TEXT');
    }
    if (oldVersion < 4) {
      await db.execute(
        'ALTER TABLE messages ADD COLUMN variant INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE messages ADD COLUMN active INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (oldVersion < 5) {
      await db.execute('ALTER TABLE messages ADD COLUMN tool_calls_json TEXT');
      await db.execute(
        'ALTER TABLE messages ADD COLUMN tool_results_json TEXT',
      );
    }
    if (oldVersion < 6) {
      await db.execute('ALTER TABLE messages ADD COLUMN parent_id TEXT');
      await db.execute(
        'ALTER TABLE conversations ADD COLUMN current_message_id TEXT',
      );
      await _migrateToTree(db);
    }
    if (oldVersion < 7) {
      await _createFts(db);
    }
    if (oldVersion < 8) {
      await _createConversationFts(db);
    }
    if (oldVersion < 9) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_messages_conv_active '
        'ON messages(conversation_id, active, seq)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_conversations_sort '
        'ON conversations(pinned DESC, updated_at DESC)',
      );
    }
    if (oldVersion < 10) {
      // Убираем лишние переиндексации FTS при обновлении одного статуса.
      await db.execute('DROP TRIGGER IF EXISTS messages_fts_ai');
      await db.execute('DROP TRIGGER IF EXISTS messages_fts_au');
      await _createFts(db);
    }
    if (oldVersion < 11) {
      // Черновик хранится в зашифрованной БД рядом с чатом и переживает
      // force-stop. Не обновляем updated_at: набор текста не должен
      // переставлять чаты в истории.
      await db.execute(
        "ALTER TABLE conversations ADD COLUMN draft_text TEXT NOT NULL DEFAULT ''",
      );
    }
    if (oldVersion < 12) {
      // Задел под сторонних API-провайдеров: старые чаты относятся к
      // официальному DeepSeek. Сам маппинг моделей живёт в настройках.
      await db.execute(
        "ALTER TABLE conversations ADD COLUMN provider_id TEXT NOT NULL DEFAULT 'deepseek'",
      );
    }
  }

  /// Превращает старые линейные диалоги в дерево: каждое сообщение
  /// ссылается на предыдущее, текущая ветка — последнее активное.
  static Future<void> _migrateToTree(Database db) async {
    final conversations = await db.query('conversations');
    // Обрабатываем по одному диалогу: большой архив не должен целиком
    // подниматься в память при миграции.
    for (final conversation in conversations) {
      final id = conversation['id'] as String;
      final rows = await db.query(
        'messages',
        where: 'conversation_id = ?',
        whereArgs: [id],
        orderBy: 'seq ASC, variant ASC',
      );
      if (rows.isEmpty) continue;

      // Старые данные линейны по seq, но на каждом seq может быть
      // несколько variant. Все варианты одного seq — соседи с общим
      // родителем; текущую ветку продолжают только active-варианты.
      final bySeq = <int, List<Map<String, Object?>>>{};
      for (final row in rows) {
        final seq = row['seq'] as int? ?? 0;
        (bySeq[seq] ??= <Map<String, Object?>>[]).add(row);
      }
      final seqs = bySeq.keys.toList()..sort();

      final mappings = <List<Object?>>[];
      String? previous;
      for (final seq in seqs) {
        final variants = bySeq[seq]!
          ..sort(
            (a, b) => (a['variant'] as int? ?? 0).compareTo(
              b['variant'] as int? ?? 0,
            ),
          );
        final active = variants.lastWhere(
          (row) => (row['active'] as int? ?? 1) == 1,
          orElse: () => variants.last,
        );

        for (final row in variants) {
          mappings.add([row['id'] as String, previous]);
        }
        previous = active['id'] as String;
      }

      // Один UPDATE с CASE на пачку вместо N отдельных update. Держим
      // количество bind-переменных ниже лимита SQLite (999).
      const chunkSize = 400;
      for (var start = 0; start < mappings.length; start += chunkSize) {
        final end = (start + chunkSize < mappings.length)
            ? start + chunkSize
            : mappings.length;
        final cases = <String>[];
        final args = <Object?>[];
        for (var i = start; i < end; i++) {
          cases.add('WHEN ? THEN ?');
          args
            ..add(mappings[i][0])
            ..add(mappings[i][1]);
        }
        args.add(id);
        await db.rawUpdate(
          'UPDATE messages SET parent_id = CASE id '
          '${cases.join(' ')} ELSE parent_id END '
          'WHERE conversation_id = ?',
          args,
        );
      }

      if (previous != null) {
        await db.update(
          'conversations',
          {'current_message_id': previous},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }
  }

  /// FTS5-индекс по содержимому сообщений. Если сборка SQLCipher без FTS5,
  /// тихо отключаемся: поиск в [ChatRepository] уйдёт в LIKE-fallback.
  static Future<void> _createFts(Database db) async {
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
          content,
          conversation_id UNINDEXED,
          message_id UNINDEXED,
          tokenize = 'unicode61'
        )
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS messages_fts_ai
        AFTER INSERT ON messages
        WHEN new.status <> 'streaming'
        BEGIN
          INSERT INTO messages_fts(rowid, content, conversation_id, message_id)
          VALUES (new.rowid, new.content, new.conversation_id, new.id);
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS messages_fts_ad
        AFTER DELETE ON messages BEGIN
          DELETE FROM messages_fts WHERE rowid = old.rowid;
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS messages_fts_au
        AFTER UPDATE OF content, conversation_id, id, status ON messages
        WHEN new.status <> 'streaming'
          AND (old.content IS NOT new.content
            OR old.conversation_id IS NOT new.conversation_id
            OR old.id IS NOT new.id
            OR old.status IS NOT new.status)
        BEGIN
          DELETE FROM messages_fts WHERE rowid = old.rowid;
          INSERT INTO messages_fts(rowid, content, conversation_id, message_id)
          VALUES (new.rowid, new.content, new.conversation_id, new.id);
        END
      ''');

      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM messages_fts',
      );
      final count = countRows.first['c'] as int? ?? 0;
      if (count == 0) {
        await db.execute('''
          INSERT INTO messages_fts(rowid, content, conversation_id, message_id)
          SELECT rowid, content, conversation_id, id FROM messages
        ''');
      }
    } catch (_) {
      // FTS5 недоступен — поиск продолжит работать через LIKE.
    }
  }

  static String _migrationMarkerPath(String dir) =>
      p.join(dir, 'ownkey.migrated');

  static Future<void> _createConversationFts(Database db) async {
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS conversations_fts USING fts5(
          title,
          preview,
          conversation_id UNINDEXED,
          tokenize = 'unicode61'
        )
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS conversations_fts_ai
        AFTER INSERT ON conversations BEGIN
          INSERT INTO conversations_fts(rowid, title, preview, conversation_id)
          VALUES (new.rowid, new.title, new.preview, new.id);
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS conversations_fts_ad
        AFTER DELETE ON conversations BEGIN
          DELETE FROM conversations_fts WHERE rowid = old.rowid;
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS conversations_fts_au
        AFTER UPDATE OF title, preview, id ON conversations
        BEGIN
          DELETE FROM conversations_fts WHERE rowid = old.rowid;
          INSERT INTO conversations_fts(rowid, title, preview, conversation_id)
          VALUES (new.rowid, new.title, new.preview, new.id);
        END
      ''');

      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM conversations_fts',
      );
      final count = countRows.first['c'] as int? ?? 0;
      if (count == 0) {
        await db.execute('''
          INSERT INTO conversations_fts(rowid, title, preview, conversation_id)
          SELECT rowid, title, preview, id FROM conversations
        ''');
      }
    } catch (_) {
      // FTS5 недоступен — поиск по заголовку останется на LIKE.
    }
  }

  static Future<void> _migratePlaintextToEncrypted({
    required String dir,
    required String path,
    required String password,
  }) async {
    final backupPath = p.join(dir, 'ownkey.plaintext.db');
    final markerFile = File(_migrationMarkerPath(dir));
    await _moveDatabaseFiles(path, backupPath);

    plain.Database? plainDb;
    Database? encryptedDb;
    try {
      // Открываем старую базу системным SQLite и применяем все миграции.
      plainDb = await plain.openDatabase(
        backupPath,
        version: schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
      final conversations = await plainDb.query('conversations');

      encryptedDb = await openDatabase(
        path,
        password: password,
        version: schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
      await encryptedDb.transaction((txn) async {
        for (final row in conversations) {
          await txn.insert('conversations', row);
        }
      });

      // Сообщения копируем пачками: большой архив не должен одновременно
      // занимать всю память телефона.
      const batchSize = 500;
      var offset = 0;
      while (true) {
        final batch = await plainDb.query(
          'messages',
          orderBy: 'rowid ASC',
          limit: batchSize,
          offset: offset,
        );
        if (batch.isEmpty) break;
        await encryptedDb.transaction((txn) async {
          for (final row in batch) {
            await txn.insert('messages', row);
          }
        });
        offset += batch.length;
      }
      await plainDb.close();
      plainDb = null;
      await encryptedDb.close();
      encryptedDb = null;

      // Маркер успешной миграции. Если приложение упадёт до удаления
      // резервной копии, следующий запуск поймёт, что копия уже не нужна.
      await markerFile.writeAsString('1', flush: true);
      await _deleteDatabaseFiles(backupPath);
      if (!await File(backupPath).exists()) {
        try {
          await markerFile.delete();
        } catch (_) {}
      }
    } catch (_) {
      if (plainDb != null) await plainDb.close();
      if (encryptedDb != null) await encryptedDb.close();
      await _deleteDatabaseFiles(path);
      try {
        if (await markerFile.exists()) await markerFile.delete();
      } catch (_) {}

      // Не оставляем историю в открытом виде, если её можно упаковать в
      // зашифрованный recovery-файл. При следующем запуске он станет
      // основной БД.
      final quarantined = await _quarantinePlaintextBackup(
        dir: dir,
        backupPath: backupPath,
        password: password,
      );
      if (!quarantined) {
        // Последний шанс сохранить данные, если шифрование невозможно.
        await _moveDatabaseFiles(backupPath, path);
      }
      rethrow;
    }
  }

  /// Пытается превратить plaintext-резервную копию в зашифрованный
  /// recovery-файл. При успехе plaintext-копия удаляется.
  static Future<bool> _quarantinePlaintextBackup({
    required String dir,
    required String backupPath,
    required String password,
  }) async {
    final recoveryPath = p.join(dir, 'ownkey.recovery.db');
    plain.Database? source;
    Database? target;
    try {
      source = await plain.openDatabase(
        backupPath,
        version: schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
      final conversations = await source.query('conversations');

      target = await openDatabase(
        recoveryPath,
        password: password,
        version: schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
      await target.transaction((txn) async {
        for (final row in conversations) {
          await txn.insert('conversations', row);
        }
      });

      // Большой архив копируем страницами, а не одним query('messages').
      const batchSize = 500;
      var offset = 0;
      while (true) {
        final batch = await source.query(
          'messages',
          orderBy: 'rowid ASC',
          limit: batchSize,
          offset: offset,
        );
        if (batch.isEmpty) break;
        await target.transaction((txn) async {
          for (final row in batch) {
            await txn.insert('messages', row);
          }
        });
        offset += batch.length;
      }
      await source.close();
      source = null;
      await target.close();
      target = null;
      await _deleteDatabaseFiles(backupPath);
      return !await File(backupPath).exists();
    } catch (_) {
      if (source != null) await source.close();
      if (target != null) await target.close();
      await _deleteDatabaseFiles(recoveryPath);
      return false;
    }
  }

  static Future<bool> _isPlaintextDatabase(File file) async {
    RandomAccessFile? handle;
    try {
      handle = await file.open();
      final header = await handle.read(16);
      return header.length == 16 &&
          String.fromCharCodes(header) == 'SQLite format 3\u0000';
    } catch (_) {
      return false;
    } finally {
      await handle?.close();
    }
  }

  static Future<void> _moveDatabaseFiles(String from, String to) async {
    for (final suffix in _databaseSuffixes) {
      final source = File('$from$suffix');
      if (!await source.exists()) continue;
      final target = File('$to$suffix');
      if (await target.exists()) await target.delete();
      await source.rename(target.path);
    }
  }

  static Future<void> _deleteDatabaseFiles(String path) async {
    for (final suffix in _databaseSuffixes) {
      final file = File('$path$suffix');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }
}
