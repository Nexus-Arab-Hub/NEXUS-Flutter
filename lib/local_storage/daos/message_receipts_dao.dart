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
    if (conversationId.trim().isEmpty ||
        upToSeqId <= 0 ||
        memberId.trim().isEmpty ||
        ownSenderId.trim().isEmpty) {
      return;
    }

    final db = await AppDatabase.instance.database;

    await db.rawInsert(
      'INSERT OR IGNORE INTO message_receipts '
      '(conversation_id, seq_id, user_id, delivered_at) '
      'SELECT conversation_id, seq_id, ?, ? FROM messages '
      'WHERE conversation_id = ? AND sender_id = ? '
      'AND seq_id IS NOT NULL AND seq_id <= ?',
      [memberId, _now(), conversationId, ownSenderId, upToSeqId],
    );
  }

  /// Records that [memberId] has READ every message the current user sent up
  /// Records that [memberId] has READ every message the current user sent up
  /// to and including [upToSeqId].
  ///
  /// Brand-new rows are inserted with delivered_at = NULL (never fabricated from
  /// a read receipt), and existing rows that previously only recorded delivery
  /// have read_at updated — both inside ONE transaction.
  Future<void> markReadByMember({
    required String conversationId,
    required int upToSeqId,
    required String memberId,
    required String ownSenderId,
  }) async {
    if (conversationId.trim().isEmpty ||
        upToSeqId <= 0 ||
        memberId.trim().isEmpty ||
        ownSenderId.trim().isEmpty) {
      return;
    }

    final db = await AppDatabase.instance.database;
    final now = _now();

    await db.transaction((txn) async {
      await txn.rawInsert(
        'INSERT OR IGNORE INTO message_receipts '
        '(conversation_id, seq_id, user_id, delivered_at, read_at) '
        'SELECT conversation_id, seq_id, ?, NULL, ? FROM messages '
        'WHERE conversation_id = ? AND sender_id = ? '
        'AND seq_id IS NOT NULL AND seq_id <= ?',
        [memberId, now, conversationId, ownSenderId, upToSeqId],
      );
      await txn.rawUpdate(
        'UPDATE message_receipts SET read_at = ? '
        'WHERE conversation_id = ? AND user_id = ? '
        'AND seq_id <= ? AND read_at IS NULL',
        [now, conversationId, memberId, upToSeqId],
      );
    });
  }

  /// Atomically:
  /// 1. Updates conversation_members.last_read_seq_id monotonically
  /// 2. Records per-message read receipt in message_receipts (without fabricating delivered_at)
  /// 3. Computes canonical watermark from conversation_members
  /// 4. Updates messages status to READ up to watermark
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

      // 2. Insert missing receipt rows (with delivered_at = NULL, read_at = now)
      await txn.rawInsert(
        'INSERT OR IGNORE INTO message_receipts '
        '(conversation_id, seq_id, user_id, delivered_at, read_at) '
        'SELECT conversation_id, seq_id, ?, NULL, ? FROM messages '
        'WHERE conversation_id = ? AND sender_id = ? '
        'AND seq_id IS NOT NULL AND seq_id <= ?',
        [memberId, now, conversationId, ownSenderId, seqId],
      );

      // 3. Update existing receipt rows that had read_at IS NULL (preserving delivered_at)
      await txn.rawUpdate(
        'UPDATE message_receipts SET read_at = ? '
        'WHERE conversation_id = ? AND user_id = ? '
        'AND seq_id <= ? AND read_at IS NULL',
        [now, conversationId, memberId, seqId],
      );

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

        // 5. Apply watermark to messages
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
}
