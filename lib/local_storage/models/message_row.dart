class MessageRow {
  final String localId;
  final String conversationId;
  final String senderId;
  final int? seqId;
  final String? text;
  final String? assetId;
  final int? replyToSeqId;

  /// Client-owned voice duration in milliseconds, or null when unknown.
  /// The backend contract has no duration field, so this value never
  /// comes from the server — it is written at send time (recording
  /// timer) or after computing it from locally cached audio bytes.
  final int? durationMs;

  final String status;
  final String createdAt;
  final String updatedAt;

  const MessageRow({
    required this.localId,
    required this.conversationId,
    required this.senderId,
    this.seqId,
    this.text,
    this.assetId,
    this.replyToSeqId,
    this.durationMs,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'local_id': localId,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'seq_id': seqId,
        'text': text,
        'asset_id': assetId,
        'reply_to_seq_id': replyToSeqId,
        'duration_ms': durationMs,
        'status': status,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory MessageRow.fromMap(Map<String, Object?> map) => MessageRow(
        localId: map['local_id'] as String,
        conversationId: map['conversation_id'] as String,
        senderId: map['sender_id'] as String,
        seqId: map['seq_id'] as int?,
        text: map['text'] as String?,
        assetId: map['asset_id'] as String?,
        replyToSeqId: map['reply_to_seq_id'] as int?,
        durationMs: map['duration_ms'] as int?,
        status: map['status'] as String,
        createdAt: map['created_at'] as String,
        updatedAt: map['updated_at'] as String,
      );
}