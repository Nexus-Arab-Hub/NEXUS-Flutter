import 'package:sqflite/sqflite.dart';

import '../../models/chat_models.dart';
import '../app_database.dart';
import '../models/message_row.dart';
import 'asset_cache_dao.dart';

class MessagesDao {
  const MessagesDao();

  String _now() => DateTime.now().toUtc().toIso8601String();

  /// Always stored as status = PENDING and seq_id = NULL, regardless of
  /// what the passed-in row contains, since a message that hasn't been
  /// acknowledged by the server cannot have a real seq_id yet.
  Future<void> insertPendingMessage(MessageRow message) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'messages',
      columns: ['status', 'duration_ms'],
      where: 'local_id = ?',
      whereArgs: [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty && existing.first['status'] != 'FAILED') {
      // Row already exists and isn't FAILED (e.g. SENT/DELIVERED/READ) —
      // do not clobber it back to PENDING. This can happen if a retry is
      // triggered for a message whose ACK arrived just before the retry.
      return;
    }

    final map = message.toMap();
    map['status'] = 'PENDING';
    map['seq_id'] = null;
    // A retry of a FAILED row replaces it wholesale
    // (ConflictAlgorithm.replace below) — never let that wipe a duration
    // that was already persisted for this local_id.
    if (map['duration_ms'] == null &&
        existing.isNotEmpty &&
        existing.first['duration_ms'] != null) {
      map['duration_ms'] = existing.first['duration_ms'];
    }
    await db.insert(
      'messages',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<MessageRow?> getMessageByLocalId(String localId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: 'local_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MessageRow.fromMap(rows.first);
  }

  /// Allowed starting statuses: PENDING (normal path), SENT (idempotent
  /// duplicate SEND_ACK), and FAILED. FAILED is included so that a message
  /// wrongly marked FAILED by an unreliable SEND_ACK signal can still be
  /// corrected once a later, authoritative SEND_ACK confirms a seq_id —
  /// proof the server actually accepted the message. DELIVERED/READ are
  /// deliberately excluded so a stale or duplicate SEND_ACK can never
  /// regress a message that has already advanced further.
  ///
  /// If a [readWatermark] or [deliveredWatermark] is provided and already
  /// covers [seqId] (e.g. because MESSAGE_DELIVERED or MESSAGE_READ arrived
  /// before SEND_ACK), the message immediately advances to READ or
  /// DELIVERED instead of staying stuck at SENT.
  Future<void> markMessageSent(
    String localId,
    int seqId, {
    int? deliveredWatermark,
    int? readWatermark,
  }) async {
    final db = await AppDatabase.instance.database;
    var targetStatus = 'SENT';
    if (readWatermark != null && seqId <= readWatermark) {
      targetStatus = 'READ';
    } else if (deliveredWatermark != null && seqId <= deliveredWatermark) {
      targetStatus = 'DELIVERED';
    }

    await db.update(
      'messages',
      {'seq_id': seqId, 'status': targetStatus, 'updated_at': _now()},
      where: 'local_id = ? AND status IN (?, ?, ?)',
      whereArgs: [localId, 'PENDING', 'SENT', 'FAILED'],
    );
  }

  /// Backfills seq_id for an own-message row only if it currently has
  /// none, and advances status to SENT if it was still PENDING **or**
  /// FAILED. FAILED is included here because a SEND_ACK "FAILED" signal
  /// has been observed not to reliably mean the message was rejected: the
  /// message can still be persisted and fanned out by the backend, and an
  /// echo of it arriving here (via PUSH_MESSAGE or a SYNC_CONVERSATION
  /// replay) is direct proof of that. Without recovering from FAILED, a
  /// message wrongly marked failed by a bad SEND_ACK could never be
  /// corrected even though it demonstrably reached the recipient. Never
  /// overwrites an existing seq_id or touches DELIVERED/READ rows, so a
  /// replay can never regress a message's already-advanced status.
  Future<void> backfillSeqIdIfMissing(String localId, int? seqId) async {
    if (seqId == null) return;
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'seq_id': seqId, 'status': 'SENT', 'updated_at': _now()},
      where: 'local_id = ? AND seq_id IS NULL AND status IN (?, ?)',
      whereArgs: [localId, 'PENDING', 'FAILED'],
    );
  }

  /// Safely persists an own message returned by server sync (SYNC_CONVERSATION
  /// or BATCH_PUSH) or a server push echo. If the message was already present
  /// locally (e.g. sent from this device as PENDING), backfills seq_id and
  /// advances status to at least SENT (or DELIVERED/READ if watermarks match)
  /// without regressing already-advanced states. If the message does not exist
  /// locally (e.g. sent from another device, or app reinstalled/cache cleared),
  /// inserts it so it is never dropped from the local chat history.
  Future<void> upsertOwnSyncedMessage(
    MessageRow message, {
    int? deliveredWatermark,
    int? readWatermark,
  }) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'messages',
      columns: ['status', 'seq_id'],
      where: 'local_id = ?',
      whereArgs: [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final currentStatus = existing.first['status'] as String? ?? 'SENT';
      if (currentStatus == 'PENDING' || currentStatus == 'FAILED') {
        var targetStatus = 'SENT';
        final seq = message.seqId ?? existing.first['seq_id'] as int?;
        if (seq != null) {
          if (readWatermark != null && seq <= readWatermark) {
            targetStatus = 'READ';
          } else if (deliveredWatermark != null && seq <= deliveredWatermark) {
            targetStatus = 'DELIVERED';
          }
        }
        await db.update(
          'messages',
          {
            if (message.seqId != null) 'seq_id': message.seqId,
            'status': targetStatus,
            'updated_at': _now(),
          },
          where: 'local_id = ?',
          whereArgs: [message.localId],
        );
      } else if (existing.first['seq_id'] == null && message.seqId != null) {
        await db.update(
          'messages',
          {'seq_id': message.seqId, 'updated_at': _now()},
          where: 'local_id = ?',
          whereArgs: [message.localId],
        );
      }
      return;
    }

    final map = message.toMap();
    var targetStatus = 'SENT';
    if (message.seqId != null) {
      if (readWatermark != null && message.seqId! <= readWatermark) {
        targetStatus = 'READ';
      } else if (deliveredWatermark != null &&
          message.seqId! <= deliveredWatermark) {
        targetStatus = 'DELIVERED';
      }
    }
    map['status'] = targetStatus;
    await db.insert(
      'messages',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Only downgrades a PENDING message to FAILED, and only when it has no
  /// seq_id yet.
  Future<void> markMessageFailed(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'status': 'FAILED', 'updated_at': _now()},
      where: 'local_id = ? AND status = ? AND seq_id IS NULL',
      whereArgs: [localId, 'PENDING'],
    );
  }

  /// Persists the client-owned voice duration (milliseconds) for a
  /// message — written at send time (recording timer) or after computing
  /// it from locally cached audio bytes. Deliberately does not touch
  /// updated_at: learning a duration is not a message modification, and
  /// updated_at feeds conversation preview timestamps.
  Future<void> updateMessageDuration(String localId, int durationMs) async {
    if (durationMs <= 0) return;
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'duration_ms': durationMs},
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  /// Bulk-advances the CALLER'S OWN messages (sender_id = [senderId]) in
  /// [conversationId] up to [seqId] from SENT to DELIVERED.
  Future<int> markMessagesDelivered(
    String conversationId,
    int seqId,
    String senderId,
  ) async {
    final db = await AppDatabase.instance.database;
    return db.update(
      'messages',
      {'status': 'DELIVERED', 'updated_at': _now()},
      where: 'conversation_id = ? AND sender_id = ? AND seq_id IS NOT NULL '
          'AND seq_id <= ? AND status IN (?, ?)',
      whereArgs: [conversationId, senderId, seqId, 'SENT', 'FAILED'],
    );
  }

  /// Bulk-advances the CALLER'S OWN messages (sender_id = [senderId]) in
  /// [conversationId] up to [seqId] to READ.
  Future<int> markMessagesRead(
    String conversationId,
    int seqId,
    String senderId,
  ) async {
    final db = await AppDatabase.instance.database;
    return db.update(
      'messages',
      {'status': 'READ', 'updated_at': _now()},
      where: 'conversation_id = ? AND sender_id = ? AND seq_id IS NOT NULL '
          'AND seq_id <= ? AND status IN (?, ?, ?)',
      whereArgs: [
        conversationId,
        senderId,
        seqId,
        'SENT',
        'DELIVERED',
        'FAILED',
      ],
    );
  }

  /// A message arriving from the server (PUSH_MESSAGE / BATCH_PUSH) for
  /// another sender. Safely preserves local status to ensure monotonic
  /// progression.
  Future<void> upsertIncomingMessage(MessageRow message) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'messages',
      columns: ['status'],
      where: 'local_id = ?',
      whereArgs: [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final currentStatus =
          parseChatMessageStatus(existing.first['status'] as String?);
      final incomingStatus = parseChatMessageStatus(message.status);
      final merged = mergeChatMessageStatus(currentStatus, incomingStatus);

      final map = message.toMap();
      map['status'] = merged.backendValue;
      // Server-synced rows carry no duration (the backend contract has no
      // such field) — a BATCH_PUSH replay must never overwrite a locally
      // persisted/computed duration with NULL.
      if (map['duration_ms'] == null) {
        map.remove('duration_ms');
      }
      await db.update(
        'messages',
        map,
        where: 'local_id = ?',
        whereArgs: [message.localId],
      );
      return;
    }

    await db.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Server-acknowledged messages first, ordered by seq_id ascending, then
  /// pending messages ordered by created_at.
  Future<List<MessageRow>> getMessagesForConversation(
    String conversationId,
  ) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy:
          'CASE WHEN seq_id IS NULL THEN 1 ELSE 0 END ASC, seq_id ASC, created_at ASC',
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

  /// All still-PENDING rows across every conversation, oldest first — the
  /// reconnect outbox source (SEND_BATCH, contract §6.1/§14.6). Re-sending
  /// these with their original local_ids is idempotent server-side
  /// (message_processed:<local_id>, 24h TTL).
  Future<List<MessageRow>> getAllPendingMessages() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: "status = 'PENDING'",
      orderBy: 'created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// Returns the latest message for each conversation.
  Future<Map<String, MessageRow>> getLatestMessagesForConversations(
    List<String> conversationIds,
  ) async {
    if (conversationIds.isEmpty) return {};
    final db = await AppDatabase.instance.database;
    final placeholders = List.filled(conversationIds.length, '?').join(', ');

    final rows = await db.query(
      'messages',
      where: 'conversation_id IN ($placeholders)',
      whereArgs: conversationIds,
      orderBy: 'conversation_id ASC, '
          'CASE WHEN seq_id IS NULL THEN 1 ELSE 0 END ASC, '
          'seq_id ASC, created_at ASC',
    );

    final latest = <String, MessageRow>{};
    for (final row in rows) {
      final message = MessageRow.fromMap(row);
      latest[message.conversationId] = message;
    }
    return latest;
  }

  /// Handles tombstones from MESSAGE_DELETED and BATCH_PUSH.deleted_seq_ids.
  ///
  /// Important:
  /// This intentionally does NOT hard-delete the row. It preserves the
  /// original local_id / conversation_id / sender_id / seq_id / created_at
  /// so the UI can keep the message in its chronological position and render
  /// "This message was deleted" after reopening the conversation.
  ///
  /// The original content and attachment reference are cleared so deleted
  /// images, PDFs, voice notes, and other files are no longer visible.
  Future<void> deleteMessagesBySeqIds(
    String conversationId,
    List<int> seqIds,
  ) async {
    if (seqIds.isEmpty) return;

    final normalizedSeqIds = seqIds.toSet().toList();
    final db = await AppDatabase.instance.database;
    final placeholders = List.filled(normalizedSeqIds.length, '?').join(', ');

    final assetRows = await db.query(
      'messages',
      columns: ['asset_id'],
      where:
          'conversation_id = ? AND asset_id IS NOT NULL AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...normalizedSeqIds],
    );

    final assetIds = assetRows
        .map((row) => row['asset_id']?.toString() ?? '')
        .where((assetId) => assetId.trim().isNotEmpty)
        .toSet();

    await db.update(
      'messages',
      {
        'text': '',
        'asset_id': null,
        'reply_to_seq_id': null,
        'status': 'DELETED',
        'updated_at': _now(),
      },
      where: 'conversation_id = ? AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...normalizedSeqIds],
    );

    const assetCacheDao = AssetCacheDao();
    for (final assetId in assetIds) {
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
  }

  /// Hard-deletes a local row by local_id.
  ///
  /// This is still useful for local-only cleanup flows, such as removing an
  /// unsent/failed local draft. Server-confirmed message deletion by seq_id
  /// should use [deleteMessagesBySeqIds], which keeps a deleted placeholder.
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

  /// Count of messages from other members, per conversation, with
  /// seq_id > the caller's last_read_seq_id for that conversation.
  Future<Map<String, int>> getUnreadCounts(
    Map<String, int> conversationLastReadSeqIds,
    String currentUserId,
  ) async {
    if (conversationLastReadSeqIds.isEmpty) return {};
    final db = await AppDatabase.instance.database;
    final result = <String, int>{};

    for (final entry in conversationLastReadSeqIds.entries) {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) as cnt FROM messages '
        'WHERE conversation_id = ? AND sender_id != ? '
        'AND seq_id IS NOT NULL AND seq_id > ? AND status != ?',
        [entry.key, currentUserId, entry.value, 'DELETED'],
      );
      result[entry.key] = Sqflite.firstIntValue(rows) ?? 0;
    }
    return result;
  }
}
