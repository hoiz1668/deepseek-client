import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Локальная база: диалоги и сообщения. Всё лежит на устройстве,
/// на сервер уходят только сами запросы к модели.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'deepchat.db');
    final database = await openDatabase(
      path,
      version: 5,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE conversations (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            title_auto INTEGER NOT NULL DEFAULT 1,
            model TEXT NOT NULL,
            thinking INTEGER NOT NULL DEFAULT 1,
            effort TEXT NOT NULL DEFAULT 'high',
            web_search INTEGER NOT NULL DEFAULT 0,
            pinned INTEGER NOT NULL DEFAULT 0,
            preview TEXT NOT NULL DEFAULT '',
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
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_messages_conv ON messages(conversation_id, seq)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE conversations ADD COLUMN web_search INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE messages ADD COLUMN attachments_json TEXT',
          );
          await db.execute('ALTER TABLE messages ADD COLUMN blocks_json TEXT');
          await db.execute(
            'ALTER TABLE messages ADD COLUMN citations_json TEXT',
          );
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
          await db.execute('ALTER TABLE messages ADD COLUMN tool_results_json TEXT');
        }
      },
    );
    return AppDatabase._(database);
  }
}
