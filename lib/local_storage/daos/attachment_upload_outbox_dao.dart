import 'package:sqflite/sqflite.dart';

import '../app_database.dart';
import '../models/attachment_upload_row.dart';

class AttachmentUploadOutboxDao {
  const AttachmentUploadOutboxDao();

  Future<void> upsert(AttachmentUploadRow row) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      'attachment_upload_outbox',
      row.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<AttachmentUploadRow>> getPending() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'attachment_upload_outbox',
      where: "state IN ('PENDING', 'UPLOADING', 'FAILED')",
      orderBy: 'created_at ASC',
    );
    return rows.map(AttachmentUploadRow.fromMap).toList();
  }

  Future<void> updateState(
    String localId, {
    required String state,
    String? assetId,
    String? error,
    int? retryCount,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'attachment_upload_outbox',
      {
        'state': state,
        if (assetId != null) 'asset_id': assetId,
        'last_error': error,
        if (retryCount != null) 'retry_count': retryCount,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  Future<void> remove(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.delete(
      'attachment_upload_outbox',
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }
}
