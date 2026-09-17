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
