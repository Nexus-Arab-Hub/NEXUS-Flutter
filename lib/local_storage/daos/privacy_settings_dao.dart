import 'package:sqflite/sqflite.dart';

import '../app_database.dart';
import '../models/privacy_settings_row.dart';

class PrivacySettingsDao {
  const PrivacySettingsDao();

  Future<PrivacySettingsRow?> getSettings(String userId) async {
    if (userId.trim().isEmpty) return null;
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'privacy_settings',
      where: 'user_id = ?',
      whereArgs: [userId.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PrivacySettingsRow.fromMap(rows.first);
  }

  Future<void> upsertSettings(PrivacySettingsRow row) async {
    if (row.userId.trim().isEmpty) return;
    final db = await AppDatabase.instance.database;
    await db.insert(
      'privacy_settings',
      row.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearSettings(String userId) async {
    if (userId.trim().isEmpty) return;
    final db = await AppDatabase.instance.database;
    await db.delete(
      'privacy_settings',
      where: 'user_id = ?',
      whereArgs: [userId.trim()],
    );
  }
}
