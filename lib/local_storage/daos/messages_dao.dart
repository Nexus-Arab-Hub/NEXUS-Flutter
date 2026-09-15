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
    columns: ['status'],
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
  await db.insert('messages', map, conflictAlgorithm: ConflictAlgorithm.replace);
}

  /// Allowed starting statuses: PENDING (normal path), SENT (idempotent
  /// duplicate SEND_ACK), and FAILED. FAILED is included so that a message
  /// wrongly marked FAILED by an unreliable SEND_ACK signal can still be
  /// corrected once a later, authoritative SEND_ACK confirms a seq_id —
  /// proof the server actually accepted the message. DELIVERED/READ are
  /// deliberately excluded so a stale or duplicate SEND_ACK can never
  /// regress a message that has already advanced further.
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
        final seq = message.seqId ?? (existing.first['seq_id'] as int?);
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
      } else if (deliveredWatermark != null && message.seqId! <= deliveredWatermark) {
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
  /// seq_id yet (defense in depth: every code path that sets a seq_id also
  /// sets status in the same statement, so a PENDING row should never
  /// already have one — this just makes that invariant explicit).
  Future<void> markMessageFailed(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'status': 'FAILED', 'updated_at': _now()},
      where: 'local_id = ? AND status = ? AND seq_id IS NULL',
      whereArgs: [localId, 'PENDING'],
    );
  }

  /// Bulk-advances the CALLER'S OWN messages (sender_id = [senderId]) in
  /// [conversationId] up to [seqId] from SENT to DELIVERED. Guarded so a
  /// message already at READ can never be downgraded. FAILED messages that
  /// demonstrably have a valid seq_id are also recovered to DELIVERED.
  ///
  /// Returns the number of rows actually updated. A return value of 0
  /// means no local row matched (conversation_id, sender_id, seq_id <=,
  /// status = 'SENT') — most commonly because [senderId] does not match
  /// the sender_id the backend stamped on this device's own messages.
  /// Callers log this for diagnostics; the matching logic itself is
  /// unchanged.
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
  /// [conversationId] up to [seqId] to READ, from either SENT or
  /// DELIVERED. FAILED messages that demonstrably have a valid seq_id are
  /// also recovered to READ.
  ///
  /// Returns the number of rows actually updated (see
  /// [markMessagesDelivered] for why this matters diagnostically).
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
      whereArgs: [conversationId, senderId, seqId, 'SENT', 'DELIVERED', 'FAILED'],
    );
  }

  /// A message arriving from the server (PUSH_MESSAGE / BATCH_PUSH) for
  /// another sender. Safely preserves local status to ensure monotonic
  /// progression (e.g. never overwriting a locally READ message back to
  /// DELIVERED).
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

  /// Returns the latest message (by seq_id, falling back to created_at for
  /// still-pending messages) for each of the given conversation ids, using
  /// a single query. Used to build the chat list preview from the locally
  /// cached message history, since the backend's GET /conversations
  /// response does not include a last-message field.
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
      // Rows arrive ordered ascending within each conversation_id, so the
      // last one seen for a given id is the latest one — plain overwrite.
      latest[message.conversationId] = message;
    }
    return latest;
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

  /// Count of messages from other members, per conversation, with
  /// seq_id > the caller's last_read_seq_id for that conversation.
  /// conversationMemberSeqIds maps conversation_id -> the caller's
  /// last_read_seq_id (0 if never read / not cached yet).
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