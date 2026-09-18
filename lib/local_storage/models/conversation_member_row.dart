class ConversationMemberRow {
  final String conversationId;
  final String userId;
  final String role;
  final String joinedAt;
  final int lastReadSeqId;
  final int lastSyncedSeqId;

  const ConversationMemberRow({
    required this.conversationId,
    required this.userId,
    required this.role,
    required this.joinedAt,
    this.lastReadSeqId = 0,
    this.lastSyncedSeqId = 0,
  });

  Map<String, Object?> toMap() => {
        'conversation_id': conversationId,
        'user_id': userId,
        'role': role,
        'joined_at': joinedAt,
        'last_read_seq_id': lastReadSeqId,
        'last_synced_seq_id': lastSyncedSeqId,
      };

  ConversationMemberRow copyWith({
    String? conversationId,
    String? userId,
    String? role,
    String? joinedAt,
    int? lastReadSeqId,
    int? lastSyncedSeqId,
  }) =>
      ConversationMemberRow(
        conversationId: conversationId ?? this.conversationId,
        userId: userId ?? this.userId,
        role: role ?? this.role,
        joinedAt: joinedAt ?? this.joinedAt,
        lastReadSeqId: lastReadSeqId ?? this.lastReadSeqId,
        lastSyncedSeqId: lastSyncedSeqId ?? this.lastSyncedSeqId,
      );

  factory ConversationMemberRow.fromMap(Map<String, Object?> map) => ConversationMemberRow(
        conversationId: map['conversation_id'] as String,
        userId: map['user_id'] as String,
        role: map['role'] as String,
        joinedAt: map['joined_at'] as String,
        lastReadSeqId: map['last_read_seq_id'] as int,
        lastSyncedSeqId: map['last_synced_seq_id'] as int,
      );
}
