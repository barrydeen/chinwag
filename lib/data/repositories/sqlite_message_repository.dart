import 'dart:convert';

import '../../core/interfaces/repositories.dart';
import '../../core/models/models.dart';
import '../database/app_database.dart';

/// SQLite-backed implementation of [MessageRepository].
class SqliteMessageRepository implements MessageRepository {
  SqliteMessageRepository(this._database);

  final AppDatabase _database;

  @override
  Future<List<ChatMessage>> listMessages(String conversationId) async {
    final db = await _database.database;
    final messageRows = await db.query(
      AppDatabase.tableMessages,
      where: 'conversation_id = ?',
      whereArgs: <Object?>[conversationId],
      orderBy: 'created_at ASC, rowid ASC',
    );
    if (messageRows.isEmpty) {
      return const <ChatMessage>[];
    }

    // Eagerly fetch all attachments for this conversation in a single O(1)
    // query rather than querying per message (avoids N+1 queries and SQLite
    // bind-parameter limits).
    final attachmentRows = await db.rawQuery(
      '''
      SELECT a.*
      FROM ${AppDatabase.tableAttachments} a
      INNER JOIN ${AppDatabase.tableMessages} m ON m.id = a.message_id
      WHERE m.conversation_id = ?
      ORDER BY a.created_at ASC, a.rowid ASC
      ''',
      <Object?>[conversationId],
    );

    final attachmentsByMessageId = <String, List<ChatAttachment>>{};
    for (final row in attachmentRows) {
      final attachment = ChatAttachment.fromMap(row);
      attachmentsByMessageId
          .putIfAbsent(attachment.messageId, () => <ChatAttachment>[])
          .add(attachment);
    }

    return messageRows
        .map((row) {
          final messageId = row['id']! as String;
          return ChatMessage.fromMap(
            row,
            attachments:
                attachmentsByMessageId[messageId] ?? const <ChatAttachment>[],
          );
        })
        .toList(growable: false);
  }

  @override
  Future<void> saveMessage(ChatMessage message) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      // Use UPDATE-then-INSERT so updating an existing message never triggers
      // implicit ON DELETE CASCADE side effects.
      final values = message.toMap();
      final updatedCount = await txn.update(
        AppDatabase.tableMessages,
        values,
        where: 'id = ?',
        whereArgs: <Object?>[message.id],
      );
      if (updatedCount == 0) {
        await txn.insert(AppDatabase.tableMessages, values);
      }

      await txn.delete(
        AppDatabase.tableAttachments,
        where: 'message_id = ?',
        whereArgs: <Object?>[message.id],
      );

      if (message.attachments.isNotEmpty) {
        final batch = txn.batch();
        for (final attachment in message.attachments) {
          final normalized = attachment.messageId == message.id
              ? attachment
              : attachment.copyWith(messageId: message.id);
          batch.insert(AppDatabase.tableAttachments, normalized.toMap());
        }
        await batch.commit(noResult: true);
      }
    });
  }

  @override
  Future<void> deleteMessage(String id) async {
    final db = await _database.database;
    await db.delete(
      AppDatabase.tableMessages,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> deleteMessagesFrom(
    String conversationId,
    DateTime timestamp,
  ) async {
    final db = await _database.database;
    await db.delete(
      AppDatabase.tableMessages,
      where: 'conversation_id = ? AND created_at >= ?',
      whereArgs: <Object?>[
        conversationId,
        timestamp.toUtc().millisecondsSinceEpoch,
      ],
    );
  }

  @override
  Future<List<String>> listAttachmentPathsForConversation(
    String conversationId,
  ) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT a.file_path, a.thumbnail_path, a.frame_paths_json
      FROM ${AppDatabase.tableAttachments} a
      INNER JOIN ${AppDatabase.tableMessages} m ON m.id = a.message_id
      WHERE m.conversation_id = ?
      ORDER BY a.created_at ASC, a.rowid ASC
      ''',
      <Object?>[conversationId],
    );

    final seen = <String>{};
    final paths = <String>[];

    void addIfPresent(String? path) {
      if (path != null && path.isNotEmpty && seen.add(path)) {
        paths.add(path);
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
          // Ignore malformed JSON gracefully.
        }
      }
    }

    return paths;
  }
}
