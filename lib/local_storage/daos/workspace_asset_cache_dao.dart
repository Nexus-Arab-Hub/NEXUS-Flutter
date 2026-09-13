import 'package:sqflite/sqflite.dart';

import '../app_database.dart';
import '../models/workspace_asset_cache_row.dart';
import 'asset_cache_dao.dart';

class WorkspaceAssetCacheDao {
  const WorkspaceAssetCacheDao();

  /// All columns here (cached_at/expires_at) are meant to be fully
  /// overwritten whenever a workspace re-references this asset, so a
  /// plain replace is safe - there is no locally-managed-only column on
  /// this table.
  Future<void> upsertWorkspaceAssetReference(WorkspaceAssetCacheRow reference) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      'workspace_asset_cache',
      reference.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<WorkspaceAssetCacheRow>> getWorkspaceAssets(String workspaceId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'workspace_asset_cache',
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
    );
    return rows.map(WorkspaceAssetCacheRow.fromMap).toList();
  }

  Future<List<WorkspaceAssetCacheRow>> getExpiredWorkspaceAssets() async {
    final db = await AppDatabase.instance.database;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rows = await db.query(
      'workspace_asset_cache',
      where: 'expires_at <= ?',
      whereArgs: [nowIso],
    );
    return rows.map(WorkspaceAssetCacheRow.fromMap).toList();
  }

  Future<void> removeWorkspaceAssetReference(String workspaceId, String assetId) async {
    final db = await AppDatabase.instance.database;
    await db.delete(
      'workspace_asset_cache',
      where: 'workspace_id = ? AND asset_id = ?',
      whereArgs: [workspaceId, assetId],
    );
  }

  /// Removes every expired workspace_asset_cache reference, then, for each
  /// asset touched, deletes the cached file and asset_cache row only if
  /// nothing else references it anymore (no other workspace, no message).
  /// Meant to be called from a periodic job - this method does not
  /// schedule anything itself.
  Future<void> cleanupExpiredWorkspaceAssets() async {
    final expired = await getExpiredWorkspaceAssets();
    if (expired.isEmpty) return;

    final assetIds = <String>{};
    for (final reference in expired) {
      await removeWorkspaceAssetReference(reference.workspaceId, reference.assetId);
      assetIds.add(reference.assetId);
    }

    const assetCacheDao = AssetCacheDao();
    for (final assetId in assetIds) {
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
  }
}
