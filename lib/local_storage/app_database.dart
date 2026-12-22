import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../services/token_storage.dart';
import 'tables.dart';

/// Opens (and creates, on first run) the local account-scoped chat database,
/// and gives access to the on-disk folder where cached asset files are kept.
///
/// This class only knows how to open the database and run the schema.
/// It does not know anything about REST, WebSocket, or the rest of the app.
class AppDatabase {
  AppDatabase._internal();

  static final AppDatabase instance = AppDatabase._internal();

  Database? _db;
  String? _currentUserId;
  String? _openingUserId;
  Completer<Database>? _openCompleter;

  /// [TokenStorage.tokensVersion] at the moment the open handle's owner was
  /// last confirmed from the stored token; null when unconfirmed.
  int? _verifiedTokensVersion;

  Future<Database> get database async {
    // Hot path (every DAO call): the handle is open and the tokens have not
    // been written or cleared since its owner was confirmed, so the session
    // user is unchanged — no secure-storage read or JWT decode needed.
    final db = _db;
    if (db != null &&
        db.isOpen &&
        _currentUserId != null &&
        _verifiedTokensVersion == TokenStorage.tokensVersion) {
      return db;
    }

    final versionAtRead = TokenStorage.tokensVersion;
    final userId = await TokenStorage().getUserId();
    if (userId == null || userId.trim().isEmpty) {
      throw StateError(
        'AppDatabase: Cannot access chat database without an authenticated user session.',
      );
    }

    final targetId = userId.trim();

    // 1. Return existing handle if already open for this user.
    if (_db != null && _currentUserId == targetId && _db!.isOpen) {
      _verifiedTokensVersion = versionAtRead;
      return _db!;
    }

    // 2. If an open is already in-flight for this user, wait for it.
    if (_openCompleter != null && _openingUserId == targetId) {
      return _openCompleter!.future;
    }

    final completer = Completer<Database>();
    _openCompleter = completer;
    _openingUserId = targetId;

    try {
      // If a database is open for a different user, close it first.
      if (_db != null) {
        await _db!.close();
        _db = null;
        _currentUserId = null;
      }

      final opened = await _open(targetId);

      // Guard against session change while opening.
      if (_openingUserId != targetId) {
        await opened.close();
        throw StateError(
          'AppDatabase: User session changed during database open.',
        );
      }

      _db = opened;
      _currentUserId = targetId;
      _verifiedTokensVersion = versionAtRead;
      completer.complete(opened);
      return opened;
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_openCompleter, completer)) {
        _openCompleter = null;
        _openingUserId = null;
      }
    }
  }

  Future<Database?> databaseForAccount(String accountId) async {
    final db = await database;
    return identical(_db, db) && _currentUserId == accountId ? db : null;
  }

  Future<Database> _open(String userId) async {
    final appDir = await getApplicationDocumentsDirectory();
    final targetPath = join(appDir.path, 'nexus_chat_$userId.db');
    final legacyPath = join(appDir.path, 'nexus_chat.db');

    // One-time legacy database migration:
    // If nexus_chat_$userId.db does not exist, but legacy nexus_chat.db exists,
    // verify ownership before renaming.
    final targetFile = File(targetPath);
    final legacyFile = File(legacyPath);

    if (!await targetFile.exists() && await legacyFile.exists()) {
      await _migrateLegacyDatabaseIfOwned(legacyPath, targetPath, userId);
    }

    return openDatabase(
      targetPath,
      version: schemaVersion,
      onConfigure: configureConnection,
      onCreate: (db, version) => createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) =>
          upgradeSchema(db, oldVersion),
    );
  }

  /// Current schema version. Bump together with [upgradeSchema].
  static const int schemaVersion = 13;

  static Future<void> configureConnection(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    // The push handler's background isolate may write while the app's own
    // connection holds a lock: wait for it (up to 5 s) instead of failing
    // with SQLITE_BUSY. rawQuery: on Android a PRAGMA that returns a row
    // cannot go through execute().
    await db.rawQuery('PRAGMA busy_timeout = 5000');
  }

  /// Fresh install: the full current schema.
  static Future<void> createSchema(Database db) async {
    for (final statement in Tables.createStatements) {
      await db.execute(statement);
    }
  }

  /// Non-destructive, additive upgrades from [oldVersion] to the current
  /// schema. Exposed statically so the exact migration code can be tested
  /// against a real SQLite database.
  static Future<void> upgradeSchema(Database db, int oldVersion) async {
    // Sqflite can lower user_version on an app rollback while keeping later
    // tables and columns. Replay additive upgrades against the actual schema.
    // v1 → v2: messages.duration_ms — client-owned voice duration
    // (the backend contract has no duration field). Non-destructive:
    // existing rows keep everything; old messages simply have a NULL
    // duration until it is recomputed from locally cached audio.
    if (oldVersion < 2) {
      await _addColumns(db, 'messages', ['duration_ms']);
    }
    // v2 → v3: message_receipts — per-member delivery/read receipts
    // (backend MESSAGE_DELIVERED/MESSAGE_READ frames carry the acking
    // member in sender_id). Pure additive table: all existing
    // conversations/messages/members are preserved untouched.
    if (oldVersion < 3) {
      await _ensureTable(db, Tables.messageReceipts);
    }
    // v3 → v4: privacy_settings — local offline cache of user privacy choices.
    // Pure additive table: existing conversations/messages are untouched.
    if (oldVersion < 4) {
      await _ensureTable(db, Tables.privacySettings);
    }
    // v4 → v5: locally_deleted_messages — "Delete for me". Pure additive
    // table: no message row is modified, so every existing message stays
    // visible until the user hides it.
    if (oldVersion < 5) {
      await _ensureTable(db, Tables.locallyDeletedMessages);
    }
    // v5 → v6: idx_messages_pending — an index only (IF NOT EXISTS), no
    // table or row is touched.
    if (oldVersion < 6) {
      await db.execute(Tables.indexMessagesPending);
    }
    // v6 → v7: cache image dimensions when known.
    if (oldVersion < 7) {
      await _addColumns(db, 'asset_cache', ['pixel_width', 'pixel_height']);
    }
    if (oldVersion < 8) {
      await _addColumns(db, 'messages', ['voice_waveform'], type: 'BLOB');
    }
    // v8 → v9: forwarded flag and emoji reactions (backend chat update).
    // Additive only: existing messages read as not forwarded, no reactions.
    if (oldVersion < 9) {
      await _addColumns(
        db,
        'messages',
        ['is_forwarded'],
        type: 'INTEGER NOT NULL DEFAULT 0',
      );
      await _ensureTable(db, Tables.messageReactions);
    }
    // v9 → v10: edited flag. Additive only: existing messages read as not
    // edited.
    if (oldVersion < 10) {
      await _addColumns(
        db,
        'messages',
        ['is_edited'],
        type: 'INTEGER NOT NULL DEFAULT 0',
      );
    }
    // v10 → v11: api_cache — saved answers for offline Home / Workspaces.
    // Pure additive table.
    if (oldVersion < 11) {
      await _ensureTable(db, Tables.apiCache);
    }
    if (oldVersion < 12) {
      await db.execute(Tables.indexSearchTime);
      await db.execute(Tables.indexSearchChatTime);
    }
    // v12 → v13: which receipt times were only inferred. Both times written
    // in one go are the same to the microsecond: that delivery time was
    // copied from the read.
    if (oldVersion < 13) {
      await _ensureTable(db, Tables.messageReceipts);
      await _addColumns(
        db,
        'message_receipts',
        ['delivered_inferred', 'read_inferred'],
        type: 'INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'UPDATE message_receipts SET delivered_inferred = 1 '
        'WHERE delivered_at = read_at',
      );
    }
  }

  static Future<void> _ensureTable(Database db, String statement) =>
      db.execute(statement.replaceFirst('CREATE TABLE ', 'CREATE TABLE IF NOT EXISTS '));

  static Future<void> _addColumns(
    Database db,
    String table,
    List<String> columns, {
    String type = 'INTEGER',
  }) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final existing = info.map((column) => column['name']).toSet();
    for (final column in columns) {
      if (!existing.contains(column)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
      }
    }
  }

  /// Test seam: uses an already-open database (e.g. in-memory SQLite) as
  /// this account's database, bypassing path_provider and the token lookup.
  /// [userId] must match what TokenStorage reports for the test session.
  @visibleForTesting
  void attachDatabaseForTesting(Database db, String userId) {
    _db = db;
    _currentUserId = userId;
    // The next access still confirms the owner from the stored token.
    _verifiedTokensVersion = null;
  }

  Future<void> _migrateLegacyDatabaseIfOwned(
    String legacyPath,
    String targetPath,
    String userId,
  ) async {
    try {
      var isOwner = false;
      try {
        final legacyDb = await openReadOnlyDatabase(legacyPath);
        try {
          // Check privacy_settings
          final privacyRows = await legacyDb.query(
            'privacy_settings',
            columns: ['user_id'],
            limit: 1,
          );
          if (privacyRows.isNotEmpty) {
            final ownerId = privacyRows.first['user_id'] as String?;
            if (ownerId == userId) {
              isOwner = true;
            }
          }

          // If privacy_settings was empty, check conversation_members cursors
          if (!isOwner) {
            final memberRows = await legacyDb.rawQuery(
              'SELECT user_id FROM conversation_members '
              'WHERE (last_read_seq_id > 0 OR last_synced_seq_id > 0) '
              'LIMIT 1',
            );
            if (memberRows.isNotEmpty) {
              final activeUserId = memberRows.first['user_id'] as String?;
              if (activeUserId == userId) {
                isOwner = true;
              }
            }
          }
        } finally {
          await legacyDb.close();
        }
      } catch (e) {
        debugPrint('AppDatabase: Legacy DB inspection error: $e');
      }

      if (isOwner) {
        debugPrint(
          'AppDatabase: Migrating legacy nexus_chat.db -> nexus_chat_$userId.db',
        );
        final legacyFile = File(legacyPath);
        await legacyFile.rename(targetPath);

        // Also rename or clean companion files if present
        final journalFile = File('$legacyPath-journal');
        if (await journalFile.exists()) {
          try {
            await journalFile.rename('$targetPath-journal');
          } catch (_) {
            await journalFile.delete().catchError((_) => journalFile);
          }
        }
        final walFile = File('$legacyPath-wal');
        if (await walFile.exists()) {
          try {
            await walFile.rename('$targetPath-wal');
          } catch (_) {
            await walFile.delete().catchError((_) => walFile);
          }
        }
        final shmFile = File('$legacyPath-shm');
        if (await shmFile.exists()) {
          try {
            await shmFile.delete().catchError((_) => shmFile);
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('AppDatabase: Migration failed, will open fresh database: $e');
    }
  }

  /// Folder where downloaded asset files should be saved.
  /// Creates the folder if it does not exist yet.
  Future<Directory> assetsDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(join(appDir.path, 'assets'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Wipes all local chat data in strict child-to-parent order for the
  /// currently authenticated account.
  ///
  /// Foreign-key enforcement is already active on the connection via
  /// [openDatabase]'s onConfigure callback. Tables are deleted in strict
  /// dependency order to prevent constraint errors. After committing the DB
  /// transaction, cached on-disk media directories are purged.
  Future<void> clearAllData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('message_receipts');
      await txn.delete('locally_deleted_messages');
      await txn.delete('messages');
      await txn.delete('conversation_members');
      await txn.delete('conversations');
      await txn.delete('workspace_asset_cache');
      await txn.delete('asset_cache');
      await txn.delete('users');
      await txn.delete('privacy_settings');
    });

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final assetsDir = Directory(join(appDir.path, 'assets'));
      if (await assetsDir.exists()) {
        final entries = assetsDir.listSync();
        for (final entry in entries) {
          try {
            entry.deleteSync(recursive: true);
          } catch (_) {}
        }
      }

      final chatAssetsDir = Directory(join(appDir.path, 'chat_assets'));
      if (await chatAssetsDir.exists()) {
        final entries = chatAssetsDir.listSync();
        for (final entry in entries) {
          try {
            entry.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> close() async {
    _currentUserId = null;
    _openingUserId = null;
    _verifiedTokensVersion = null;
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
