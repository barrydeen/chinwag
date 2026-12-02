import '../../core/interfaces/repositories.dart';
import '../../core/models/models.dart';
import '../database/app_database.dart';

/// SQLite-backed implementation of [EndpointRepository].
class SqliteEndpointRepository implements EndpointRepository {
  SqliteEndpointRepository(this._database);

  final AppDatabase _database;

  @override
  Future<List<EndpointConfig>> listEndpoints() async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableEndpoints,
      orderBy: 'is_default DESC, created_at ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(EndpointConfig.fromMap).toList(growable: false);
  }

  @override
  Future<EndpointConfig?> getEndpoint(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableEndpoints,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return EndpointConfig.fromMap(rows.first);
  }

  @override
  Future<EndpointConfig?> getDefaultEndpoint() async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableEndpoints,
      where: 'is_default = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return EndpointConfig.fromMap(rows.first);
  }

  @override
  Future<void> saveEndpoint(EndpointConfig endpoint) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      if (endpoint.isDefault) {
        await txn.update(
          AppDatabase.tableEndpoints,
          const <String, Object?>{'is_default': 0},
          where: 'id != ?',
          whereArgs: <Object?>[endpoint.id],
        );
      }

      // Use UPDATE-then-INSERT instead of INSERT OR REPLACE so foreign-key
      // actions (ON DELETE CASCADE on models, ON DELETE SET NULL on
      // conversations) are never triggered when updating an existing endpoint.
      final values = endpoint.toMap();
      final updatedCount = await txn.update(
        AppDatabase.tableEndpoints,
        values,
        where: 'id = ?',
        whereArgs: <Object?>[endpoint.id],
      );
      if (updatedCount == 0) {
        await txn.insert(AppDatabase.tableEndpoints, values);
      }
    });
  }

  @override
  Future<void> setDefaultEndpoint(String id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        AppDatabase.tableEndpoints,
        columns: const <String>['id'],
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1,
      );
      if (existing.isEmpty) {
        return;
      }

      await txn.update(
        AppDatabase.tableEndpoints,
        const <String, Object?>{'is_default': 0},
        where: 'id != ?',
        whereArgs: <Object?>[id],
      );
      await txn.update(
        AppDatabase.tableEndpoints,
        <String, Object?>{
          'is_default': 1,
          'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }

  @override
  Future<void> updateEndpointCapabilities(
    String id, {
    bool? supportsStreamOptions,
    bool? supportsTools,
  }) async {
    final updates = <String, Object?>{};
    if (supportsStreamOptions != null) {
      updates['supports_stream_options'] = supportsStreamOptions ? 1 : 0;
    }
    if (supportsTools != null) {
      updates['supports_tools'] = supportsTools ? 1 : 0;
    }
    if (updates.isEmpty) {
      return;
    }
    updates['updated_at'] = DateTime.now().toUtc().millisecondsSinceEpoch;

    final db = await _database.database;
    await db.update(
      AppDatabase.tableEndpoints,
      updates,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> deleteEndpoint(String id) async {
    final db = await _database.database;
    await db.delete(
      AppDatabase.tableEndpoints,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<List<ModelEntry>> listModels(String endpointId) async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableModels,
      where: 'endpoint_id = ?',
      whereArgs: <Object?>[endpointId],
      orderBy: 'display_name COLLATE NOCASE ASC, model_id COLLATE NOCASE ASC',
    );
    return rows.map(ModelEntry.fromMap).toList(growable: false);
  }

  @override
  Future<Map<String, List<ModelEntry>>> listAllModelsGrouped() async {
    final db = await _database.database;
    final rows = await db.query(
      AppDatabase.tableModels,
      orderBy:
          'endpoint_id ASC, display_name COLLATE NOCASE ASC, model_id COLLATE NOCASE ASC',
    );
    final grouped = <String, List<ModelEntry>>{};
    for (final row in rows) {
      final entry = ModelEntry.fromMap(row);
      grouped.putIfAbsent(entry.endpointId, () => <ModelEntry>[]).add(entry);
    }
    return grouped;
  }

  @override
  Future<void> addModel(ModelEntry model) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final values = model.toMap();

      final updatedById = await txn.update(
        AppDatabase.tableModels,
        values,
        where: 'id = ?',
        whereArgs: <Object?>[model.id],
      );
      if (updatedById > 0) {
        return;
      }

      // Avoid UNIQUE(endpoint_id, model_id) failure if the same model_id
      // already exists under a different row id.
      final updatedByKey = await txn.update(
        AppDatabase.tableModels,
        <String, Object?>{
          'display_name': model.displayName,
          'is_manual': model.isManual ? 1 : 0,
          'created_at': model.createdAt.toUtc().millisecondsSinceEpoch,
        },
        where: 'endpoint_id = ? AND model_id = ?',
        whereArgs: <Object?>[model.endpointId, model.modelId],
      );
      if (updatedByKey > 0) {
        return;
      }

      await txn.insert(AppDatabase.tableModels, values);
    });
  }

  @override
  Future<void> replaceFetchedModels(
    String endpointId,
    List<ModelEntry> fetchedModels,
  ) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete(
        AppDatabase.tableModels,
        where: 'endpoint_id = ? AND is_manual = 0',
        whereArgs: <Object?>[endpointId],
      );

      final preservedRows = await txn.query(
        AppDatabase.tableModels,
        columns: const <String>['id', 'model_id'],
        where: 'endpoint_id = ?',
        whereArgs: <Object?>[endpointId],
      );

      final seenIds = <String>{
        for (final row in preservedRows) row['id']! as String,
      };
      final seenModelIds = <String>{
        for (final row in preservedRows) row['model_id']! as String,
      };

      final batch = txn.batch();
      for (final entry in fetchedModels) {
        if (seenModelIds.contains(entry.modelId) ||
            seenIds.contains(entry.id)) {
          continue;
        }
        seenIds.add(entry.id);
        seenModelIds.add(entry.modelId);
        final normalized = entry.copyWith(
          endpointId: endpointId,
          isManual: false,
        );
        batch.insert(AppDatabase.tableModels, normalized.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> deleteModel(String id) async {
    final db = await _database.database;
    await db.delete(
      AppDatabase.tableModels,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }
}
