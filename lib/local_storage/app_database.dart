import 'dart:io';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'tables.dart';

/// Opens (and creates, on first run) the local chat database, and gives
/// access to the on-disk folder where cached asset files are kept.
///
/// This class only knows how to open the database and run the schema.
/// It does not know anything about REST, WebSocket, or the rest of the app.
class AppDatabase {
  AppDatabase._internal();

  static final AppDatabase instance = AppDatabase._internal();

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) return existing;
    final opened = await _open();
    _db = opened;
    return opened;
  }

  Future<Database> _open() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dbPath = join(appDir.path, 'nexus_chat.db');

    return openDatabase(
      dbPath,
      version: 4,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final statement in Tables.createStatements) {
          await db.execute(statement);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // v1 → v2: messages.duration_ms — client-owned voice duration
        // (the backend contract has no duration field). Non-destructive:
        // existing rows keep everything; old messages simply have a NULL
        // duration until it is recomputed from locally cached audio.
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE messages ADD COLUMN duration_ms INTEGER',
          );
        }
        // v2 → v3: message_receipts — per-member delivery/read receipts
        // (backend MESSAGE_DELIVERED/MESSAGE_READ frames carry the acking
        // member in sender_id). Pure additive table: all existing
        // conversations/messages/members are preserved untouched.
        if (oldVersion < 3) {
          await db.execute(Tables.messageReceipts);
        }
        // v3 → v4: privacy_settings — local offline cache of user privacy choices.
        // Pure additive table: existing conversations/messages are untouched.
        if (oldVersion < 4) {
          await db.execute(Tables.privacySettings);
        }
      },
    );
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

  Future<void> close() async {
    final db = _db;
    if (db != null) {
      await db.close();
      _db = null;
    }
  }
}