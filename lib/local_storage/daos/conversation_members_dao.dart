import 'package:flutter/foundation.dart';
import '../app_database.dart';
import '../models/conversation_member_row.dart';

class ConversationMembersDao {
  const ConversationMembersDao();

  /// last_read_seq_id and last_synced_seq_id are local, per-device sync
  /// state - they are not part of what a roster refresh (REST/CONVERSATION_
  /// UPDATED) sends. A blind replace-the-whole-row upsert here would reset
  /// a member's read/sync position every time their role is refreshed, so
  /// only role/joined_at are overwritten; the checkpoints are only ever
  /// changed through updateLastReadSeqId/updateLastSyncedSeqId.
  Future<void> upsertMember(ConversationMemberRow member) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'conversation_members',
      where: 'conversation_id = ? AND user_id = ?',
      whereArgs: [member.conversationId, member.userId],
      limit: 1,
    );

    if (existing.isEmpty) {
      await db.insert('conversation_members', member.toMap());
    } else {
      await db.update(
        'conversation_members',
        {
          'role': member.role,
        },
        where: 'conversation_id = ? AND user_id = ?',
        whereArgs: [member.conversationId, member.userId],
      );
    }
  }

  Future<List<ConversationMemberRow>> getMembers(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'conversation_members',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
    );
    return rows.map(ConversationMemberRow.fromMap).toList();
  }

  Future<ConversationMemberRow?> getMember(String conversationId, String userId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'conversation_members',
      where: 'conversation_id = ? AND user_id = ?',
      whereArgs: [conversationId, userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ConversationMemberRow.fromMap(rows.first);
  }

  Future<void> replaceMembers(
    String conversationId,
    List<ConversationMemberRow> members,
  ) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final keep = members.map((m) => m.userId).toSet();
      for (final member in members) {
        final existing = await txn.query(
          'conversation_members',
          where: 'conversation_id = ? AND user_id = ?',
          whereArgs: [conversationId, member.userId],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('conversation_members', member.toMap());
        } else {
          await txn.update(
            'conversation_members',
            {'role': member.role},
            where: 'conversation_id = ? AND user_id = ?',
            whereArgs: [conversationId, member.userId],
          );
        }
      }
      final existing = await txn.query(
        'conversation_members',
        columns: ['user_id'],
        where: 'conversation_id = ?',
        whereArgs: [conversationId],
      );
      for (final row in existing) {
        final userId = row['user_id'] as String;
        if (!keep.contains(userId)) {
          await txn.delete(
            'conversation_members',
            where: 'conversation_id = ? AND user_id = ?',
            whereArgs: [conversationId, userId],
          );
        }
      }
    });
  }

  Future<void> removeMember(String conversationId, String userId) async {
    final db = await AppDatabase.instance.database;
    await db.delete(
      'conversation_members',
      where: 'conversation_id = ? AND user_id = ?',
      whereArgs: [conversationId, userId],
    );
  }

/// Only ever advances last_read_seq_id forward. Guards against a
/// stale/out-of-order read-ack (e.g. a delayed PUSH_MESSAGE handled after
/// a later one) overwriting a more recent read position with a smaller
/// seq_id, which would incorrectly resurrect already-read messages as
/// unread.
Future<void> updateLastReadSeqId(String conversationId, String userId, int seqId) async {
  final db = await AppDatabase.instance.database;
  await db.update(
    'conversation_members',
    {'last_read_seq_id': seqId},
    where: 'conversation_id = ? AND user_id = ? AND last_read_seq_id < ?',
    whereArgs: [conversationId, userId, seqId],
  );
}

Future<void> updateLastSyncedSeqId(String conversationId, String userId, int seqId) async {
  debugPrint('CHAT_DIAG: UPDATE LAST SYNCED START conversationId=$conversationId userId=$userId seqId=$seqId');
  final db = await AppDatabase.instance.database;
  await db.update(
    'conversation_members',
    {'last_synced_seq_id': seqId},
    where: 'conversation_id = ? AND user_id = ?',
    whereArgs: [conversationId, userId],
  );
  debugPrint('CHAT_DIAG: UPDATE LAST SYNCED SUCCESS');
}

  /// Returns 0 if this member row is not cached locally yet, meaning
  /// sync should start from the beginning.
  Future<int> getLastSyncedSeqId(String conversationId, String userId) async {
    final member = await getMember(conversationId, userId);
    return member?.lastSyncedSeqId ?? 0;
  }
}
