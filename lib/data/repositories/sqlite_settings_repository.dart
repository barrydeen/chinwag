import 'package:sqflite/sqflite.dart';

import '../../core/interfaces/repositories.dart';
import '../../core/models/models.dart';
import '../database/app_database.dart';

/// SQLite-backed key-value implementation of [SettingsRepository].
class SqliteSettingsRepository implements SettingsRepository {
  SqliteSettingsRepository(this._database);

  final AppDatabase _database;

  @override
  Future<AppSettings> loadSettings() async {
    final db = await _database.database;
    final rows = await db.query(AppDatabase.tableAppSettings);
    if (rows.isEmpty) {
      return AppSettings.defaults;
    }

    final values = <String, String>{};
    for (final row in rows) {
      final key = row['key'] as String?;
      final value = row['value'] as String?;
      if (key != null && value != null) {
        values[key] = value;
      }
    }
    return AppSettings.fromKeyValueMap(values);
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final db = await _database.database;
    final entries = settings.toKeyValueMap();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in entries.entries) {
        batch.insert(
          AppDatabase.tableAppSettings,
          <String, Object?>{'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
