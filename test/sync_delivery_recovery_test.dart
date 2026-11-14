import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OnlineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Local gateway: answers every SYNC_CONVERSATION with the BATCH_PUSH set
/// for that conversation (backend PR #94 shape), and records all frames.
class SyncGateway {
  late HttpServer _server;
  final Map<String, Map<String, dynamic>> batchFor = {};
  final List<Map<String, dynamic>> frames = [];

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        frames.add(frame);
        if (frame['type'] == 'SYNC_CONVERSATION') {
          final conv = frame['conversation_id'] as String;
          socket.add(jsonEncode(batchFor[conv] ?? batch()));
        }
      });
    });
  }

  Future<void> stop() => _server.close(force: true);
}

/// A BATCH_PUSH exactly as the gateway serialises it (frames.go).
Map<String, dynamic> batch({
  Map<String, int> delivered = const {},
  Map<String, int> reads = const {},
}) =>
    {
      'type': 'BATCH_PUSH',
      'messages': <Object>[],
      if (reads.isNotEmpty)
        'messages_reads': [
          for (final e in reads.entries)
            {'user_id': e.key, 'last_read_seq_id': e.value},
        ],
      if (delivered.isNotEmpty)
        'messages_delivered': [
          for (final e in delivered.entries)
            {'user_id': e.key, 'last_synced_seq_id': e.value},
        ],
      'has_more': false,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SyncGateway gateway;
  late ChatService chat;

  ChatService newService() => ChatService(
        client: MockClient((_) async => http.Response('{}', 200)),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OnlineConnectivity(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );

  Future<void> seedConversation(
    String conv,
    List<String> otherMembers, {
    required List<int> mySeqs,
    Map<int, String> statusOf = const {},
  }) async {
    await db.insert('conversations', {
      'id': conv,
      'type': otherMembers.length > 1 ? 'GROUP' : 'DIRECT',
      'title': conv,
      'created_at': '2026-11-01T09:00:00Z',
    });
    for (final user in ['me', ...otherMembers]) {
      await db.insert('conversation_members', {
        'conversation_id': conv,
        'user_id': user,
        'role': 'MEMBER',
        'joined_at': '2026-11-01T09:00:00Z',
        // The sender has these messages already: sync starts after them.
        'last_synced_seq_id': user == 'me' ? mySeqs.last : 0,
      });
    }
    for (final seq in mySeqs) {
      await db.insert('messages', {
        'local_id': '$conv-m$seq',
        'conversation_id': conv,
        'sender_id': 'me',
        'seq_id': seq,
        'text': 'mine $seq',
        'status': statusOf[seq] ?? 'SENT',
        'created_at': '2026-11-01T09:00:0${seq}Z',
        'updated_at': '2026-11-01T09:00:0${seq}Z',
      });
    }
  }

  Future<Map<int, String>> statuses(String conv) async {
    final rows = await db.query('messages',
        columns: ['seq_id', 'status'],
        where: 'conversation_id = ?',
        whereArgs: [conv],
        orderBy: 'seq_id');
    return {
      for (final r in rows) (r['seq_id'] as int): r['status'] as String,
    };
  }

  Future<List<Map<String, Object?>>> receipts(String conv) => db.query(
        'message_receipts',
        where: 'conversation_id = ?',
        whereArgs: [conv],
        orderBy: 'seq_id, user_id',
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'me');
    gateway = SyncGateway();
    await gateway.start();
    chat = newService();
  });

  tearDown(() async {
    await chat.dispose();
    await gateway.stop();
    await db.close();
  });

  test('sender offline while delivered: the sync restores the double ticks',
      () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2, 3]);
    // The peer received everything while we were offline; our own entry is
    // in the list too and must be ignored.
    gateway.batchFor['d1'] = batch(delivered: {'peer': 3, 'me': 3});

    await chat.syncConversation('d1');

    expect(await statuses('d1'), {1: 'DELIVERED', 2: 'DELIVERED', 3: 'DELIVERED'});
    final rows = await receipts('d1');
    expect(rows.map((r) => r['user_id']).toSet(), {'peer'},
        reason: 'no receipt is recorded for ourselves');
    expect(rows.every((r) => r['read_at'] == null), isTrue);
  });

  test('only messages up to the delivered position get the double tick',
      () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2, 3]);
    gateway.batchFor['d1'] = batch(delivered: {'peer': 2});

    await chat.syncConversation('d1');

    expect(await statuses('d1'), {1: 'DELIVERED', 2: 'DELIVERED', 3: 'SENT'});
  });

  test('double ticks survive an app restart (persisted in SQLite)', () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2]);
    gateway.batchFor['d1'] = batch(delivered: {'peer': 2});
    await chat.syncConversation('d1');
    await chat.dispose();

    // "Restart": a fresh service whose server no longer reports anything.
    chat = newService();
    gateway.batchFor['d1'] = batch();
    final cached = await chat.loadCachedMessages('d1');

    expect(
      {for (final m in cached) m.seqId: m.status.name},
      {1: 'delivered', 2: 'delivered'},
    );
  });

  test('duplicate and out-of-order delivered positions never go backwards',
      () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2, 3]);

    gateway.batchFor['d1'] = batch(delivered: {'peer': 3});
    await chat.syncConversation('d1');
    final afterFirst = await receipts('d1');

    // Late, lower and duplicate positions arrive afterwards.
    for (final stale in [1, 3, 2]) {
      gateway.batchFor['d1'] = batch(delivered: {'peer': stale});
      await chat.syncConversation('d1');
    }

    expect(await statuses('d1'), {1: 'DELIVERED', 2: 'DELIVERED', 3: 'DELIVERED'});
    expect(await receipts('d1'), afterFirst,
        reason: 'receipt rows are unchanged by stale or repeated positions');
  });

  test('a READ message is never downgraded to DELIVERED', () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2],
        statusOf: {1: 'READ'});
    await db.insert('message_receipts', {
      'conversation_id': 'd1',
      'seq_id': 1,
      'user_id': 'peer',
      'delivered_at': '2026-11-01T09:01:00Z',
      'read_at': '2026-11-01T09:02:00Z',
    });
    gateway.batchFor['d1'] = batch(delivered: {'peer': 2});

    await chat.syncConversation('d1');

    expect(await statuses('d1'), {1: 'READ', 2: 'DELIVERED'});
    final first = (await receipts('d1')).firstWhere((r) => r['seq_id'] == 1);
    expect(first['read_at'], '2026-11-01T09:02:00Z');
    expect(first['delivered_at'], '2026-11-01T09:01:00Z');
  });

  test('group: double tick only once every other member has the message',
      () async {
    await seedConversation('g1', ['a', 'b'], mySeqs: [1, 2]);

    gateway.batchFor['g1'] = batch(delivered: {'a': 2, 'b': 1});
    await chat.syncConversation('g1');
    expect(await statuses('g1'), {1: 'DELIVERED', 2: 'SENT'},
        reason: 'b has not received message 2 yet');

    gateway.batchFor['g1'] = batch(delivered: {'a': 2, 'b': 2});
    await chat.syncConversation('g1');
    expect(await statuses('g1'), {1: 'DELIVERED', 2: 'DELIVERED'});
  });

  test('read positions in the same sync still produce READ', () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2, 3]);
    gateway.batchFor['d1'] =
        batch(delivered: {'peer': 3}, reads: {'peer': 2});

    await chat.syncConversation('d1');

    expect(await statuses('d1'), {1: 'READ', 2: 'READ', 3: 'DELIVERED'});
  });

  test('a delivered position also boosts the live delivered watermark',
      () async {
    // Own conversation id: the per-member cursors are app-wide (static).
    await seedConversation('w1', ['peer'], mySeqs: [1, 2]);
    gateway.batchFor['w1'] = batch(delivered: {'peer': 2});

    await chat.syncConversation('w1');

    expect(await chat.getDeliveredWatermark('w1'), 2);
  });

  test('a sync without messages_delivered changes nothing (older backend)',
      () async {
    await seedConversation('d1', ['peer'], mySeqs: [1, 2]);
    gateway.batchFor['d1'] = batch();

    await chat.syncConversation('d1');

    expect(await statuses('d1'), {1: 'SENT', 2: 'SENT'});
    expect(await receipts('d1'), isEmpty);
  });
}
