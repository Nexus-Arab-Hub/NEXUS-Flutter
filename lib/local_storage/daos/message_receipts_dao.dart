import 'package:sqflite/sqflite.dart';

import '../app_database.dart';

/// Persistence for per-member delivery/read receipts (message_receipts).
///
/// Backend receipt state is cursor-based per member: a MESSAGE_DELIVERED or
/// MESSAGE_READ frame with seq_id S means that member (sender_id on the
/// frame) has delivered/read EVERYTHING up to S. Recording that cursor as
/// per-message rows for the current user's own messages lets the UI derive
/// an aggregate status per message without a server round-trip.
class MessageReceiptsDao {
  const MessageReceiptsDao();

  String _now() => DateTime.now().toUtc().toIso8601String();

  /// Records that [memberId] has DELIVERED every message the current user
  /// ([ownSenderId]) sent in [conversationId] up to and including [upToSeqId].
  ///
  /// Receipts are only stored for the current user's own messages — the only
  /// place the UI derives a display status from receipts. INSERT OR IGNORE
  /// (PK: conversation_id+seq_id+user_id) keeps replays/reconnects
  /// idempotent.
  Future<void> markDeliveredByMember({
    required String conversationId,
    required int upToSeqId,
    required String memberId,
    required String ownSenderId,
  }) async {
    // A receipt is another member's: never one keyed by the sender.
    if (conversationId.trim().isEmpty ||
        upToSeqId <= 0 ||
        memberId.trim().isEmpty ||
        ownSenderId.trim().isEmpty ||
        memberId == ownSenderId) {
      return;
    }

    final db = await AppDatabase.instance.database;

    await db.transaction(
      (txn) => markDeliveredByMemberTx(
        executor: txn,
        conversationId: conversationId,
        upToSeqId: upToSeqId,
        memberId: memberId,
        ownSenderId: ownSenderId,
      ),
    );
  }

  /// [markDeliveredByMember] inside the caller's transaction (e.g. a whole
  /// sync page). Forward-only: rows are inserted with INSERT OR IGNORE and
  /// only a missing delivered_at is filled, so a delayed or duplicate cursor
  /// can never clear or move back a receipt, and read_at is never touched.
  Future<void> markDeliveredByMemberTx({
    required DatabaseExecutor executor,
    required String conversationId,
    required int upToSeqId,
    required String memberId,
    required String ownSenderId,
  }) async {
    if (conversationId.trim().isEmpty ||
        upToSeqId <= 0 ||
        memberId.trim().isEmpty ||
        ownSenderId.trim().isEmpty ||
        memberId == ownSenderId) {
      return;
    }

    final now = _now();
    await executor.rawInsert(
      'INSERT OR IGNORE INTO message_receipts '
      '(conversation_id, seq_id, user_id, delivered_at) '
      'SELECT conversation_id, seq_id, ?, ? FROM messages '
      'WHERE conversation_id = ? AND sender_id = ? '
      'AND seq_id IS NOT NULL AND seq_id <= ? AND status != ?',
      [memberId, now, conversationId, ownSenderId, upToSeqId, 'DELETED'],
    );
    await executor.rawUpdate(
      'UPDATE message_receipts SET delivered_at = ? '
      'WHERE conversation_id = ? AND user_id = ? '
      'AND seq_id <= ? AND delivered_at IS NULL',
      [now, conversationId, memberId, upToSeqId],
    );
  }

  /// Records that [memberId] has READ every message the current user sent up
  /// to and including [upToSeqId].
  ///
  /// Enforces the invariant: read_at != NULL => delivered_at != NULL.
  /// Brand-new rows are inserted with delivered_at = now, read_at = now,
  /// and existing rows have read_at and delivered_at updated — both inside
  /// ONE transaction. Tombstones (status == 'DELETED') are never converted.
  Future<void> markReadByMember({
    required String conversationId,
    required int upToSeqId,
    required String memberId,
    required String ownSenderId,
  }) async {
    // The sender reading their own messages is not a read receipt.
    if (conversationId.trim().isEmpty ||
        upToSeqId <= 0 ||
        memberId.trim().isEmpty ||
        ownSenderId.trim().isEmpty ||
        memberId == ownSenderId) {
      return;
    }

    final db = await AppDatabase.instance.database;
    final now = _now();

    await db.transaction((txn) async {
      await txn.rawInsert(
        'INSERT OR IGNORE INTO message_receipts '
        '(conversation_id, seq_id, user_id, delivered_at, read_at) '
        'SELECT conversation_id, seq_id, ?, ?, ? FROM messages '
        'WHERE conversation_id = ? AND sender_id = ? '
        'AND seq_id IS NOT NULL AND seq_id <= ? AND status != ?',
        [memberId, now, now, conversationId, ownSenderId, upToSeqId, 'DELETED'],
      );
      await txn.rawUpdate(
        'UPDATE message_receipts SET read_at = ?, delivered_at = COALESCE(delivered_at, ?) '
        'WHERE conversation_id = ? AND user_id = ? '
        'AND seq_id <= ? AND (read_at IS NULL OR delivered_at IS NULL)',
        [now, now, conversationId, memberId, upToSeqId],
      );
    });
  }

  /// Atomically:
  /// 1. Updates conversation_members.last_read_seq_id monotonically
  /// 2. Records per-message read receipt in message_receipts (enforcing read => delivered)
  /// 3. Computes canonical watermark from conversation_members
  /// 4. Updates messages status to READ up to watermark (never touching DELETED rows)
  Future<int> applyMemberReadReceiptTransaction({
    required String conversationId,
    required String memberId,
    required int seqId,
    required String ownSenderId,
  }) async {
    if (conversationId.trim().isEmpty ||
        memberId.trim().isEmpty ||
        seqId <= 0 ||
        ownSenderId.trim().isEmpty) {
      return 0;
    }

    final db = await AppDatabase.instance.database;
    final now = _now();
    var watermark = 0;

    await db.transaction((txn) async {
      // 1. Advance cumulative cursor in conversation_members
      await txn.update(
        'conversation_members',
        {'last_read_seq_id': seqId},
        where: 'conversation_id = ? AND user_id = ? AND last_read_seq_id < ?',
        whereArgs: [conversationId, memberId, seqId],
      );

      // 2-3. Receipt rows record OTHER members reading the sender's
      // messages: the sender's own read cursor (moved above) never becomes
      // a receipt on their own messages.
      if (memberId != ownSenderId) {
        // 2. Insert missing receipt rows (read_at != null => delivered_at != null)
        await txn.rawInsert(
          'INSERT OR IGNORE INTO message_receipts '
          '(conversation_id, seq_id, user_id, delivered_at, read_at) '
          'SELECT conversation_id, seq_id, ?, ?, ? FROM messages '
          'WHERE conversation_id = ? AND sender_id = ? '
          'AND seq_id IS NOT NULL AND seq_id <= ? AND status != ?',
          [memberId, now, now, conversationId, ownSenderId, seqId, 'DELETED'],
        );

        // 3. Update existing receipt rows ensuring both read_at and delivered_at are set
        await txn.rawUpdate(
          'UPDATE message_receipts SET read_at = ?, delivered_at = COALESCE(delivered_at, ?) '
          'WHERE conversation_id = ? AND user_id = ? '
          'AND seq_id <= ? AND (read_at IS NULL OR delivered_at IS NULL)',
          [now, now, conversationId, memberId, seqId],
        );
      }

      // 4. Calculate canonical watermark
      final audienceRows = await txn.rawQuery(
        'SELECT COUNT(*) AS cnt FROM conversation_members '
        'WHERE conversation_id = ? AND user_id != ?',
        [conversationId, ownSenderId],
      );
      final audienceSize = Sqflite.firstIntValue(audienceRows) ?? 0;

      if (audienceSize > 0) {
        final watermarkRows = await txn.rawQuery(
          'SELECT MIN(last_read_seq_id) AS min_seq '
          'FROM conversation_members '
          'WHERE conversation_id = ? AND user_id != ?',
          [conversationId, ownSenderId],
        );
        watermark = Sqflite.firstIntValue(watermarkRows) ?? 0;

        // 5. Apply watermark to messages (never touching DELETED rows)
        if (watermark > 0) {
          await txn.rawUpdate(
            'UPDATE messages SET status = ?, updated_at = ? '
            'WHERE conversation_id = ? AND sender_id = ? '
            'AND seq_id IS NOT NULL AND seq_id <= ? '
            "AND status IN ('SENT', 'DELIVERED')",
            ['READ', now, conversationId, ownSenderId, watermark],
          );
        }
      }
    });

    return watermark;
  }

  /// Materializes read receipts from a peer's read cursor (e.g. from BATCH_PUSH
  /// messages_reads or cursor sync frames) into concrete rows in message_receipts.
  ///
  /// CRITICAL INVARIANTS:
  /// - [peerUserId]: The peer/member who advanced their read cursor (reader).
  /// - [ownSenderId]: The current local authenticated user (author of outgoing messages).
  /// - ONLY inserts/updates receipts for messages where `messages.sender_id == ownSenderId`.
  ///   Peer-authored messages are NEVER touched or converted into receipts.
  /// - Enforces `read_at != NULL => delivered_at != NULL`.
  /// - Preserves tombstones (`messages.status != 'DELETED'`).
  /// - [peerUserId] == [ownSenderId] (the current user's own cursor, which
  ///   BATCH_PUSH also lists) writes nothing: reading your own messages is
  ///   not a receipt, and such a row would count toward READ.
  Future<void> translateReadCursorToReceiptsTx({
    required DatabaseExecutor executor,
    required String conversationId,
    required String peerUserId,
    required String ownSenderId,
    required int lastReadSeqId,
    String? timestamp,
  }) async {
    if (conversationId.trim().isEmpty ||
        peerUserId.trim().isEmpty ||
        ownSenderId.trim().isEmpty ||
        peerUserId == ownSenderId ||
        lastReadSeqId <= 0) {
      return;
    }

    final now = timestamp ?? _now();

    // 1. Insert missing receipts for local user's messages up to peer's read cursor
    await executor.rawInsert(
      'INSERT OR IGNORE INTO message_receipts '
      '(conversation_id, seq_id, user_id, delivered_at, read_at) '
      'SELECT conversation_id, seq_id, ?, ?, ? FROM messages '
      'WHERE conversation_id = ? AND sender_id = ? '
      'AND seq_id IS NOT NULL AND seq_id <= ? AND status != ?',
      [
        peerUserId,
        now,
        now,
        conversationId,
        ownSenderId,
        lastReadSeqId,
        'DELETED',
      ],
    );

    // 2. Update existing receipts where read_at was NULL (and ensure delivered_at is set)
    await executor.rawUpdate(
      'UPDATE message_receipts SET read_at = ?, delivered_at = COALESCE(delivered_at, ?) '
      'WHERE conversation_id = ? AND user_id = ? '
      'AND seq_id <= ? AND (read_at IS NULL OR delivered_at IS NULL)',
      [now, now, conversationId, peerUserId, lastReadSeqId],
    );
  }

  /// Furthest acked seq per member for the current user's messages in this
  /// conversation: { memberId: (deliveredUpTo, readUpTo) }.
  ///
  /// Used to compute the all-other-members aggregate watermark ("the highest
  /// seq that EVERYONE else has delivered/read") which a late SEND_ACK uses
  /// to skip a freshly acked message straight to DELIVERED/READ.
  Future<Map<String, ({int deliveredUpTo, int readUpTo})>> getMemberMaxima(
    String conversationId,
  ) async {
    final db = await AppDatabase.instance.database;

    final deliveredRows = await db.rawQuery(
      'SELECT user_id, MAX(seq_id) AS max_seq FROM message_receipts '
      'WHERE conversation_id = ? AND delivered_at IS NOT NULL '
      'GROUP BY user_id',
      [conversationId],
    );

    final readRows = await db.rawQuery(
      'SELECT user_id, MAX(seq_id) AS max_seq FROM message_receipts '
      'WHERE conversation_id = ? AND read_at IS NOT NULL '
      'GROUP BY user_id',
      [conversationId],
    );

    int maxOf(List<Map<String, Object?>> rows, String userId) {
      for (final row in rows) {
        if (row['user_id'] == userId) {
          return (row['max_seq'] as num?)?.toInt() ?? 0;
        }
      }
      return 0;
    }

    final memberIds = <String>{
      for (final row in deliveredRows) row['user_id'] as String,
      for (final row in readRows) row['user_id'] as String,
    };

    return {
      for (final memberId in memberIds)
        memberId: (
          deliveredUpTo: maxOf(deliveredRows, memberId),
          readUpTo: maxOf(readRows, memberId),
        ),
    };
  }

  /// Who has received and who has read the current user's message [seqId]
  /// in [conversationId]: { memberId: (deliveredAt, readAt) } in UTC.
  ///
  /// Receipts are cursors ("everything up to S"), so a member whose row for
  /// a LATER message exists has this one too; the time is this message's own
  /// row when there is one, otherwise the earliest later one (the moment the
  /// cursor first passed it, as far as this phone knows).
  Future<Map<String, ({DateTime? deliveredAt, DateTime? readAt})>>
  getMessageReceipts(String conversationId, int seqId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT user_id, '
      'MAX(CASE WHEN seq_id = ? THEN delivered_at END) AS own_delivered, '
      'MIN(delivered_at) AS first_delivered, '
      'MAX(CASE WHEN seq_id = ? THEN read_at END) AS own_read, '
      'MIN(read_at) AS first_read '
      'FROM message_receipts '
      'WHERE conversation_id = ? AND seq_id >= ? '
      'GROUP BY user_id',
      [seqId, seqId, conversationId, seqId],
    );
    DateTime? at(Object? own, Object? first) =>
        DateTime.tryParse(((own ?? first) ?? '').toString())?.toUtc();
    return {
      for (final row in rows)
        row['user_id'] as String: (
          deliveredAt:
              at(row['own_delivered'], row['first_delivered']) ??
              // read implies delivered
              at(row['own_read'], row['first_read']),
          readAt: at(row['own_read'], row['first_read']),
        ),
    };
  }
}
