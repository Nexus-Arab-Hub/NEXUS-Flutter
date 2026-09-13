import '../app_database.dart';
import '../models/conversation_row.dart';
import 'asset_cache_dao.dart';

class ConversationsDao {
  const ConversationsDao();

  /// Must not use INSERT OR REPLACE here: conversation_members and messages
  /// reference conversations(id) with ON DELETE CASCADE, and SQLite's
  /// REPLACE conflict resolution deletes the existing row before inserting
  /// the new one - which would cascade-delete every message and member for
  /// this conversation on every metadata refresh. Instead, update the
  /// existing row in place if it exists, or insert if it doesn't.
  Future<void> upsertConversation(ConversationRow conversation) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'conversations',
      where: 'id = ?',
      whereArgs: [conversation.id],
      limit: 1,
    );

    if (existing.isEmpty) {
      await db.insert('conversations', conversation.toMap());
    } else {
      await db.update(
        'conversations',
        conversation.toMap(),
        where: 'id = ?',
        whereArgs: [conversation.id],
      );
    }
  }

  Future<ConversationRow?> getConversationById(String id) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('conversations', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return ConversationRow.fromMap(rows.first);
  }

  Future<List<ConversationRow>> getAllConversations() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('conversations');
    return rows.map(ConversationRow.fromMap).toList();
  }

  /// Deletes the conversation. conversation_members and messages cascade
  /// automatically (ON DELETE CASCADE). Any asset that was only referenced
  /// by messages in this conversation is cleaned up afterwards.
  Future<void> deleteConversation(String id) async {
    final db = await AppDatabase.instance.database;

    final assetRows = await db.query(
      'messages',
      columns: ['asset_id'],
      where: 'conversation_id = ? AND asset_id IS NOT NULL',
      whereArgs: [id],
      distinct: true,
    );
    final assetIds = assetRows.map((row) => row['asset_id'] as String).toSet();

    await db.delete('conversations', where: 'id = ?', whereArgs: [id]);

    const assetCacheDao = AssetCacheDao();
    for (final assetId in assetIds) {
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
  }
}
