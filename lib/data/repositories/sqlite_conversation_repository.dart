import 'dart:convert';
import 'dart:io';

import '../../core/interfaces/repositories.dart';
import '../../core/models/models.dart';
import '../database/app_database.dart';

/// Optional callback invoked with local attachment file paths when a
/// conversation is deleted (matches `AttachmentStorage.deleteAttachmentFiles`).
typedef AttachmentFilesCleaner = Future<void> Function(List<String> paths);

/// SQLite-backed implementation of [ConversationRepository].
class SqliteConversationRepository implements ConversationRepository {
  SqliteConversationRepository(
    this._database, {
    this._onDeleteAttachmentFiles,
    this._deleteLocalFilesOnDelete = true,
  });

  final AppDatabase _database;
  final AttachmentFilesCleaner? _onDeleteAttachmentFiles;
  final bool _deleteLocalFilesOnDelete;

  @override
  Future<List<Conversation>> listConversations({String? searchQuery}) async {
    final db = await _database.database;
    final trimmed = searchQuery?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      final rows = await db.query(
        AppDatabase.tableConversations,
        orderBy: 'updated_at DESC, created_at DESC',
      );
      return rows.map(Conversation.fromMap).toList(growable: false);
    }

    final pattern = '%${_escapeLikePattern(trimmed.toLowerCase())}%';
    final rows = await db.rawQuery(
      '''
      SELECT c.*
      FROM ${AppDatabase.tableConversations} c
      WHERE LOWER(c.title) LIKE ? ESCAPE '\\'
         OR EXISTS (
           SELECT 1
           FROM ${AppDatabase.tableMessages} m
           WHERE m.conversation_id = c.id
             AND LOWER(m.content) LIKE ? ESCAPE '\\'
         )
      ORDER BY c.updated_at DESC, c.created_at DESC
      ''',
      <Object?>[pattern, pattern],
    );
    return rows.map(Conversation.fromMap).toList(growable: false);
  }

  @override
  Future<Conversation?> getConversation(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableConversations,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return Conversation.fromMap(rows.first);
  }

  @override
  Future<void> saveConversation(Conversation conversation) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      // Use UPDATE-then-INSERT so existing messages are never deleted by
      // ON DELETE CASCADE when updating conversation metadata.
      final values = conversation.toMap();
      final updatedCount = await txn.update(
        AppDatabase.tableConversations,
        values,
        where: 'id = ?',
        whereArgs: <Object?>[conversation.id],
      );
      if (updatedCount == 0) {
        await txn.insert(AppDatabase.tableConversations, values);
      }
    });
  }

  @override
  Future<void> updateConversationModel(
    String id, {
    required String? endpointId,
    required String? modelId,
  }) async {
    final db = await _database.database;
    await db.update(
      AppDatabase.tableConversations,
      <String, Object?>{
        'endpoint_id': endpointId,
        'model_id': modelId,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> updateConversationToolsEnabled(String id, bool enabled) async {
    final db = await _database.database;
    await db.update(
      AppDatabase.tableConversations,
      <String, Object?>{
        'tools_enabled': enabled ? 1 : 0,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> updateConversationTitle(String id, String title) async {
    final db = await _database.database;
    await db.update(
      AppDatabase.tableConversations,
      <String, Object?>{
        'title': title,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> updateFollowUps(
    String conversationId,
    List<String> suggestions,
  ) async {
    final db = await _database.database;
    final normalized = suggestions
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    await db.update(
      AppDatabase.tableConversations,
      <String, Object?>{
        'follow_ups_json': normalized.isEmpty ? null : jsonEncode(normalized),
      },
      where: 'id = ?',
      whereArgs: <Object?>[conversationId],
    );
  }

  @override
  Future<void> touchConversation(String id, DateTime updatedAt) async {
    final db = await _database.database;
    await db.update(
      AppDatabase.tableConversations,
      <String, Object?>{
        'updated_at': updatedAt.toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> deleteConversation(String id) async {
    final db = await _database.database;
    final attachmentPaths = await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT a.file_path, a.thumbnail_path, a.frame_paths_json
        FROM ${AppDatabase.tableAttachments} a
        INNER JOIN ${AppDatabase.tableMessages} m ON m.id = a.message_id
        WHERE m.conversation_id = ?
        ''',
        <Object?>[id],
      );
      final paths = _extractAttachmentPaths(rows);
      await txn.delete(
        AppDatabase.tableConversations,
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
      return paths;
    });

    if (attachmentPaths.isEmpty) {
      return;
    }

    final cleaner = _onDeleteAttachmentFiles;
    if (cleaner != null) {
      try {
        await cleaner(attachmentPaths);
      } catch (_) {
        // File cleanup is best-effort after the DB delete succeeds.
      }
      return;
    }

    if (_deleteLocalFilesOnDelete) {
      await _deleteLocalFilesSafely(attachmentPaths);
    }
  }

  static String _escapeLikePattern(String input) {
    return input
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  static List<String> _extractAttachmentPaths(
    List<Map<String, Object?>> rows,
  ) {
    final seen = <String>{};
    final result = <String>[];

    void addIfPresent(String? path) {
      if (path != null && path.isNotEmpty && seen.add(path)) {
        result.add(path);
      }
    }

    for (final row in rows) {
      addIfPresent(row['file_path'] as String?);
      addIfPresent(row['thumbnail_path'] as String?);
      final framesRaw = row['frame_paths_json'] as String?;
      if (framesRaw != null && framesRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(framesRaw);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is String) {
                addIfPresent(item);
              }
            }
          }
        } catch (_) {
          // Ignore malformed JSON during cleanup.
        }
      }
    }
    return result;
  }

  static Future<void> _deleteLocalFilesSafely(List<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Ignore already-deleted or inaccessible local files.
      }
    }
  }
}
