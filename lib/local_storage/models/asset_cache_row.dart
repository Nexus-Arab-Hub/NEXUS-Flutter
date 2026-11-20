class AssetCacheRow {
  final String assetId;
  final int? pixelWidth;
  final int? pixelHeight;
  final String? fileName;
  final String? mimeType;
  final int? sizeBytes;
  final String? localPath;
  final String downloadState;
  final String? fetchedAt;

  const AssetCacheRow({
    required this.assetId,
    this.pixelWidth,
    this.pixelHeight,
    this.fileName,
    this.mimeType,
    this.sizeBytes,
    this.localPath,
    this.downloadState = 'NOT_DOWNLOADED',
    this.fetchedAt,
  });

  Map<String, Object?> toMap() => {
        'asset_id': assetId,
    'pixel_width': pixelWidth,
    'pixel_height': pixelHeight,
        'file_name': fileName,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
        'local_path': localPath,
        'download_state': downloadState,
        'fetched_at': fetchedAt,
      };

  factory AssetCacheRow.fromMap(Map<String, Object?> map) => AssetCacheRow(
        assetId: map['asset_id'] as String,
    pixelWidth: map['pixel_width'] as int?,
    pixelHeight: map['pixel_height'] as int?,
        fileName: map['file_name'] as String?,
        mimeType: map['mime_type'] as String?,
        sizeBytes: map['size_bytes'] as int?,
        localPath: map['local_path'] as String?,
        downloadState: map['download_state'] as String,
        fetchedAt: map['fetched_at'] as String?,
      );
}
