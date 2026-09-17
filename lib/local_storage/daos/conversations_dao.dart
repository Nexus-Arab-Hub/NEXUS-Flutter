import '../app_database.dart';
import '../models/conversation_row.dart';
import '../models/conversation_member_row.dart';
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

  Future<void> reconcileServerConversationList(
    List<ConversationRow> conversations,
  ) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final ids = conversations.map((c) => c.id).toSet();
      for (final conversation in conversations) {
        final existing = await txn.query(
          'conversations', where: 'id = ?', whereArgs: [conversation.id], limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('conversations', conversation.toMap());
        } else {
          await txn.update('conversations', conversation.toMap(),
              where: 'id = ?', whereArgs: [conversation.id]);
        }
      }
      final existing = await txn.query('conversations', columns: ['id']);
      for (final row in existing) {
        final id = row['id'] as String;
        if (!ids.contains(id)) {
          await txn.delete('conversations', where: 'id = ?', whereArgs: [id]);
        }
      }
    });
  }

  Future<void> applyConversationSnapshot(
    ConversationRow conversation,
    List<ConversationMemberRow> members,
  ) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final existing = await txn.query('conversations', where: 'id = ?', whereArgs: [conversation.id], limit: 1);
      if (existing.isEmpty) {
        await txn.insert('conversations', conversation.toMap());
      } else {
        await txn.update('conversations', conversation.toMap(), where: 'id = ?', whereArgs: [conversation.id]);
      }
      final keep = members.map((m) => m.userId).toSet();
      for (final member in members) {
        final row = await txn.query('conversation_members', where: 'conversation_id = ? AND user_id = ?', whereArgs: [conversation.id, member.userId], limit: 1);
        if (row.isEmpty) {
          await txn.insert('conversation_members', member.toMap());
        } else {
          await txn.update('conversation_members', {'role': member.role}, where: 'conversation_id = ? AND user_id = ?', whereArgs: [conversation.id, member.userId]);
        }
      }
      final oldMembers = await txn.query('conversation_members', columns: ['user_id'], where: 'conversation_id = ?', whereArgs: [conversation.id]);
      for (final row in oldMembers) {
        final userId = row['user_id'] as String;
        if (!keep.contains(userId)) {
          await txn.delete('conversation_members', where: 'conversation_id = ? AND user_id = ?', whereArgs: [conversation.id, userId]);
        }
      }
    });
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
