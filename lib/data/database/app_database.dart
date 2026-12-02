import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Manages the local SQLite database for Chinwag.
///
/// Defaults to `<appDocumentsDir>/chinwag.db` via `sqflite` on mobile platforms.
/// For desktop/unit tests, inject a custom [DatabaseFactory] (such as
/// `databaseFactoryFfi`) and/or [databasePath], or use [AppDatabase.inMemory].
class AppDatabase {
  AppDatabase({
    this._databaseFactory,
    this._databasePath,
    this._databaseName = defaultDatabaseName,
    bool? singleInstance,
  }) : _singleInstance =
           singleInstance ?? (_databasePath != inMemoryDatabasePath);

  /// Creates an isolated in-memory database suitable for tests using
  /// `sqflite_common_ffi`.
  factory AppDatabase.inMemory({required DatabaseFactory databaseFactory}) {
    return AppDatabase(
      databaseFactory: databaseFactory,
      databasePath: inMemoryDatabasePath,
      singleInstance: false,
    );
  }

  static const int schemaVersion = 2;
  static const String defaultDatabaseName = 'chinwag.db';

  static const String tableEndpoints = 'endpoints';
  static const String tableModels = 'models';
  static const String tableConversations = 'conversations';
  static const String tableMessages = 'messages';
  static const String tableAttachments = 'attachments';
  static const String tableAppSettings = 'app_settings';

  final DatabaseFactory? _databaseFactory;
  final String? _databasePath;
  final String _databaseName;
  final bool _singleInstance;

  Database? _db;
  Future<Database>? _opening;

  /// Whether the underlying database connection is currently open.
  bool get isOpen => _db?.isOpen ?? false;

  /// Lazily opens and returns the configured SQLite [Database].
  Future<Database> get database {
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return Future<Database>.value(existing);
    }
    return _opening ??= _open().whenComplete(() {
      _opening = null;
    });
  }

  Future<Database> _open() async {
    final factory = _databaseFactory ?? databaseFactory;
    final path = await _resolveDatabasePath();
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: _singleInstance,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    _db = db;
    return db;
  }

  Future<String> _resolveDatabasePath() async {
    final explicitPath = _databasePath;
    if (explicitPath != null && explicitPath.isNotEmpty) {
      return explicitPath;
    }
    final documentsDir = await getApplicationDocumentsDirectory();
    return p.join(documentsDir.path, _databaseName);
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    // Use rawQuery instead of execute because PRAGMA journal_mode returns a row
    // and Android SQLiteDatabase.execSQL rejects statements that return rows.
    await db.rawQuery('PRAGMA journal_mode = WAL');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $tableEndpoints (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        api_key TEXT,
        is_default INTEGER NOT NULL DEFAULT 0,
        supports_stream_options INTEGER,
        supports_tools INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE $tableModels (
        id TEXT PRIMARY KEY,
        endpoint_id TEXT NOT NULL REFERENCES $tableEndpoints(id) ON DELETE CASCADE,
        model_id TEXT NOT NULL,
        display_name TEXT NOT NULL,
        is_manual INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        UNIQUE(endpoint_id, model_id)
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_models_endpoint_id
      ON $tableModels(endpoint_id)
    ''');

    await db.execute('''
      CREATE TABLE $tableConversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        endpoint_id TEXT REFERENCES $tableEndpoints(id) ON DELETE SET NULL,
        model_id TEXT,
        system_prompt TEXT,
        tools_enabled INTEGER NOT NULL DEFAULT 1,
        follow_ups_json TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_conversations_updated_at
      ON $tableConversations(updated_at DESC)
    ''');

    await db.execute('''
      CREATE TABLE $tableMessages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL REFERENCES $tableConversations(id) ON DELETE CASCADE,
        role TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        thinking_content TEXT,
        thinking_duration_ms INTEGER,
        tool_calls_json TEXT,
        tool_call_id TEXT,
        tool_name TEXT,
        endpoint_id TEXT,
        model_id TEXT,
        completion_tokens INTEGER,
        prompt_tokens INTEGER,
        generation_duration_ms INTEGER,
        tokens_per_second REAL,
        tokens_estimated INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'complete',
        error_message TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_messages_conversation_created
      ON $tableMessages(conversation_id, created_at)
    ''');

    await db.execute('''
      CREATE TABLE $tableAttachments (
        id TEXT PRIMARY KEY,
        message_id TEXT NOT NULL REFERENCES $tableMessages(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        file_name TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        file_path TEXT NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        thumbnail_path TEXT,
        extracted_text TEXT,
        page_count INTEGER,
        duration_ms INTEGER,
        frame_paths_json TEXT,
        send_raw_video INTEGER NOT NULL DEFAULT 0,
        width INTEGER,
        height INTEGER,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_attachments_message_id
      ON $tableAttachments(message_id)
    ''');

    await db.execute('''
      CREATE TABLE $tableAppSettings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final columns = await db.rawQuery(
        'PRAGMA table_info($tableConversations)',
      );
      final hasFollowUps = columns.any(
        (col) => col['name'] == 'follow_ups_json',
      );
      if (!hasFollowUps) {
        await db.execute(
          'ALTER TABLE $tableConversations ADD COLUMN follow_ups_json TEXT',
        );
      }
    }
  }

  /// Closes the underlying database connection if open.
  Future<void> close() async {
    final pending = _opening;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // Ignore open failure during close.
      }
    }
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
