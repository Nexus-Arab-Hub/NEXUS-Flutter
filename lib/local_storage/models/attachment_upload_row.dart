class AttachmentUploadRow {
  final String localId;
  final String conversationId;
  final String filePath;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String? assetId;
  final String state;
  final int retryCount;
  final String? lastError;
  final String createdAt;
  final String updatedAt;

  const AttachmentUploadRow({
    required this.localId,
    required this.conversationId,
    required this.filePath,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    this.assetId,
    this.state = 'PENDING',
    this.retryCount = 0,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'local_id': localId,
        'conversation_id': conversationId,
        'file_path': filePath,
        'file_name': fileName,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
        'asset_id': assetId,
        'state': state,
        'retry_count': retryCount,
        'last_error': lastError,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory AttachmentUploadRow.fromMap(Map<String, Object?> map) =>
      AttachmentUploadRow(
        localId: map['local_id'] as String,
        conversationId: map['conversation_id'] as String,
        filePath: map['file_path'] as String,
        fileName: map['file_name'] as String,
        mimeType: map['mime_type'] as String,
        sizeBytes: map['size_bytes'] as int,
        assetId: map['asset_id'] as String?,
        state: map['state'] as String,
        retryCount: map['retry_count'] as int? ?? 0,
        lastError: map['last_error'] as String?,
        createdAt: map['created_at'] as String,
        updatedAt: map['updated_at'] as String,
      );
}
