/// One member's delivery/read receipt for one server message.
///
/// Mirrors the backend's per-member receipt semantics: MESSAGE_DELIVERED and
/// MESSAGE_READ frames identify the acknowledging/reading member in their
/// sender_id field, so receipts are stored per (conversation, seq, member).
///
/// delivered_at / read_at are LOCAL observation timestamps (when the frame
/// was processed) — the backend receipt frames carry no timestamp, so these
/// values are diagnostic metadata, never authoritative server times.
class MessageReceiptRow {
  final String conversationId;
  final int seqId;
  final String userId;
  final String? deliveredAt;
  final String? readAt;

  const MessageReceiptRow({
    required this.conversationId,
    required this.seqId,
    required this.userId,
    this.deliveredAt,
    this.readAt,
  });

  Map<String, Object?> toMap() => {
        'conversation_id': conversationId,
        'seq_id': seqId,
        'user_id': userId,
        'delivered_at': deliveredAt,
        'read_at': readAt,
      };

  factory MessageReceiptRow.fromMap(Map<String, Object?> map) =>
      MessageReceiptRow(
        conversationId: map['conversation_id'] as String,
        seqId: map['seq_id'] as int,
        userId: map['user_id'] as String,
        deliveredAt: map['delivered_at'] as String?,
        readAt: map['read_at'] as String?,
      );
}

/// When one member received / read a message (UTC), null if not yet.
class MessageReceiptTimes {
  const MessageReceiptTimes({
    this.deliveredAt,
    this.readAt,
    this.deliveredInferred = false,
    this.readInferred = false,
  });

  final DateTime? deliveredAt;
  final DateTime? readAt;

  /// The time is when this phone found out, so it happened at or before it.
  final bool deliveredInferred;
  final bool readInferred;
}
