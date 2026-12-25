import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:sqflite/sqflite.dart';

import '../../models/chat_models.dart';
import '../../services/chat_recent_messages.dart';
import '../app_database.dart';
import '../models/message_row.dart';
import 'asset_cache_dao.dart';
import 'message_receipts_dao.dart';
import 'message_reactions_dao.dart';

/// New content of an edited message. No [assetId] = it has no attachment.
typedef MessageEdit = ({int seqId, String text, String? assetId});

class MessagesDao {
  const MessagesDao();

  // Signal committed changes to active local searches.
  static final searchRevision = ValueNotifier<int>(0);

  String _now() => DateTime.now().toUtc().toIso8601String();

  /// SQL predicate (for queries on `messages`) that excludes messages the
  /// user removed with "Delete for me". Apply it to every query that feeds
  /// visible history, previews, unread counts or media lists.
  static const String notLocallyDeleted =
      'NOT EXISTS (SELECT 1 FROM locally_deleted_messages d '
      'WHERE d.conversation_id = messages.conversation_id '
      'AND d.seq_id = messages.seq_id)';

  /// "Delete for me": hides a server-sequenced message from THIS account's
  /// local history only.
  ///
  /// Writes a record in `locally_deleted_messages`; the canonical `messages`
  /// row, its attachment reference, receipts and reply links are untouched,
  /// and no network traffic is involved. Returns false when the message is
  /// not stored locally (nothing to hide). Idempotent.
  Future<bool> hideMessageForMe(String conversationId, int seqId) async {
    if (conversationId.trim().isEmpty || seqId <= 0) return false;

    final db = await AppDatabase.instance.database;
    final hidden = await db.transaction((txn) async {
      final rows = await txn.query(
        'messages',
        columns: ['local_id'],
        where: 'conversation_id = ? AND seq_id = ?',
        whereArgs: [conversationId.trim(), seqId],
        limit: 1,
      );
      if (rows.isEmpty) return false;

      await txn.insert(
        'locally_deleted_messages',
        {
          'conversation_id': conversationId.trim(),
          'seq_id': seqId,
          'deleted_at': _now(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      return true;
    });
    if (hidden) {
      ChatRecentMessages.forget(conversationId.trim());
      searchRevision.value++;
    }
    return hidden;
  }

  /// seq_ids of [conversationId] hidden with "Delete for me".
  Future<Set<int>> getLocallyDeletedSeqIds(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'locally_deleted_messages',
      columns: ['seq_id'],
      where: 'conversation_id = ?',
      whereArgs: [conversationId.trim()],
    );
    return rows.map((row) => row['seq_id'] as int).toSet();
  }

  /// Always stored as status = PENDING and seq_id = NULL, regardless of
  /// what the passed-in row contains, since a message that hasn't been
  /// acknowledged by the server cannot have a real seq_id yet.
  Future<void> insertPendingMessage(MessageRow message) async {
    final db = await AppDatabase.instance.database;
    final existing = await db.query(
      'messages',
      columns: ['status', 'duration_ms', 'voice_waveform', 'is_forwarded'],
      where: 'local_id = ?',
      whereArgs: [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty && existing.first['status'] != 'FAILED') {
      // Row already exists and isn't FAILED (e.g. SENT/DELIVERED/READ) —
      // do not clobber it back to PENDING. This can happen if a retry is
      // triggered for a message whose ACK arrived just before the retry.
      return;
    }

    final map = message.toMap();
    map['status'] = 'PENDING';
    map['seq_id'] = null;
    // A retry of a FAILED row replaces it wholesale
    // (ConflictAlgorithm.replace below) — never let that wipe a duration
    // that was already persisted for this local_id.
    if (map['duration_ms'] == null &&
        existing.isNotEmpty &&
        existing.first['duration_ms'] != null) {
      map['duration_ms'] = existing.first['duration_ms'];
    }
    final previousWaveform = existing.firstOrNull?['voice_waveform'];
    if (message.voiceWaveform == null && previousWaveform != null) {
      map['voice_waveform'] = previousWaveform;
    }
    // Sent again, a forwarded message is still a forwarded one.
    if (existing.firstOrNull?['is_forwarded'] == 1) map['is_forwarded'] = 1;
    await db.insert(
      'messages',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    searchRevision.value++;
  }

  Future<MessageRow?> getMessageByLocalId(String localId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: 'local_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MessageRow.fromMap(rows.first);
  }

  Future<MessageRow?> getMessageBySeqId(
    String conversationId,
    int seqId,
  ) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: 'conversation_id = ? AND seq_id = ?',
      whereArgs: [conversationId, seqId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MessageRow.fromMap(rows.first);
  }

  /// Allowed starting statuses: PENDING (normal path), SENT (idempotent
  /// duplicate SEND_ACK), and FAILED. FAILED is included so that a message
  /// wrongly marked FAILED by an unreliable SEND_ACK signal can still be
  /// corrected once a later, authoritative SEND_ACK confirms a seq_id —
  /// proof the server actually accepted the message. DELIVERED/READ are
  /// deliberately excluded so a stale or duplicate SEND_ACK can never
  /// regress a message that has already advanced further.
  ///
  /// The watermarks are the AGGREGATE "every other member has
  /// delivered/read everything up to this seq" values derived from
  /// message_receipts: if a watermark already covers [seqId] (e.g. because
  /// MESSAGE_DELIVERED or MESSAGE_READ arrived before SEND_ACK), the
  /// message immediately advances to READ or DELIVERED instead of staying
  /// stuck at SENT.
  Future<void> markMessageSent(
    String localId,
    int seqId, {
    int? deliveredWatermark,
    int? readWatermark,
  }) async {
    final db = await AppDatabase.instance.database;
    var targetStatus = 'SENT';
    if (readWatermark != null && seqId <= readWatermark) {
      targetStatus = 'READ';
    } else if (deliveredWatermark != null && seqId <= deliveredWatermark) {
      targetStatus = 'DELIVERED';
    }

    await db.update(
      'messages',
      {'seq_id': seqId, 'status': targetStatus, 'updated_at': _now()},
      where: 'local_id = ? AND status IN (?, ?, ?)',
      whereArgs: [localId, 'PENDING', 'SENT', 'FAILED'],
    );

    // If the message was optimistically deleted while in-flight, link seq_id
    // while strictly preserving the terminal DELETED status.
    await db.update(
      'messages',
      {'seq_id': seqId, 'updated_at': _now()},
      where: 'local_id = ? AND seq_id IS NULL AND status = ?',
      whereArgs: [localId, 'DELETED'],
    );
    searchRevision.value++;
  }

  /// Backfills seq_id for an own-message row only if it currently has
  /// none, and advances status to SENT if it was still PENDING **or**
  /// FAILED. FAILED is included here because a SEND_ACK "FAILED" signal
  /// has been observed not to reliably mean the message was rejected: the
  /// message can still be persisted and fanned out by the backend, and an
  /// echo of it arriving here (via PUSH_MESSAGE or a SYNC_CONVERSATION
  /// replay) is direct proof of that. Without recovering from FAILED, a
  /// message wrongly marked failed by a bad SEND_ACK could never be
  /// corrected even though it demonstrably reached the recipient. Never
  /// overwrites an existing seq_id or touches DELIVERED/READ rows, so a
  /// replay can never regress a message's already-advanced status.
  Future<void> backfillSeqIdIfMissing(String localId, int? seqId) async {
    if (seqId == null) return;
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'seq_id': seqId, 'status': 'SENT', 'updated_at': _now()},
      where: 'local_id = ? AND seq_id IS NULL AND status IN (?, ?)',
      whereArgs: [localId, 'PENDING', 'FAILED'],
    );

    // If the message was optimistically deleted, link seq_id while strictly
    // preserving the terminal DELETED status.
    await db.update(
      'messages',
      {'seq_id': seqId, 'updated_at': _now()},
      where: 'local_id = ? AND seq_id IS NULL AND status = ?',
      whereArgs: [localId, 'DELETED'],
    );
    searchRevision.value++;
  }

  /// Persists an own message returned by server sync (SYNC_CONVERSATION
  /// or BATCH_PUSH) or a server push echo. If the message was already present
  /// locally (e.g. sent from this device as PENDING), backfills seq_id and
  /// advances status to at least SENT (or DELIVERED/READ if watermarks match)
  /// without regressing already-advanced states. If the message does not exist
  /// locally (e.g. sent from another device, or app reinstalled/cache cleared),
  /// inserts it so it is never dropped from the local chat history.
  ///
  /// A raw DELETED row is a terminal tombstone: replays must never
  /// resurrect it. The ONLY exception is [revivableDeletedSeqIds], the
  /// narrowly-scoped DELETE_FAILED repair path where the server proved it
  /// still holds the message.
  Future<void> upsertOwnSyncedMessage(
    MessageRow message, {
    int? deliveredWatermark,
    int? readWatermark,
    Set<int> revivableDeletedSeqIds = const {},
  }) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      await _upsertOwnSyncedTx(
        txn,
        message,
        deliveredWatermark: deliveredWatermark,
        readWatermark: readWatermark,
        revivableDeletedSeqIds: revivableDeletedSeqIds,
      );
    });
    searchRevision.value++;
  }

  Future<void> _upsertOwnSyncedTx(
    Transaction txn,
    MessageRow message, {
    int? deliveredWatermark,
    int? readWatermark,
    Set<int> revivableDeletedSeqIds = const {},
  }) async {
    final existing = await txn.query(
      'messages',
      columns: ['status', 'seq_id', 'local_id'],
      where: message.seqId != null
          ? 'local_id = ? OR (conversation_id = ? AND seq_id = ?)'
          : 'local_id = ?',
      whereArgs: message.seqId != null
          ? [message.localId, message.conversationId, message.seqId]
          : [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final targetLocalId =
          existing.first['local_id'] as String? ?? message.localId;
      final currentStatus = existing.first['status'] as String? ?? 'SENT';

      if (currentStatus == 'DELETED') {
        final seq = message.seqId ?? existing.first['seq_id'] as int?;
        if (seq == null || !revivableDeletedSeqIds.contains(seq)) {
          // Terminal tombstone — never resurrect from a replay.
          return;
        }
        // DELETE_FAILED repair: the server still holds the message, so the
        // optimistic local tombstone is reversed and full content restored.
        final map = message.toMap();
        map['status'] = 'SENT';
        map['local_id'] = targetLocalId;
        // Keep the original first-seen local timestamp (the backend has no
        // message timestamps; the parsed value is only DateTime.now()).
        map.remove('created_at');
        if (map['duration_ms'] == null) {
          map.remove('duration_ms');
        }
        await txn.update(
          'messages',
          map,
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
        return;
      }

      if (currentStatus == 'PENDING' || currentStatus == 'FAILED') {
        var targetStatus = 'SENT';
        final seq = message.seqId ?? existing.first['seq_id'] as int?;
        if (seq != null) {
          if (readWatermark != null && seq <= readWatermark) {
            targetStatus = 'READ';
          } else if (deliveredWatermark != null && seq <= deliveredWatermark) {
            targetStatus = 'DELIVERED';
          }
        }
        await txn.update(
          'messages',
          {
            if (message.seqId != null) 'seq_id': message.seqId,
            'status': targetStatus,
            'updated_at': _now(),
          },
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
      } else if (existing.first['seq_id'] == null && message.seqId != null) {
        await txn.update(
          'messages',
          {'seq_id': message.seqId, 'updated_at': _now()},
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
      }
      // Saved by a version of the app that did not know the flag yet.
      if (message.isForwarded) {
        await txn.update(
          'messages',
          {'is_forwarded': 1},
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
      }
      // Edited on another of this account's devices.
      if (message.isEdited) {
        await txn.update(
          'messages',
          {'text': message.text, 'asset_id': message.assetId, 'is_edited': 1},
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
      }
      return;
    }

    final map = message.toMap();
    var targetStatus = 'SENT';
    if (message.seqId != null) {
      if (readWatermark != null && message.seqId! <= readWatermark) {
        targetStatus = 'READ';
      } else if (deliveredWatermark != null &&
          message.seqId! <= deliveredWatermark) {
        targetStatus = 'DELIVERED';
      }
    }
    map['status'] = targetStatus;
    await txn.insert(
      'messages',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Only downgrades a PENDING message to FAILED, and only when it has no
  /// seq_id yet — i.e. a definitive server-side rejection (SEND_ACK FAILED).
  /// Transport failures never reach this method: those rows stay PENDING
  /// for the reconnect outbox.
  Future<void> markMessageFailed(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'status': 'FAILED', 'updated_at': _now()},
      where: 'local_id = ? AND status = ? AND seq_id IS NULL',
      whereArgs: [localId, 'PENDING'],
    );
  }

  /// A not-sent message the user asked to send again.
  Future<void> markMessagePending(String localId) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'status': 'PENDING', 'updated_at': _now()},
      where: 'local_id = ? AND status = ? AND seq_id IS NULL',
      whereArgs: [localId, 'FAILED'],
    );
  }

  /// Persists the client-owned voice duration (milliseconds) for a
  /// message — written at send time (recording timer) or after computing
  /// it from locally cached audio bytes. Deliberately does not touch
  /// updated_at: learning a duration is not a message modification, and
  /// updated_at feeds conversation preview timestamps.
  Future<void> updateMessageDuration(String localId, int durationMs) async {
    if (durationMs <= 0) return;
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'duration_ms': durationMs},
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  Future<void> saveVoiceWaveform({
    required String accountId,
    required String conversationId,
    required String localId,
    required Uint8List waveform,
  }) async {
    final db = await AppDatabase.instance.databaseForAccount(accountId);
    await db?.update(
      'messages',
      {'voice_waveform': waveform},
      where: "local_id = ? AND conversation_id = ? AND status != 'DELETED' "
          'AND voice_waveform IS NULL',
      whereArgs: [localId, conversationId],
    );
  }

  /// Updates the attempt timestamp (updated_at) for a retried local message.
  Future<void> updateMessageAttempt(String localId, DateTime attemptAt) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'updated_at': attemptAt.toIso8601String()},
      where: 'local_id = ?',
      whereArgs: [localId],
    );
  }

  /// Updates the asset_id (and optional text) on an existing message row
  /// after local file upload finishes and a server asset_id is assigned.
  Future<void> updateMessageAssetId(
    String localId,
    String assetId, {
    String? text,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {
        'asset_id': assetId,
        'text': ?text,
        'updated_at': _now(),
      },
      where: 'local_id = ?',
      whereArgs: [localId],
    );
    searchRevision.value++;
  }

  /// Applies the canonical read watermark to all own outgoing messages
  /// where seq_id <= [watermark]. Never touches PENDING outbox messages or
  /// messages without a server-assigned seq_id.
  Future<void> applyReadWatermark(
    String conversationId,
    String ownSenderId,
    int watermark,
  ) async {
    if (conversationId.trim().isEmpty ||
        ownSenderId.trim().isEmpty ||
        watermark <= 0) {
      return;
    }

    final db = await AppDatabase.instance.database;
    final now = _now();

    await db.rawUpdate(
      'UPDATE messages SET status = ?, updated_at = ? '
      'WHERE conversation_id = ? AND sender_id = ? '
      'AND seq_id IS NOT NULL AND seq_id <= ? '
      "AND status IN ('SENT', 'DELIVERED')",
      ['READ', now, conversationId, ownSenderId, watermark],
    );
  }

  /// Advances the caller's OWN messages in [conversationId] to the
  /// AGGREGATE receipt state implied by message_receipts (backend receipt
  /// state is per member; a single global status is only a display
  /// aggregate):
  ///   READ      — every one of the [audienceSize] other members has read it
  ///   DELIVERED — every other member has delivered it
  /// Only OTHER members' receipts count: a row keyed by the sender
  /// ([ownSenderId]) never satisfies the threshold.
  /// Monotonic: never downgrades (FAILED rows with a seq_id may recover,
  /// mirroring the previous bulk-cursor behaviour).
  Future<void> applyAggregatedReceiptStatuses(
    String conversationId,
    String ownSenderId, {
    required int audienceSize,
  }) async {
    if (audienceSize <= 0) return;

    final db = await AppDatabase.instance.database;
    final now = _now();

    await db.transaction((txn) async {
      // READ first: rows where every other member recorded a read receipt.
      await txn.rawUpdate(
        'UPDATE messages SET status = ?, updated_at = ? '
        'WHERE conversation_id = ? AND sender_id = ? '
        "AND status IN ('SENT', 'DELIVERED', 'FAILED') "
        'AND seq_id IN ('
        'SELECT seq_id FROM message_receipts '
        'WHERE conversation_id = ? AND user_id != ? AND read_at IS NOT NULL '
        'GROUP BY seq_id HAVING COUNT(*) >= ?)',
        [
          'READ',
          now,
          conversationId,
          ownSenderId,
          conversationId,
          ownSenderId,
          audienceSize,
        ],
      );
      // Then DELIVERED for the remainder (never touching READ rows).
      await txn.rawUpdate(
        'UPDATE messages SET status = ?, updated_at = ? '
        'WHERE conversation_id = ? AND sender_id = ? '
        "AND status IN ('SENT', 'FAILED') "
        'AND seq_id IN ('
        'SELECT seq_id FROM message_receipts '
        'WHERE conversation_id = ? AND user_id != ? '
        'AND delivered_at IS NOT NULL '
        'GROUP BY seq_id HAVING COUNT(*) >= ?)',
        [
          'DELIVERED',
          now,
          conversationId,
          ownSenderId,
          conversationId,
          ownSenderId,
          audienceSize,
        ],
      );
    });
  }

  /// { seq_id -> raw status } for the caller's own server-acked messages
  /// in one conversation, from [fromSeqId] up. The chat screen applies these
  /// as receipt-driven display overrides after MESSAGE_DELIVERED /
  /// MESSAGE_READ frames.
  Future<Map<int, String>> getOwnSeqStatusMap(
    String conversationId,
    String ownSenderId, {
    int fromSeqId = 0,
  }) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      columns: ['seq_id', 'status'],
      where: 'conversation_id = ? AND sender_id = ? AND seq_id >= ?',
      whereArgs: [conversationId, ownSenderId, fromSeqId],
    );
    return {
      for (final row in rows)
        (row['seq_id'] as num).toInt(): (row['status'] as String? ?? ''),
    };
  }

  /// The local days [conversationId] has messages on, for the chat streak.
  Future<List<DateTime>> getMessageDays(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      "SELECT DISTINCT date(created_at, 'localtime') AS day FROM messages "
      'WHERE conversation_id = ? AND $notLocallyDeleted',
      [conversationId],
    );
    return [
      for (final row in rows) ?DateTime.tryParse(row['day'] as String? ?? ''),
    ];
  }

  /// A message arriving from the server (PUSH_MESSAGE / BATCH_PUSH) for
  /// another sender. Safely preserves local status to ensure monotonic
  /// progression, preserves the first-seen local created_at (the backend
  /// sends no message timestamps, so a replay must never move it), and
  /// never resurrects a DELETED tombstone (same revivable exception as
  /// [upsertOwnSyncedMessage]).
  Future<void> upsertIncomingMessage(
    MessageRow message, {
    Set<int> revivableDeletedSeqIds = const {},
    bool hasAuthoritativeCreatedAt = false,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      await _upsertIncomingTx(
        txn,
        message,
        revivableDeletedSeqIds: revivableDeletedSeqIds,
        hasAuthoritativeCreatedAt: hasAuthoritativeCreatedAt,
      );
    });
    searchRevision.value++;
  }

  Future<void> _upsertIncomingTx(
    Transaction txn,
    MessageRow message, {
    Set<int> revivableDeletedSeqIds = const {},
    bool hasAuthoritativeCreatedAt = false,
  }) async {
    final existing = await txn.query(
      'messages',
      columns: ['status', 'seq_id', 'local_id'],
      where: message.seqId != null
          ? 'local_id = ? OR (conversation_id = ? AND seq_id = ?)'
          : 'local_id = ?',
      whereArgs: message.seqId != null
          ? [message.localId, message.conversationId, message.seqId]
          : [message.localId],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final targetLocalId =
          existing.first['local_id'] as String? ?? message.localId;
      final rawStatus = existing.first['status'] as String?;

      if (rawStatus == 'DELETED') {
        final seq = message.seqId ?? existing.first['seq_id'] as int?;
        if (seq == null || !revivableDeletedSeqIds.contains(seq)) {
          // Terminal tombstone — a late/replayed copy must not resurrect it.
          return;
        }
        // DELETE_FAILED repair: restore full content from the server copy.
        final map = message.toMap();
        map['status'] = 'SENT';
        map['local_id'] = targetLocalId;
        if (!hasAuthoritativeCreatedAt) {
          map.remove('created_at');
        }
        if (map['duration_ms'] == null) {
          map.remove('duration_ms');
        }
        await txn.update(
          'messages',
          map,
          where: 'local_id = ?',
          whereArgs: [targetLocalId],
        );
        return;
      }

      final currentStatus = parseChatMessageStatus(rawStatus);
      final incomingStatus = parseChatMessageStatus(message.status);
      final merged = mergeChatMessageStatus(currentStatus, incomingStatus);

      final map = message.toMap();
      map['status'] = merged.backendValue;
      map['local_id'] = targetLocalId;
      if (!hasAuthoritativeCreatedAt) {
        // Fallback: when server frame carries no valid timestamp,
        // keep the existing first-seen local observation.
        map.remove('created_at');
      }
      if (map['seq_id'] == null && existing.first['seq_id'] != null) {
        map['seq_id'] = existing.first['seq_id'];
      }
      // Server-synced rows carry no duration (the backend contract has no
      // such field) — a BATCH_PUSH replay must never overwrite a locally
      // persisted/computed duration with NULL.
      if (map['duration_ms'] == null) {
        map.remove('duration_ms');
      }
      await txn.update(
        'messages',
        map,
        where: 'local_id = ?',
        whereArgs: [targetLocalId],
      );
      return;
    }

    await txn.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Atomically applies ONE BATCH_PUSH sync page for [conversationId]:
  ///   1. upserts server messages (own → SEND_ACK-style recovery, others →
  ///      incoming DELIVERED path),
  ///   2. applies edited_messages, then deleted_seq_ids tombstones,
  ///   3. advances the caller's local last_synced_seq_id (forward-only).
  ///
  /// Everything commits in a SINGLE transaction — the caller must only
  /// send SYNC_ACK after this method returns, so the server's "page
  /// applied" signal always matches a fully-committed local page.
  ///
  /// Asset-cache FILE cleanup cannot be transactional (filesystem I/O); it
  /// runs after COMMIT and a failure there is non-fatal.
  Future<void> applySyncPage(
    String conversationId,
    String currentUserId, {
    required List<MessageRow> ownMessages,
    required List<MessageRow> incomingMessages,
    required List<int> deletedSeqIds,
    List<MessageEdit> edits = const [],
    List<({String userId, int lastReadSeqId})> messagesReads = const [],
    List<({String userId, int lastSyncedSeqId})> messagesDelivered = const [],
    int? newCursorSeqId,
    int? deliveredWatermark,
    int? readWatermark,
    Set<int> revivableDeletedSeqIds = const {},
    Set<String> authoritativeCreatedAtLocalIds = const {},
    Map<int, List<ChatReaction>> reactionsBySeqId = const {},
  }) async {
    final db = await AppDatabase.instance.database;
    final deletedAssetIds = <String>{};

    await db.transaction((txn) async {
      for (final message in ownMessages) {
        await _upsertOwnSyncedTx(
          txn,
          message,
          deliveredWatermark: deliveredWatermark,
          readWatermark: readWatermark,
          revivableDeletedSeqIds: revivableDeletedSeqIds,
        );
      }

      for (final message in incomingMessages) {
        await _upsertIncomingTx(
          txn,
          message,
          revivableDeletedSeqIds: revivableDeletedSeqIds,
          hasAuthoritativeCreatedAt:
              authoritativeCreatedAtLocalIds.contains(message.localId),
        );
      }

      if (reactionsBySeqId.isNotEmpty) {
        await MessageReactionsDao.replaceForMessagesTx(
          txn,
          conversationId,
          reactionsBySeqId,
        );
      }

      for (final edit in edits) {
        final replaced = await _applyEditTx(txn, conversationId, edit);
        if (replaced != null) deletedAssetIds.add(replaced);
      }

      if (deletedSeqIds.isNotEmpty) {
        deletedAssetIds.addAll(
          await _tombstoneBySeqIdsTx(txn, conversationId, deletedSeqIds),
        );
      }

      if (messagesReads.isNotEmpty) {
        const receiptsDao = MessageReceiptsDao();
        for (final read in messagesReads) {
          // 1. Advance cumulative read cursor in conversation_members
          await txn.update(
            'conversation_members',
            {'last_read_seq_id': read.lastReadSeqId},
            where:
                'conversation_id = ? AND user_id = ? AND last_read_seq_id < ?',
            whereArgs: [conversationId, read.userId, read.lastReadSeqId],
          );
          // The current user's own entry only moves their cursor (above).
          // It is never a receipt on their own messages; drop any such row
          // an earlier version stored so it can't count toward READ.
          if (read.userId == currentUserId) {
            await txn.delete(
              'message_receipts',
              where: 'conversation_id = ? AND user_id = ?',
              whereArgs: [conversationId, currentUserId],
            );
            continue;
          }
          // 2. Materialize receipts ONLY for local user's messages (sender_id == currentUserId)
          await receiptsDao.translateReadCursorToReceiptsTx(
            executor: txn,
            conversationId: conversationId,
            peerUserId: read.userId,
            ownSenderId: currentUserId,
            lastReadSeqId: read.lastReadSeqId,
            inferred: true,
          );
        }
      }

      // messages_delivered (backend PR #94): how far each OTHER member's
      // device has received. Recovers double ticks whose live
      // MESSAGE_DELIVERED frame was missed while this device was offline.
      // Receipt rows only, for the local user's own messages, forward-only;
      // the members' sync cursors in conversation_members are untouched.
      if (messagesDelivered.isNotEmpty) {
        const receiptsDao = MessageReceiptsDao();
        for (final delivered in messagesDelivered) {
          await receiptsDao.markDeliveredByMemberTx(
            executor: txn,
            conversationId: conversationId,
            upToSeqId: delivered.lastSyncedSeqId,
            memberId: delivered.userId,
            ownSenderId: currentUserId,
            inferred: true,
          );
        }
      }

      // Forward-only cursor (mirrors the backend's GREATEST() semantics).
      if (newCursorSeqId != null && newCursorSeqId > 0) {
        await txn.update(
          'conversation_members',
          {'last_synced_seq_id': newCursorSeqId},
          where:
              'conversation_id = ? AND user_id = ? AND last_synced_seq_id < ?',
          whereArgs: [conversationId, currentUserId, newCursorSeqId],
        );
      }
    });

    if (deletedAssetIds.isNotEmpty) {
      const assetCacheDao = AssetCacheDao();
      for (final assetId in deletedAssetIds) {
        await assetCacheDao.cleanupOrphanedAsset(assetId);
      }
    }
    searchRevision.value++;
  }

  /// Server-acknowledged messages first, ordered by seq_id ascending, then
  /// pending messages ordered by created_at.
  ///
  /// Messages removed with "Delete for me" are excluded unless
  /// [includeLocallyDeleted] is set (used only to keep reply quotes of
  /// still-visible messages intact).
  Future<List<MessageRow>> getMessagesForConversation(
    String conversationId, {
    bool includeLocallyDeleted = false,
  }) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: includeLocallyDeleted
          ? 'conversation_id = ?'
          : 'conversation_id = ? AND $notLocallyDeleted',
      whereArgs: [conversationId],
      orderBy:
          'CASE WHEN seq_id IS NULL THEN 1 ELSE 0 END ASC, seq_id ASC, created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// One page of a conversation's history, oldest first, for paged display.
  ///
  /// Server-sequenced rows with `seq_id < beforeSeqId` (all when null) and
  /// `seq_id >= fromSeqId` (no floor when null), newest [limit] of them
  /// (all when null). [hasOlder] is whether sequenced rows exist below the
  /// page. With [includeUnsequenced], rows without a seq_id (pending sends)
  /// follow, ordered by created_at, like [getMessagesForConversation].
  ///
  /// Rows hidden with "Delete for me" are included: the caller filters them
  /// and still needs them for reply quotes. Uses idx_messages_conv_seq.
  Future<({List<MessageRow> rows, bool hasOlder})> getMessagesPage(
    String conversationId, {
    int? limit,
    int? beforeSeqId,
    int? fromSeqId,
    bool includeUnsequenced = false,
  }) async {
    final db = await AppDatabase.instance.database;
    final where = StringBuffer('conversation_id = ? AND seq_id IS NOT NULL');
    final args = <Object>[conversationId];
    if (beforeSeqId != null) {
      where.write(' AND seq_id < ?');
      args.add(beforeSeqId);
    }
    if (fromSeqId != null) {
      where.write(' AND seq_id >= ?');
      args.add(fromSeqId);
    }
    final newestFirst = await db.query(
      'messages',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'seq_id DESC',
      limit: limit == null ? null : limit + 1,
    );

    var hasOlder = false;
    var pageRows = newestFirst;
    if (limit != null && newestFirst.length > limit) {
      hasOlder = true;
      pageRows = newestFirst.sublist(0, limit);
    } else if (fromSeqId != null) {
      final below = await db.query(
        'messages',
        columns: ['seq_id'],
        where: 'conversation_id = ? AND seq_id IS NOT NULL AND seq_id < ?',
        whereArgs: [conversationId, fromSeqId],
        limit: 1,
      );
      hasOlder = below.isNotEmpty;
    }

    final rows = [
      for (final map in pageRows.reversed) MessageRow.fromMap(map),
    ];
    if (includeUnsequenced) {
      final pending = await db.query(
        'messages',
        where: 'conversation_id = ? AND seq_id IS NULL',
        whereArgs: [conversationId],
        orderBy: 'created_at ASC',
      );
      rows.addAll(pending.map(MessageRow.fromMap));
    }
    return (rows: rows, hasOlder: hasOlder);
  }

  /// Rows of [conversationId] with the given seq ids (hidden ones included),
  /// for resolving reply quotes whose original is outside a loaded page.
  Future<List<MessageRow>> getMessagesBySeqIds(
    String conversationId,
    Iterable<int> seqIds,
  ) async {
    final ids = seqIds.toSet().toList();
    if (ids.isEmpty) return const [];
    final db = await AppDatabase.instance.database;
    final result = <MessageRow>[];
    const chunk = 500;
    for (var i = 0; i < ids.length; i += chunk) {
      final part = ids.sublist(i, min(i + chunk, ids.length));
      final rows = await db.query(
        'messages',
        where: 'conversation_id = ? AND seq_id IN '
            '(${List.filled(part.length, '?').join(',')})',
        whereArgs: [conversationId, ...part],
      );
      result.addAll(rows.map(MessageRow.fromMap));
    }
    return result;
  }

  Future<List<MessageRow>> getPendingMessages(String conversationId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where: "conversation_id = ? AND status = 'PENDING'",
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// All still-PENDING rows across every conversation for [senderId], oldest first — the
  /// reconnect outbox source (SEND_BATCH, contract §6.1/§14.6). Excludes local_file:
  /// attachment references that have not yet been uploaded to the server.
  /// Fail-closed: missing/empty senderId returns an empty list.
  Future<List<MessageRow>> getAllPendingMessages({
    required String senderId,
  }) async {
    if (senderId.trim().isEmpty) {
      return [];
    }
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where:
          "status = 'PENDING' AND sender_id = ? AND (asset_id IS NULL OR asset_id NOT LIKE 'local_file:%')",
      whereArgs: [senderId.trim()],
      orderBy: 'created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// The rows [getAllPendingMessages] leaves out: attachments whose file is
  /// not uploaded yet, oldest first.
  Future<List<MessageRow>> getPendingLocalAttachments({
    required String senderId,
  }) async {
    if (senderId.trim().isEmpty) return [];
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'messages',
      where:
          "status = 'PENDING' AND seq_id IS NULL AND sender_id = ? "
          "AND asset_id LIKE 'local_file:%'",
      whereArgs: [senderId.trim()],
      orderBy: 'created_at ASC',
    );
    return rows.map(MessageRow.fromMap).toList();
  }

  /// The row [getLatestMessagesForConversations] would return for one
  /// conversation, without reading its whole history: the same order puts
  /// unsequenced (pending) rows after every sequenced one, oldest first, so
  /// the last row is the newest pending row if there is one, else the
  /// highest seq_id. Hidden ("Delete for me") rows are skipped as there.
  /// Two indexed LIMIT 1 lookups instead of decoding every message.
  Future<MessageRow?> getLatestMessageForConversation(
    String conversationId,
  ) async {
    final db = await AppDatabase.instance.database;
    final pending = await db.query(
      'messages',
      where: 'conversation_id = ? AND seq_id IS NULL',
      whereArgs: [conversationId],
      // rowid breaks created_at ties like the full query's scan order.
      orderBy: 'created_at DESC, rowid DESC',
      limit: 1,
    );
    if (pending.isNotEmpty) return MessageRow.fromMap(pending.first);

    final sequenced = await db.query(
      'messages',
      where: 'conversation_id = ? AND seq_id IS NOT NULL AND '
          '$notLocallyDeleted',
      whereArgs: [conversationId],
      orderBy: 'seq_id DESC',
      limit: 1,
    );
    return sequenced.isEmpty ? null : MessageRow.fromMap(sequenced.first);
  }

  /// Returns the latest message for each conversation.
  Future<Map<String, MessageRow>> getLatestMessagesForConversations(
    List<String> conversationIds,
  ) async {
    if (conversationIds.isEmpty) return {};
    final db = await AppDatabase.instance.database;
    final ids = conversationIds.toSet().toList();

    // Same result as reading every row (ordered sequenced-first by seq_id,
    // then pending by created_at) and keeping each conversation's last
    // one, without decoding whole histories: per conversation, the newest
    // pending row if any, else the highest visible seq_id (hidden "Delete
    // for me" rows never become the preview). Each part is an indexed
    // LIMIT 1; one statement per batch keeps round trips low.
    const batch = 100; // 2 compound terms each, under SQLite's 500
    final latest = <String, MessageRow>{};
    for (var i = 0; i < ids.length; i += batch) {
      final part = ids.sublist(i, min(i + batch, ids.length));
      final terms = <String>[];
      final args = <Object>[];
      for (final id in part) {
        terms.add(
          'SELECT * FROM (SELECT messages.*, 0 AS preview_rank FROM messages '
          'WHERE conversation_id = ? AND seq_id IS NULL '
          'ORDER BY created_at DESC, rowid DESC LIMIT 1)',
        );
        terms.add(
          'SELECT * FROM (SELECT messages.*, 1 AS preview_rank FROM messages '
          'WHERE conversation_id = ? AND seq_id IS NOT NULL '
          'AND $notLocallyDeleted ORDER BY seq_id DESC LIMIT 1)',
        );
        args
          ..add(id)
          ..add(id);
      }
      final rows = await db.rawQuery(terms.join(' UNION ALL '), args);
      for (final row in rows) {
        final message = MessageRow.fromMap(row);
        final pending = (row['preview_rank'] as num?)?.toInt() == 0;
        // A pending row outranks the sequenced one.
        if (pending || !latest.containsKey(message.conversationId)) {
          latest[message.conversationId] = message;
        }
      }
    }
    return latest;
  }

  /// Handles tombstones from MESSAGE_DELETED and BATCH_PUSH.deleted_seq_ids.
  ///
  /// Important:
  /// This intentionally does NOT hard-delete the row. It preserves the
  /// original local_id / conversation_id / sender_id / seq_id / created_at
  /// so the UI can keep the message in its chronological position and render
  /// "This message was deleted" after reopening the conversation.
  ///
  /// The original content and attachment reference are cleared so deleted
  /// images, PDFs, voice notes, and other files are no longer visible.
  ///
  /// The row update runs inside a transaction — the caller sends
  /// DELETE_ACK / SYNC_ACK only after this method returns, matching the
  /// backend's "ack only after local deletion succeeded" requirement.
  /// Asset-cache file cleanup runs after COMMIT (filesystem is not
  /// transactional).
  Future<void> deleteMessagesBySeqIds(
    String conversationId,
    List<int> seqIds,
  ) async {
    if (seqIds.isEmpty) return;

    final db = await AppDatabase.instance.database;
    var assetIds = <String>{};

    await db.transaction((txn) async {
      assetIds = await _tombstoneBySeqIdsTx(txn, conversationId, seqIds);
    });

    const assetCacheDao = AssetCacheDao();
    for (final assetId in assetIds) {
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
    searchRevision.value++;
  }

  /// Applies an edit made by the message's sender (MESSAGE_EDITED). A
  /// message not stored here yet needs nothing: it will be downloaded with
  /// its new content. A deleted one stays deleted.
  Future<void> applyEdit(String conversationId, MessageEdit edit) async {
    final db = await AppDatabase.instance.database;
    final replaced = await db.transaction(
      (txn) => _applyEditTx(txn, conversationId, edit),
    );
    if (replaced != null) {
      await const AssetCacheDao().cleanupOrphanedAsset(replaced);
    }
    searchRevision.value++;
  }

  /// Returns the attachment the edit removed or replaced, if any (the
  /// caller cleans it up after COMMIT).
  Future<String?> _applyEditTx(
    Transaction txn,
    String conversationId,
    MessageEdit edit,
  ) async {
    const where =
        "conversation_id = ? AND seq_id = ? AND status != 'DELETED'";
    final whereArgs = [conversationId, edit.seqId];
    final existing = await txn.query(
      'messages',
      columns: ['asset_id'],
      where: where,
      whereArgs: whereArgs,
      limit: 1,
    );
    if (existing.isEmpty) return null;
    ChatRecentMessages.forget(conversationId);

    final oldAssetId = (existing.first['asset_id'] as String?)?.trim() ?? '';
    final assetChanged = oldAssetId != (edit.assetId ?? '');
    await txn.update(
      'messages',
      {
        'text': edit.text,
        'asset_id': edit.assetId,
        'is_edited': 1,
        // They describe the previous voice note.
        if (assetChanged) ...{'duration_ms': null, 'voice_waveform': null},
      },
      where: where,
      whereArgs: whereArgs,
    );
    return assetChanged && oldAssetId.isNotEmpty ? oldAssetId : null;
  }

  /// Undoes a text edit the server refused, unless the text has changed
  /// again since.
  Future<void> revertEdit(MessageRow original, String failedText) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      'messages',
      {'text': original.text, 'is_edited': original.isEdited ? 1 : 0},
      where:
          "conversation_id = ? AND seq_id = ? AND text = ? AND status != 'DELETED'",
      whereArgs: [original.conversationId, original.seqId, failedText],
    );
    ChatRecentMessages.forget(original.conversationId);
    searchRevision.value++;
  }

  /// Shared tombstone write used by MESSAGE_DELETED handling and sync page
  /// application. Returns the asset ids that lost their message reference
  /// (caller cleans those up after COMMIT).
  Future<Set<String>> _tombstoneBySeqIdsTx(
    Transaction txn,
    String conversationId,
    List<int> seqIds,
  ) async {
    if (seqIds.isNotEmpty) ChatRecentMessages.forget(conversationId);
    final normalizedSeqIds = seqIds.toSet().toList();
    final placeholders = List.filled(normalizedSeqIds.length, '?').join(', ');

    final assetRows = await txn.query(
      'messages',
      columns: ['asset_id'],
      where:
          'conversation_id = ? AND asset_id IS NOT NULL AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...normalizedSeqIds],
    );

    final now = _now();

    await txn.update(
      'messages',
      {
        'text': '',
        'asset_id': null,
        'voice_waveform': null,
        'reply_to_seq_id': null,
        'status': 'DELETED',
        'updated_at': now,
      },
      where: 'conversation_id = ? AND seq_id IN ($placeholders)',
      whereArgs: [conversationId, ...normalizedSeqIds],
    );
    await MessageReactionsDao.deleteForMessagesTx(
      txn,
      conversationId,
      normalizedSeqIds,
    );

    // If any deleted_seq_id does not exist locally yet (out-of-order delete
    // arriving before the message itself), insert a stub tombstone so that
    // subsequent sync/push upserts find status == 'DELETED' and drop the message.
    for (final seqId in normalizedSeqIds) {
      final existing = await txn.query(
        'messages',
        columns: ['local_id'],
        where: 'conversation_id = ? AND seq_id = ?',
        whereArgs: [conversationId, seqId],
        limit: 1,
      );
      if (existing.isEmpty) {
        // Its real time is unknown: take the message before it (else the one
        // after), so an old deletion is not filed under today.
        final near = await txn.rawQuery(
          'SELECT created_at FROM messages '
          'WHERE conversation_id = ? AND seq_id IS NOT NULL '
          "AND local_id NOT LIKE '$kUnseenDeletionPrefix%' "
          'ORDER BY seq_id > ?, ABS(seq_id - ?) LIMIT 1',
          [conversationId, seqId, seqId],
        );
        final when = near.firstOrNull?['created_at'] ?? now;
        await txn.insert(
          'messages',
          {
            'local_id': '$kUnseenDeletionPrefix${conversationId}_$seqId',
            'conversation_id': conversationId,
            'sender_id': '',
            'seq_id': seqId,
            'text': '',
            'status': 'DELETED',
            'created_at': when,
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    return assetRows
        .map((row) => row['asset_id']?.toString() ?? '')
        .where((assetId) => assetId.trim().isNotEmpty)
        .toSet();
  }

  /// Restores a message from an optimistic deletion when DELETE_FAILED is received.
  Future<void> restoreMessageFromDelete(MessageRow originalMessage) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      'messages',
      originalMessage.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    searchRevision.value++;
  }

  /// Hard-deletes a local row by local_id.
  ///
  /// This is still useful for local-only cleanup flows, such as removing an
  /// unsent/failed local draft. Server-confirmed message deletion by seq_id
  /// should use [deleteMessagesBySeqIds], which keeps a deleted placeholder.
  Future<void> deleteMessage(String localId) async {
    final db = await AppDatabase.instance.database;

    final rows = await db.query(
      'messages',
      columns: ['asset_id', 'conversation_id'],
      where: 'local_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    final assetId = rows.isNotEmpty ? rows.first['asset_id'] as String? : null;
    if (rows.isNotEmpty) {
      ChatRecentMessages.forget(rows.first['conversation_id'] as String);
    }

    await db.delete('messages', where: 'local_id = ?', whereArgs: [localId]);

    if (assetId != null) {
      const assetCacheDao = AssetCacheDao();
      await assetCacheDao.cleanupOrphanedAsset(assetId);
    }
    searchRevision.value++;
  }

  /// Count of messages from other members, per conversation, with
  /// seq_id > the caller's last_read_seq_id for that conversation.
  ///
  /// NOTE: this is a LOCALLY SYNCHRONIZED estimate — the backend has no
  /// unread-count contract, so the value is only as complete as the local
  /// message history.
  Future<Map<String, int>> getUnreadCounts(
    Map<String, int> conversationLastReadSeqIds,
    String currentUserId,
  ) async {
    if (conversationLastReadSeqIds.isEmpty) return {};
    final db = await AppDatabase.instance.database;
    final result = <String, int>{};

    // The same per-conversation COUNT (an index range scan each), sent as
    // one statement per batch instead of one query per conversation.
    final entries = conversationLastReadSeqIds.entries.toList();
    const batch = 100;
    for (var i = 0; i < entries.length; i += batch) {
      final part = entries.sublist(i, min(i + batch, entries.length));
      final terms = <String>[];
      final args = <Object>[];
      for (final entry in part) {
        terms.add(
          'SELECT ? AS conv, COUNT(*) AS cnt FROM messages '
          'WHERE conversation_id = ? AND sender_id != ? '
          'AND seq_id IS NOT NULL AND seq_id > ? AND status != ? '
          'AND $notLocallyDeleted',
        );
        args.addAll(
          [entry.key, entry.key, currentUserId, entry.value, 'DELETED'],
        );
      }
      final rows = await db.rawQuery(terms.join(' UNION ALL '), args);
      for (final row in rows) {
        result[row['conv'] as String] = (row['cnt'] as num?)?.toInt() ?? 0;
      }
    }
    return result;
  }
}
