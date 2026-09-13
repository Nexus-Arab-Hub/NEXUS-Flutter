import 'package:flutter/foundation.dart';

import '../app_database.dart';
import '../models/message_row.dart';
import 'package:sqflite/sqflite.dart';
import 'asset_cache_dao.dart';

class MessagesDao {
  const MessagesDao();

  String _now() => DateTime.now().toUtc().toIso8601String();

  /// Always stored as status = PENDING and seq_id = NULL, regardless of
  /// what the passed-in row contains, since a message that hasn't been
  /// acknowledged by the server cannot have a real seq_id yet.
  Future<void> insertPendingMessage(MessageRow message) async {
    final db = await AppDatabase.instance.database;
    final map = message.toMap();
    map['status'] = 'PENDING';
    map['seq_id'] = null;
    await db.insert('messages', map);
  }

  Future<void> markMessageSent(String localId, int seqId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'seq_id': seqId, 'status': 'SENT', 'updated_at': _now()},
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  Future<void> markMessageFailed(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'status': 'FAILED', 'updated_at': _now()},
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  /// A message arriving from the server (PUSH_MESSAGE / BATCH_PUSH) is
  /// fully authoritative, including its own updated_at, so the whole row
  /// is safe to replace by local_id.
  Future<void> upsertIncomingMessage(MessageRow message) async {
    final db = await AppDatabase.instance.database;
    debugPrint('CHAT_DIAG: UPSERT INCOMING MESSAGE START id=${message.localId}');
    await db.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    debugPrint('CHAT_DIAG: UPSERT INCOMING MESSAGE SUCCESS');
  }

  /// Server-acknowledged messages first, ordered by seq_id ascending, then
  /// pending messages (seq_id is NULL) ordered by created_at. SQLite sorts
  /// NULL first on "ORDER BY seq_id ASC" by default, so a CASE is used to
  /// push pending messages to the end instead.
  Future<List<MessageRow>> getMessagesForConversation(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'CASE WHEN seq_id IS NULL THEN 1 ELSE 0 END ASC, seq_id ASC, created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  Future<List<MessageRow>> getPendingMessages(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: "conversation_id = ? AND status = 'PENDING'",
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// Used for tombstones coming back from BATCH_PUSH. Any asset that was
  /// only referenced by these messages is cleaned up afterwards.
  Future<void> deleteMessagesBySeqIds(String conversationId, List<int> seqIds) async {
    if (seqIds.isEmpty) return;
    final db = await AppDatabase.instance.database;
    final placeholders = List.filled(seqIds.length, '?').join(', ');

    final assetRows = await db.query(
      'messages',
      columns: ['asset_id'],
      where: 'conversation_id = ? AND asset_id IS NOT NULL AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...seqIds],
      distinct: true,
    );
    final assetIds = assetRows.map((row) => row['asset_id'] as String).toSet();

    await db.delete(
      'messages',
      where: 'conversation_id = ? AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...seqIds],
    );

    const assetCacheDao = AssetCacheDao();
    for (final assetId in assetIds) {
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
  }

  Future<void> deleteMessage(String localId) async {
    final db = await AppDatabase.instance.database;

    final rows = await db.query(
      'messages',
      columns: ['asset_id'],
      where: 'local_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    final assetId = rows.isNotEmpty ? rows.first['asset_id'] as String? : null;

    await db.delete('messages', where: 'local_id = ?', whereArgs: [localId]);

    if (assetId != null) {
      const assetCacheDao = AssetCacheDao();
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
  }
}
