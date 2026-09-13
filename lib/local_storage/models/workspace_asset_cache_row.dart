class WorkspaceAssetCacheRow {
  final String workspaceId;
  final String assetId;
  final String cachedAt;
  final String expiresAt;

  const WorkspaceAssetCacheRow({
    required this.workspaceId,
    required this.assetId,
    required this.cachedAt,
    required this.expiresAt,
  });

  Map<String, Object?> toMap() => {
        'workspace_id': workspaceId,
        'asset_id': assetId,
        'cached_at': cachedAt,
        'expires_at': expiresAt,
      };

  factory WorkspaceAssetCacheRow.fromMap(Map<String, Object?> map) => WorkspaceAssetCacheRow(
        workspaceId: map['workspace_id'] as String,
        assetId: map['asset_id'] as String,
        cachedAt: map['cached_at'] as String,
        expiresAt: map['expires_at'] as String,
      );
}
