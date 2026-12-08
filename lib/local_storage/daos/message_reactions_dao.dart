import 'package:sqflite/sqflite.dart';

import '../../models/chat_models.dart';
import '../app_database.dart';

/// Emoji reactions on sent messages (table `message_reactions`).
///
/// Live MESSAGE_REACTION frames add or remove one row; a BATCH_PUSH sync
/// page carries the complete reaction list of every message in the page,
/// which replaces what is stored for those messages.
class MessageReactionsDao {
  const MessageReactionsDao();

  static const String table = 'message_reactions';

  Future<void> addReaction({
    required String conversationId,
    required int seqId,
    required String userId,
    required String emoji,
    DateTime? createdAt,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      table,
      {
        'conversation_id': conversationId,
        'seq_id': seqId,
        'user_id': userId,
        'emoji': emoji,
        'created_at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
      // Adding the same emoji twice is a no-op, like on the server.
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeReaction({
    required String conversationId,
    required int seqId,
    required String userId,
    required String emoji,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.delete(
      table,
      where: 'conversation_id = ? AND seq_id = ? AND user_id = ? AND emoji = ?',
      whereArgs: [conversationId, seqId, userId, emoji],
    );
  }

  /// Replaces the stored reactions of each message in [bySeqId] (inside a
  /// sync transaction). A message mapped to an empty list has none.
  static Future<void> replaceForMessagesTx(
    DatabaseExecutor executor,
    String conversationId,
    Map<int, List<ChatReaction>> bySeqId,
  ) async {
    for (final entry in bySeqId.entries) {
      await executor.delete(
        table,
        where: 'conversation_id = ? AND seq_id = ?',
        whereArgs: [conversationId, entry.key],
      );
      for (final reaction in entry.value) {
        await executor.insert(
          table,
          {
            'conversation_id': conversationId,
            'seq_id': entry.key,
            'user_id': reaction.userId,
            'emoji': reaction.emoji,
            'created_at': reaction.createdAt.toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  /// Deleted messages lose their reactions (the server cascades too).
  static Future<void> deleteForMessagesTx(
    DatabaseExecutor executor,
    String conversationId,
    List<int> seqIds,
  ) async {
    if (seqIds.isEmpty) return;
    final placeholders = List.filled(seqIds.length, '?').join(', ');
    await executor.delete(
      table,
      where: 'conversation_id = ? AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...seqIds],
    );
  }

  /// Reactions of [seqIds] in [conversationId], oldest first per message.
  Future<Map<int, List<ChatReaction>>> getReactions(
    String conversationId,
    Iterable<int> seqIds,
  ) async {
    final ids = seqIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final db = await AppDatabase.instance.database;
    final result = <int, List<ChatReaction>>{};
    // SQLite caps bound variables; chat pages are far below this.
    const chunk = 500;
    for (var i = 0; i < ids.length; i += chunk) {
      final part = ids.skip(i).take(chunk).toList();
      final placeholders = List.filled(part.length, '?').join(', ');
      final rows = await db.query(
        table,
        where: 'conversation_id = ? AND seq_id IN ($placeholders)',
        whereArgs: [conversationId, ...part],
        orderBy: 'created_at ASC',
      );
      for (final row in rows) {
        result.putIfAbsent(row['seq_id'] as int, () => []).add(
              ChatReaction(
                userId: row['user_id'] as String,
                emoji: row['emoji'] as String,
                createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ??
                    DateTime.now(),
              ),
            );
      }
    }
    return result;
  }
}
