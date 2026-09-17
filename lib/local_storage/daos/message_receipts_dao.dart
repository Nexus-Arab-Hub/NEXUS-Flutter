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
  /// to and including [upToSeqId].
  ///
  /// A member cannot read a message without having received it first, so
  /// brand-new rows are inserted with delivered_at already set, and rows that
  /// previously only recorded delivery are advanced to read — both inside
  /// ONE transaction so a crash cannot leave a half-applied watermark.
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
        'SELECT conversation_id, seq_id, ?, ?, ? FROM messages '
        'WHERE conversation_id = ? AND sender_id = ? '
        'AND seq_id IS NOT NULL AND seq_id <= ?',
        [memberId, now, now, conversationId, ownSenderId, upToSeqId],
      );
      await txn.rawUpdate(
        'UPDATE message_receipts SET read_at = ? '
        'WHERE conversation_id = ? AND user_id = ? '
        'AND seq_id <= ? AND read_at IS NULL',
        [now, conversationId, memberId, upToSeqId],
      );
    });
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
