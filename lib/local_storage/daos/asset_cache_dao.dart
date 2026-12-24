import 'dart:io';

import '../app_database.dart';
import '../models/asset_cache_row.dart';

class AssetCacheDao {
  const AssetCacheDao();

  /// Insert or update asset metadata (file_name/mime_type/size_bytes).
  /// local_path and download_state are managed only by
  /// markDownloading/markDownloaded/markFailed, so a metadata refresh must
  /// not overwrite them back to null/NOT_DOWNLOADED for an asset that was
  /// already downloaded.
  Future<void> upsertAssetMetadata(AssetCacheRow asset) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'asset_cache',
      where: 'asset_id = ?',
      whereArgs: [asset.assetId],
      limit: 1,
    );

    if (existing.isEmpty) {
      await db.insert('asset_cache', asset.toMap());
    } else {
      await db.update(
        'asset_cache',
        {
          'file_name': asset.fileName,
          'mime_type': asset.mimeType,
          'size_bytes': asset.sizeBytes,
          'fetched_at': asset.fetchedAt,
          if (asset.pixelWidth != null) 'pixel_width': asset.pixelWidth,
          if (asset.pixelHeight != null) 'pixel_height': asset.pixelHeight,
        },
        where: 'asset_id = ?',
        whereArgs: [asset.assetId],
      );
    }
  }

  Future<AssetCacheRow?> getAssetCache(String assetId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'asset_cache',
      where: 'asset_id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AssetCacheRow.fromMap(rows.first);
  }

  /// [getAssetCache] for many assets in one read, by asset id.
  Future<Map<String, AssetCacheRow>> getAssetCaches(
    Iterable<String> assetIds,
  ) async {
    final ids = assetIds.where((id) => id.isNotEmpty).toSet().toList();
    final found = <String, AssetCacheRow>{};
    if (ids.isEmpty) return found;
    final db = await AppDatabase.instance.database;
    // SQLite limits the parameters of one query.
    for (var i = 0; i < ids.length; i += 500) {
      final some = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await db.query(
        'asset_cache',
        where: 'asset_id IN (${List.filled(some.length, '?').join(', ')})',
        whereArgs: some,
      );
      for (final row in rows.map(AssetCacheRow.fromMap)) {
        found[row.assetId] = row;
      }
    }
    return found;
  }

  Future<void> saveDimensions(String assetId, int width, int height) async {
    if (width <= 0 || height <= 0) return;
    final db = await AppDatabase.instance.database;
    await db.update(
      'asset_cache',
      {'pixel_width': width, 'pixel_height': height},
      where: 'asset_id = ?',
      whereArgs: [assetId],
    );
  }

  Future<void> markDownloading(String assetId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'asset_cache',
      {'download_state': 'DOWNLOADING'},
      where: 'asset_id = ?',
      whereArgs: [assetId],
    );
  }

  Future<void> markDownloaded(String assetId, String localPath) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'asset_cache',
      {'local_path': localPath, 'download_state': 'DOWNLOADED'},
      where: 'asset_id = ?',
      whereArgs: [assetId],
    );
  }

  Future<void> markFailed(String assetId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'asset_cache',
      {'download_state': 'FAILED'},
      where: 'asset_id = ?',
      whereArgs: [assetId],
    );
  }

  /// Deletes the cached file and its asset_cache row, but only if no
  /// message and no workspace still reference this asset_id. Does nothing
  /// if the asset is still referenced, or if there is no cached row for it.
  Future<void> cleanupOrphanedAsset(String assetId) async {
    final db = await AppDatabase.instance.database;

    final stillReferencedByMessage = await db.query(
      'messages',
      where: 'asset_id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (stillReferencedByMessage.isNotEmpty) return;

    final stillReferencedByWorkspace = await db.query(
      'workspace_asset_cache',
      where: 'asset_id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (stillReferencedByWorkspace.isNotEmpty) return;

    final rows = await db.query(
      'asset_cache',
      where: 'asset_id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty) return;

    final localPath = rows.first['local_path'] as String?;
    if (localPath != null) {
      final file = File(localPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {
          // File may already be gone; nothing more to do here.
        }
      }
    }

    await db.delete('asset_cache', where: 'asset_id = ?', whereArgs: [assetId]);
  }
}
