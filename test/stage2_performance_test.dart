import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/local_storage/tables.dart';
import 'package:nexus/widgets/nexus_ui/nexus_backdrop.dart';
import 'package:nexus/widgets/nexus_ui/nexus_glass.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

Future<Database> openMemoryDb() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: AppDatabase.schemaVersion,
      singleInstance: false,
      onConfigure: AppDatabase.configureConnection,
      onCreate: (db, v) => AppDatabase.createSchema(db),
    ),
  );
  AppDatabase.instance.attachDatabaseForTesting(db, 'me');
  return db;
}

/// The queries as they were before Stage 2, kept as the reference.
Future<Map<String, MessageRow>> oldLatest(Database db, List<String> ids) async {
  final placeholders = List.filled(ids.length, '?').join(', ');
  final rows = await db.query(
    'messages',
    where: 'conversation_id IN ($placeholders) AND '
        '${MessagesDao.notLocallyDeleted}',
    whereArgs: ids,
    orderBy: 'conversation_id ASC, '
        'CASE WHEN seq_id IS NULL THEN 1 ELSE 0 END ASC, '
        'seq_id ASC, created_at ASC',
  );
  final latest = <String, MessageRow>{};
  for (final row in rows) {
    final m = MessageRow.fromMap(row);
    latest[m.conversationId] = m;
  }
  return latest;
}

Future<Map<String, int>> oldUnread(
  Database db,
  Map<String, int> lastRead,
  String me,
) async {
  final result = <String, int>{};
  for (final e in lastRead.entries) {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM messages '
      'WHERE conversation_id = ? AND sender_id != ? '
      'AND seq_id IS NOT NULL AND seq_id > ? AND status != ? '
      'AND ${MessagesDao.notLocallyDeleted}',
      [e.key, me, e.value, 'DELETED'],
    );
    result[e.key] = (rows.first['cnt'] as num).toInt();
  }
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
  });

  group('batched previews and unread counts equal the old queries', () {
    late Database db;
    late List<String> ids;
    late Map<String, int> lastRead;

    setUp(() async {
      db = await openMemoryDb();
      final random = Random(7);
      ids = [for (var c = 0; c < 230; c++) 'c$c']; // > 2 batches
      lastRead = {};
      final batch = db.batch();
      for (final id in ids) {
        batch.insert('conversations', {
          'id': id,
          'type': 'DIRECT',
          'title': id,
          'created_at': '2026-10-16T09:00:00Z',
        });
        final count = random.nextInt(12); // some conversations empty
        for (var s = 1; s <= count; s++) {
          final minute = random.nextInt(50).toString().padLeft(2, '0');
          batch.insert('messages', {
            'local_id': '$id-$s',
            'conversation_id': id,
            'sender_id': random.nextBool() ? 'me' : 'peer',
            'seq_id': s,
            'text': 't',
            'status': random.nextInt(6) == 0 ? 'DELETED' : 'DELIVERED',
            'created_at': '2026-10-16T09:$minute:00Z',
            'updated_at': '2026-10-16T09:$minute:00Z',
          });
          if (random.nextInt(4) == 0) {
            batch.insert('locally_deleted_messages', {
              'conversation_id': id,
              'seq_id': s,
              'deleted_at': '2026-10-16T09:00:00Z',
            });
          }
        }
        final pending = random.nextInt(3);
        for (var p = 0; p < pending; p++) {
          final minute = random.nextInt(3).toString().padLeft(2, '0');
          batch.insert('messages', {
            'local_id': '$id-p$p',
            'conversation_id': id,
            'sender_id': 'me',
            'text': 'p',
            'status': 'PENDING',
            'created_at': '2026-10-17T10:$minute:00Z', // ties likely
            'updated_at': '2026-10-17T10:$minute:00Z',
          });
        }
        lastRead[id] = random.nextInt(8);
      }
      await batch.commit(noResult: true);
    });
    tearDown(() async => db.close());

    test('previews', () async {
      const dao = MessagesDao();
      final expected = await oldLatest(db, ids);
      final actual = await dao.getLatestMessagesForConversations(ids);
      expect(actual.keys.toSet(), expected.keys.toSet());
      for (final id in expected.keys) {
        expect(actual[id]!.localId, expected[id]!.localId, reason: id);
      }
      // And the single-conversation lookup from Stage 1 agrees.
      for (final id in ids.take(40)) {
        expect(
          (await dao.getLatestMessageForConversation(id))?.localId,
          expected[id]?.localId,
          reason: id,
        );
      }
    });

    test('unread counts', () async {
      const dao = MessagesDao();
      expect(
        await dao.getUnreadCounts(lastRead, 'me'),
        await oldUnread(db, lastRead, 'me'),
      );
    });
  });

  group('schema v6: pending-outbox index', () {
    test('upgrading a v5 database keeps every row and adds the index',
        () async {
      final dir = await Directory.systemTemp.createTemp('nexus_v6_');
      final path = '${dir.path}/chat.db';
      final v5 = Tables.createStatements
          .where((s) => s != Tables.indexMessagesPending)
          .toList();
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 5,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, v) async {
            for (final s in v5) {
              await db.execute(s);
            }
          },
        ),
      );
      await old.insert('conversations', {
        'id': 'c1',
        'type': 'DIRECT',
        'title': 'c1',
        'created_at': '2026-10-16T09:00:00Z',
      });
      for (var i = 0; i < 3; i++) {
        await old.insert('messages', {
          'local_id': 'm$i',
          'conversation_id': 'c1',
          'sender_id': 'me',
          'text': 'hi $i',
          'status': 'PENDING',
          'created_at': '2026-10-16T09:0$i:00Z',
          'updated_at': '2026-10-16T09:0$i:00Z',
        });
      }
      await old.close();

      final upgraded = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          onConfigure: AppDatabase.configureConnection,
          onUpgrade: (db, oldVersion, _) =>
              AppDatabase.upgradeSchema(db, oldVersion),
        ),
      );
      AppDatabase.instance.attachDatabaseForTesting(upgraded, 'me');

      final indexes = await upgraded.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND name = 'idx_messages_pending'",
      );
      expect(indexes, hasLength(1));
      final outbox =
          await const MessagesDao().getAllPendingMessages(senderId: 'me');
      expect(outbox.map((r) => r.localId), ['m0', 'm1', 'm2']);

      final plan = await upgraded.rawQuery(
        "EXPLAIN QUERY PLAN SELECT * FROM messages WHERE status = 'PENDING' "
        "AND sender_id = ? AND (asset_id IS NULL OR asset_id NOT LIKE "
        "'local_file:%') ORDER BY created_at ASC",
        ['me'],
      );
      final detail = plan.map((r) => r['detail']).join(' | ');
      expect(detail, contains('idx_messages_pending'));
      expect(detail, isNot(contains('TEMP B-TREE')));

      await upgraded.close();
      await dir.delete(recursive: true);
    });
  });

  testWidgets('grouped glass rows share their group\'s backdrop key; '
      'ungrouped glass keeps its own', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NexusBackdrop(
          child: BackdropGroup(
            child: ListView(
              children: [
                for (var i = 0; i < 3; i++)
                  const GlassSurface(
                    groupedBackdrop: true,
                    child: SizedBox(height: 40),
                  ),
                const GlassSurface(child: SizedBox(height: 40)),
              ],
            ),
          ),
        ),
      ),
    ));

    final group = tester.widget<BackdropGroup>(find.byType(BackdropGroup));
    final layers = <BackdropKey?>[
      for (final element in find.byType(BackdropFilter).evaluate())
        (element.renderObject! as RenderBackdropFilter).backdropKey,
    ];
    expect(layers, hasLength(4));
    expect(layers.take(3), everyElement(same(group.backdropKey)));
    expect(layers.last, isNot(same(group.backdropKey)));
  });
}
