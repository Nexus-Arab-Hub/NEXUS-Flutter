import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../app_database.dart';
import '../models/conversation_member_row.dart';

class ConversationMembersDao {
  const ConversationMembersDao();

  /// last_read_seq_id and last_synced_seq_id are local, per-device sync
  /// state - they are not part of what a roster refresh (REST/CONVERSATION_
  /// UPDATED) sends. A blind replace-the-whole-row upsert here would reset
  /// a member's read/sync position every time their role is refreshed, so
  /// only the role is overwritten; the checkpoints are only ever
  /// changed through updateLastReadSeqId/updateLastSyncedSeqId.
  ///
  /// joined_at is likewise not touched on refresh: the backend protobuf has
  /// no joined_at field, so the stored value is only the local FIRST-SEEN
  /// time captured when the member row was inserted — overwriting it on
  /// every refresh would fabricate a new "join time" and must not happen.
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
        {'role': member.role},
        where: 'conversation_id = ? AND user_id = ?',
        whereArgs: [member.conversationId, member.userId],
      );
    }
  }

  /// Atomically replaces the local roster of [conversationId] with the
  /// authoritative server roster (from a REST snapshot or a full-roster
  /// CONVERSATION_UPDATED frame):
  ///
  /// - members present in [members] are upserted; existing members keep
  ///   their last_read_seq_id / last_synced_seq_id / joined_at (same rules
  ///   as [upsertMember]),
  /// - local member rows ABSENT from the server roster are deleted
  ///   (previously only CONVERSATION_UPDATED did this, so a member removed
  ///   while the socket was down lingered in SQLite forever),
  /// - everything commits in ONE transaction so the roster can never be
  ///   observed half-replaced.
  ///
  /// An empty server roster is treated as anomalous and does NOT prune
  /// existing rows: a conversation always contains at least the current
  /// user, so an empty list means "payload we could not trust" rather than
  /// "everyone left".
  Future<List<String>> replaceRoster(
    String conversationId,
    List<ConversationMemberRow> members, {
    Map<String, int> initialReadCursors = const {},
  }) async {
    if (conversationId.trim().isEmpty) return const [];

    final db = await AppDatabase.instance.database;
    final removedUserIds = <String>[];

    await db.transaction((txn) async {
      for (final member in members) {
        final existing = await txn.query(
          'conversation_members',
          where: 'conversation_id = ? AND user_id = ?',
          whereArgs: [member.conversationId, member.userId],
          limit: 1,
        );

        final pendingCursor = initialReadCursors[member.userId] ?? 0;

        if (existing.isEmpty) {
          final rowWithCursor = member.copyWith(lastReadSeqId: pendingCursor);
          await txn.insert('conversation_members', rowWithCursor.toMap());
        } else {
          final existingCursor =
              (existing.first['last_read_seq_id'] as num?)?.toInt() ?? 0;
          final mergedCursor = math.max(existingCursor, pendingCursor);

          await txn.update(
            'conversation_members',
            {
              'role': member.role,
              'last_read_seq_id': mergedCursor,
            },
            where: 'conversation_id = ? AND user_id = ?',
            whereArgs: [member.conversationId, member.userId],
          );
        }
      }

      if (members.isNotEmpty) {
        final keepIds = members
            .map((m) => m.userId.trim())
            .where((id) => id.isNotEmpty)
            .toSet();

        final localRows = await txn.query(
          'conversation_members',
          columns: ['user_id'],
          where: 'conversation_id = ?',
          whereArgs: [conversationId],
        );

        for (final local in localRows) {
          final userId = (local['user_id'] as String? ?? '').trim();
          if (userId.isNotEmpty && !keepIds.contains(userId)) {
            await txn.delete(
              'conversation_members',
              where: 'conversation_id = ? AND user_id = ?',
              whereArgs: [conversationId, userId],
            );
            removedUserIds.add(userId);
          }
        }
      }
    });

    return removedUserIds;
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

  /// [getMembers] for many conversations in one query per [_chunk] ids:
  /// conversation id -> its members (same order as [getMembers]).
  Future<Map<String, List<ConversationMemberRow>>> getMembersForConversations(
    List<String> conversationIds,
  ) async {
    final result = <String, List<ConversationMemberRow>>{};
    final ids = conversationIds.toSet().toList();
    if (ids.isEmpty) return result;
    final db = await AppDatabase.instance.database;
    for (var i = 0; i < ids.length; i += _chunk) {
      final part = ids.sublist(i, math.min(i + _chunk, ids.length));
      final rows = await db.query(
        'conversation_members',
        where: 'conversation_id IN (${List.filled(part.length, '?').join(',')})',
        whereArgs: part,
      );
      for (final row in rows.map(ConversationMemberRow.fromMap)) {
        (result[row.conversationId] ??= []).add(row);
      }
    }
    return result;
  }

  /// [getMember] of [userId] in many conversations at once:
  /// conversation id -> that membership row (absent when not a member).
  Future<Map<String, ConversationMemberRow>> getMembershipsOf(
    String userId,
    List<String> conversationIds,
  ) async {
    final result = <String, ConversationMemberRow>{};
    final ids = conversationIds.toSet().toList();
    if (ids.isEmpty || userId.isEmpty) return result;
    final db = await AppDatabase.instance.database;
    for (var i = 0; i < ids.length; i += _chunk) {
      final part = ids.sublist(i, math.min(i + _chunk, ids.length));
      final rows = await db.query(
        'conversation_members',
        where: 'user_id = ? AND conversation_id IN '
            '(${List.filled(part.length, '?').join(',')})',
        whereArgs: [userId, ...part],
      );
      for (final row in rows.map(ConversationMemberRow.fromMap)) {
        result[row.conversationId] = row;
      }
    }
    return result;
  }

  /// SQLite allows 999 bound variables by default; stay well below.
  static const int _chunk = 500;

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

/// Mirrors the backend's GREATEST() semantics: the sync cursor only ever
/// moves forward.
///
/// CRITICAL INVARIANT:
/// [userId] MUST ALWAYS be the local authenticated user. Peer members'
/// last_synced_seq_id is never tracked, stored, or used for peer delivery.
/// Peer delivery is exclusively derived from `message_receipts.delivered_at`.
Future<void> updateLastSyncedSeqId(String conversationId, String userId, int seqId) async {
  final db = await AppDatabase.instance.database;
  await db.update(
    'conversation_members',
    {'last_synced_seq_id': seqId},
    where: 'conversation_id = ? AND user_id = ? AND last_synced_seq_id < ?',
    whereArgs: [conversationId, userId, seqId],
  );
}

  /// Returns 0 if this member row is not cached locally yet, meaning
  /// sync should start from the beginning.
  Future<int> getLastSyncedSeqId(String conversationId, String userId) async {
    final member = await getMember(conversationId, userId);
    return member?.lastSyncedSeqId ?? 0;
  }

  /// Number of members excluding [userId] — the receipt "audience" for the
  /// current user's own messages. Used to aggregate per-member receipts
  /// into one display status (delivered/read only once EVERYONE else
  /// delivered/read).
  Future<int> getAudienceSize(String conversationId, String userId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM conversation_members '
      'WHERE conversation_id = ? AND user_id != ?',
      [conversationId, userId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Returns the MIN(last_read_seq_id) across all current members of [conversationId]
  /// except [userId]. Returns 0 if audience size is 0 or if any member has
  /// last_read_seq_id == 0.
  Future<int> getFullyReadWatermark(String conversationId, String userId) async {
    if (conversationId.trim().isEmpty || userId.trim().isEmpty) return 0;
    final db = await AppDatabase.instance.database;

    final audienceSize = await getAudienceSize(conversationId, userId);
    if (audienceSize <= 0) return 0;

    final rows = await db.rawQuery(
      'SELECT MIN(last_read_seq_id) AS min_seq '
      'FROM conversation_members '
      'WHERE conversation_id = ? AND user_id != ?',
      [conversationId, userId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
