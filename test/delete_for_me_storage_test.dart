import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/chat_schema_v4_v5.dart';

/// Real SQLite (in-memory or temp files) — these tests prove the persistence
/// and synchronization guarantees of "Delete for me" against the actual
/// schema, migration and DAO code, not mocks.
String jwtFor(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

const dao = MessagesDao();
const me = 'me';
const peer = 'peer';

MessageRow row(
  String id, {
  String conv = 'c1',
  String sender = peer,
  int? seq,
  String text = 'hi',
  String? asset,
  int? replyTo,
  String status = 'DELIVERED',
}) =>
    MessageRow(
      localId: id,
      conversationId: conv,
      senderId: sender,
      seqId: seq,
      text: text,
      assetId: asset,
      replyToSeqId: replyTo,
      status: status,
      createdAt: '2026-10-16T09:00:0${seq ?? 0}Z',
      updatedAt: '2026-10-16T09:00:0${seq ?? 0}Z',
    );

Future<Database> openFresh([String path = inMemoryDatabasePath]) =>
    databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );

Future<void> seedConversation(Database db, String id) => db.insert(
      'conversations',
      {'id': id, 'type': 'GROUP', 'title': id, 'created_at': '2026-10-16'},
    );

Future<void> insertRows(Database db, List<MessageRow> rows) async {
  for (final r in rows) {
    await db.insert('messages', r.toMap());
  }
}

Future<List<String>> visibleIds(String conv) async =>
    (await dao.getMessagesForConversation(conv)).map((r) => r.localId).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor(me)});
    db = await openFresh();
    AppDatabase.instance.attachDatabaseForTesting(db, me);
    await seedConversation(db, 'c1');
    await seedConversation(db, 'c2');
  });

  tearDown(() async {
    await db.close();
  });

  group('hiding a message', () {
    test('removes it from visible history but keeps the canonical row',
        () async {
      await insertRows(db, [
        row('a', seq: 1),
        row('b', seq: 2, text: 'secret', asset: 'asset-1'),
        row('c', seq: 3),
      ]);

      expect(await dao.hideMessageForMe('c1', 2), isTrue);

      expect(await visibleIds('c1'), ['a', 'c']);

      // The row is untouched: not tombstoned, content and attachment intact.
      final stored = await db.query('messages', where: "local_id = 'b'");
      expect(stored.single['status'], 'DELIVERED');
      expect(stored.single['text'], 'secret');
      expect(stored.single['asset_id'], 'asset-1');

      // Other messages unchanged.
      expect((await db.query('messages')).length, 3);
    });

    test('hiding is idempotent and per conversation', () async {
      await insertRows(db, [
        row('a', seq: 1),
        row('x', conv: 'c2', seq: 1),
      ]);

      expect(await dao.hideMessageForMe('c1', 1), isTrue);
      expect(await dao.hideMessageForMe('c1', 1), isTrue);

      expect(await dao.getLocallyDeletedSeqIds('c1'), {1});
      expect(await visibleIds('c1'), isEmpty);
      expect(await visibleIds('c2'), ['x'],
          reason: 'same seq_id in another conversation is a different message');
      expect((await db.query('locally_deleted_messages')).length, 1);
    });

    test('cannot hide what is not stored or has no server identity', () async {
      await insertRows(db, [row('pending', seq: null, status: 'PENDING')]);

      expect(await dao.hideMessageForMe('c1', 99), isFalse);
      expect(await dao.hideMessageForMe('c1', 0), isFalse);
      expect(await dao.hideMessageForMe('', 1), isFalse);
      expect(await dao.getLocallyDeletedSeqIds('c1'), isEmpty);
      expect(await visibleIds('c1'), ['pending']);
    });

    test('includeLocallyDeleted still returns it (used to keep reply quotes)',
        () async {
      await insertRows(db, [row('a', seq: 1)]);
      await dao.hideMessageForMe('c1', 1);

      final all =
          await dao.getMessagesForConversation('c1', includeLocallyDeleted: true);
      expect(all.map((r) => r.localId), ['a']);
    });

    test('works for every message type stored as a row (text, media, voice)',
        () async {
      await insertRows(db, [
        row('text', seq: 1),
        row('image', seq: 2, text: '', asset: 'img-1'),
        row('voice', seq: 3, text: '', asset: 'voice-1'),
        row('mine', seq: 4, sender: me, status: 'SENT'),
      ]);

      for (final seq in [1, 2, 3, 4]) {
        expect(await dao.hideMessageForMe('c1', seq), isTrue);
      }

      expect(await visibleIds('c1'), isEmpty);
      expect((await db.query('messages')).length, 4);
    });
  });

  group('synchronization cannot resurrect a hidden message', () {
    test('a re-delivered copy (push / replay) stays hidden', () async {
      await insertRows(db, [row('a', seq: 1, text: 'v1')]);
      await dao.hideMessageForMe('c1', 1);

      // Same message arrives again, possibly with a different local id.
      await dao.upsertIncomingMessage(row('a', seq: 1, text: 'v1'));
      await dao.upsertIncomingMessage(row('a-replayed', seq: 1, text: 'v1'));

      expect(await visibleIds('c1'), isEmpty);
      expect((await db.query('messages')).length, 1,
          reason: 'de-duplicated against the retained canonical row');
    });

    test('a sync page that includes it again keeps it hidden and applies the rest',
        () async {
      await insertRows(db, [row('a', seq: 1)]);
      await dao.hideMessageForMe('c1', 1);

      await dao.applySyncPage(
        'c1',
        me,
        ownMessages: const [],
        incomingMessages: [row('a', seq: 1), row('b', seq: 2)],
        deletedSeqIds: const [],
      );

      expect(await visibleIds('c1'), ['b']);
    });

    test('a message that was hidden stays hidden if the server deletes it for everyone',
        () async {
      await insertRows(db, [row('a', seq: 1, text: 'x', asset: 'f1')]);
      await dao.hideMessageForMe('c1', 1);

      await dao.deleteMessagesBySeqIds('c1', [1]);

      expect(await visibleIds('c1'), isEmpty);
      final stored = await db.query('messages', where: "local_id = 'a'");
      expect(stored.single['status'], 'DELETED',
          reason: 'the server-authoritative tombstone still applies');
    });

    test('older history fetched later stays consistent (ordering and paging)',
        () async {
      await insertRows(db, [row('m5', seq: 5), row('m6', seq: 6)]);
      await dao.hideMessageForMe('c1', 5);

      await dao.applySyncPage(
        'c1',
        me,
        ownMessages: const [],
        incomingMessages: [row('m1', seq: 1), row('m5', seq: 5), row('m3', seq: 3)],
        deletedSeqIds: const [],
      );

      expect(await visibleIds('c1'), ['m1', 'm3', 'm6']);
    });
  });

  group('previews and unread counts', () {
    test('the preview falls back to the newest visible message', () async {
      await insertRows(db, [
        row('a', seq: 1, text: 'first'),
        row('b', seq: 2, text: 'second'),
        row('c', seq: 3, text: 'third'),
      ]);

      expect((await dao.getLatestMessagesForConversations(['c1']))['c1']!.text,
          'third');

      await dao.hideMessageForMe('c1', 3);
      expect((await dao.getLatestMessagesForConversations(['c1']))['c1']!.text,
          'second');

      await dao.hideMessageForMe('c1', 2);
      await dao.hideMessageForMe('c1', 1);
      expect(await dao.getLatestMessagesForConversations(['c1']), isEmpty);
    });

    test('hidden incoming messages are not counted as unread', () async {
      await insertRows(db, [
        row('a', seq: 1),
        row('b', seq: 2),
        row('c', seq: 3),
        row('mine', seq: 4, sender: me),
      ]);
      expect((await dao.getUnreadCounts({'c1': 0}, me))['c1'], 3);

      await dao.hideMessageForMe('c1', 2);
      expect((await dao.getUnreadCounts({'c1': 0}, me))['c1'], 2);
    });
  });

  group('replies and attachments', () {
    test('a reply to a hidden message stays visible and keeps its link',
        () async {
      await insertRows(db, [
        row('orig', seq: 3, text: 'original'),
        row('reply', seq: 5, text: 'answer', replyTo: 3),
      ]);

      await dao.hideMessageForMe('c1', 3);

      final visible = await dao.getMessagesForConversation('c1');
      expect(visible.map((r) => r.localId), ['reply']);
      expect(visible.single.replyToSeqId, 3, reason: 'relationship intact');
    });

    test('the shared attachment reference and cache row are not removed',
        () async {
      await db.insert('asset_cache', {
        'asset_id': 'asset-1',
        'file_name': 'report.pdf',
        'download_state': 'DOWNLOADED',
      });
      await insertRows(db, [row('doc', seq: 1, text: '', asset: 'asset-1')]);

      await dao.hideMessageForMe('c1', 1);

      expect((await db.query('asset_cache')).length, 1);
      final stored = await db.query('messages', where: "local_id = 'doc'");
      expect(stored.single['asset_id'], 'asset-1');
    });

    test('receipts of a hidden message of mine are preserved', () async {
      await insertRows(db, [row('mine', seq: 1, sender: me, status: 'SENT')]);
      await db.insert('message_receipts', {
        'conversation_id': 'c1',
        'seq_id': 1,
        'user_id': peer,
        'delivered_at': '2026-10-16',
        'read_at': '2026-10-16',
      });

      await dao.hideMessageForMe('c1', 1);

      expect((await db.query('message_receipts')).length, 1);
    });
  });

  group('account isolation', () {
    test('hidden messages of one account never affect another account',
        () async {
      await insertRows(db, [row('a', seq: 1)]);
      await dao.hideMessageForMe('c1', 1);
      expect(await visibleIds('c1'), isEmpty);

      // Another account signs in: it has its own database FILE (the app
      // names it nexus_chat_<userId>.db), here a separate temp file.
      final dir = await Directory.systemTemp.createTemp('nexus_other_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final other = await openFresh('${dir.path}${Platform.pathSeparator}other.db');
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('other')});
      AppDatabase.instance.attachDatabaseForTesting(other, 'other');
      await seedConversation(other, 'c1');
      await insertRows(other, [row('a', seq: 1)]);

      expect(await visibleIds('c1'), ['a']);
      expect(await dao.getLocallyDeletedSeqIds('c1'), isEmpty);

      await other.close();
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor(me)});
      AppDatabase.instance.attachDatabaseForTesting(db, me);
      expect(await visibleIds('c1'), isEmpty);
    });

    test('clearing local data also clears the hidden records', () async {
      await insertRows(db, [row('a', seq: 1)]);
      await dao.hideMessageForMe('c1', 1);

      await AppDatabase.instance.clearAllData();

      expect((await db.query('locally_deleted_messages')), isEmpty);
    });

    test('deleting a conversation removes its hidden records (cascade)',
        () async {
      await insertRows(db, [row('a', seq: 1)]);
      await dao.hideMessageForMe('c1', 1);

      await db.delete('conversations', where: "id = 'c1'");

      expect(await db.query('locally_deleted_messages'), isEmpty);
    });
  });

  group('survives an app restart and a schema upgrade', () {
    late Directory dir;

    setUp(() async => dir = await Directory.systemTemp.createTemp('nexus_dfm_'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('the hidden state is still there after closing and reopening the file',
        () async {
      final path = '${dir.path}${Platform.pathSeparator}chat.db';

      var file = await openFresh(path);
      AppDatabase.instance.attachDatabaseForTesting(file, me);
      await seedConversation(file, 'c1');
      await insertRows(file, [row('a', seq: 1), row('b', seq: 2)]);
      await dao.hideMessageForMe('c1', 1);
      await file.close(); // "app restart"

      file = await openFresh(path);
      AppDatabase.instance.attachDatabaseForTesting(file, me);

      expect(await visibleIds('c1'), ['b']);
      expect(await dao.getLocallyDeletedSeqIds('c1'), {1});
      await file.close();
    });

    test('a pending waveform survives reopen, retry and server acknowledgement',
        () async {
      final path = '${dir.path}/voice.db';
      final waveform = Uint8List.fromList([0, 35, 220, 80]);
      var file = await openFresh(path);
      AppDatabase.instance.attachDatabaseForTesting(file, me);
      await seedConversation(file, 'c1');
      await dao.insertPendingMessage(MessageRow(
        localId: 'voice',
        conversationId: 'c1',
        senderId: me,
        assetId: 'local_file:/voice.m4a',
        voiceWaveform: waveform,
        status: 'PENDING',
        createdAt: '2026-11-21T10:00:00Z',
        updatedAt: '2026-11-21T10:00:00Z',
      ));
      await file.close();

      file = await openFresh(path);
      addTearDown(file.close);
      AppDatabase.instance.attachDatabaseForTesting(file, me);
      final pending = (await dao.getMessageByLocalId('voice'))!;
      final message = ChatMessage.fromRow(pending, currentUserId: me);
      expect(message.voiceWaveform, waveform);
      expect(message.kind, ChatMessageKind.voice);

      await dao.markMessageFailed('voice');
      await dao.insertPendingMessage(row('voice', sender: me, asset: pending.assetId));
      await dao.markMessageSent('voice', 8);
      await dao.upsertIncomingMessage(row('voice', sender: me, seq: 8, asset: 'asset-voice'));
      expect((await dao.getMessageByLocalId('voice'))!.voiceWaveform, waveform);

      await dao.deleteMessagesBySeqIds('c1', [8]);
      expect((await dao.getMessageByLocalId('voice'))!.voiceWaveform, isNull);
    });

    test('upgrading a v4 database adds the table and keeps every message',
        () async {
      final path = '${dir.path}${Platform.pathSeparator}old.db';

      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, _) => createChatSchemaV4(db),
        ),
      );
      await seedConversation(old, 'c1');
      await insertRows(old, [row('a', seq: 1), row('b', seq: 2)]);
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
      AppDatabase.instance.attachDatabaseForTesting(upgraded, me);

      expect(await visibleIds('c1'), ['a', 'b'], reason: 'nothing lost or hidden');
      expect(await dao.hideMessageForMe('c1', 1), isTrue);
      expect(await visibleIds('c1'), ['b']);
      await upgraded.close();
    });
  });
}
