import 'dart:typed_data';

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
  final Uint8List? voiceWaveform;

  /// Sent with "Forward" (backend `is_forwarded`).
  final bool isForwarded;

  /// Changed by its sender after it was sent (backend `is_edited`).
  final bool isEdited;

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
    this.voiceWaveform,
    this.isForwarded = false,
    this.isEdited = false,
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
    if (voiceWaveform != null) 'voice_waveform': voiceWaveform,
    // Written only when set (column default 0), like voice_waveform, so
    // rows still map onto a pre-v9 table before its upgrade runs.
    if (isForwarded) 'is_forwarded': 1,
    if (isEdited) 'is_edited': 1,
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
    voiceWaveform: map['voice_waveform'] as Uint8List?,
    isForwarded: (map['is_forwarded'] as int? ?? 0) != 0,
    isEdited: (map['is_edited'] as int? ?? 0) != 0,
    status: map['status'] as String,
    createdAt: map['created_at'] as String,
    updatedAt: map['updated_at'] as String,
  );
}
