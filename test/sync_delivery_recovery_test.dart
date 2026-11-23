import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/message_receipts_dao.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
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
  final connected = Completer<WebSocket>();
  bool dropNextSendAck = false;
  int nextAckSeq = 1;

  Future<void> push(Map<String, dynamic> frame) async {
    (await connected.future).add(jsonEncode(frame));
  }

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      if (!connected.isCompleted) connected.complete(socket);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        frames.add(frame);
        if (frame['type'] == 'SYNC_CONVERSATION') {
          final conv = frame['conversation_id'] as String;
          socket.add(jsonEncode(batchFor[conv] ?? batch()));
        } else if (frame['type'] == 'SEND_MESSAGE') {
          if (dropNextSendAck) {
            dropNextSendAck = false;
          } else {
            _ack(socket, frame);
          }
        } else if (frame['type'] == 'SEND_BATCH') {
          for (final message in frame['messages'] as List) {
            _ack(socket, message as Map<String, dynamic>);
          }
        }
      });
    });
  }

  void _ack(WebSocket socket, Map<String, dynamic> message) {
    socket.add(jsonEncode({
      'type': 'SEND_ACK',
      'local_id': message['local_id'],
      'seq_id': nextAckSeq++,
      'status': 'SENT',
    }));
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

  ChatService newService({http.Client? client}) => ChatService(
        client: client ?? MockClient((_) async => http.Response('{}', 200)),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OnlineConnectivity(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );

  String at(int seq) => DateTime.utc(2026, 11, 1, 9)
      .add(Duration(seconds: seq))
      .toIso8601String();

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
        'created_at': at(seq),
        'updated_at': at(seq),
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
      // Rows still waiting for their send confirmation have no seq yet.
      for (final r in rows)
        if (r['seq_id'] != null) (r['seq_id'] as int): r['status'] as String,
    };
  }

  Future<List<Map<String, Object?>>> receipts(String conv) => db.query(
        'message_receipts',
        where: 'conversation_id = ?',
        whereArgs: [conv],
        orderBy: 'seq_id, user_id',
      );

  setUp(() async {
    // Receipt cursors are kept per session (static); each test is a fresh
    // session, as after signing out.
    ChatService.clearAllCachedIdentities();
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

  test('first send works before the conversation details or update arrive', () async {
    await chat.dispose();
    var creates = 0;
    chat = newService(client: MockClient((request) async {
      if (request.method == 'POST') {
        creates++;
        return http.Response('{"conversation_id":"new-direct"}', 201);
      }
      return http.Response('{}', 503);
    }));
    await chat.ensureConnected();

    final id = await chat.createConversation(
      type: ChatType.direct,
      title: 'Peer',
      memberIds: ['peer'],
    );
    final ack = chat.frames.firstWhere((frame) => frame['type'] == 'SEND_ACK');
    await chat.sendTextMessage(localId: 'first', conversationId: id, text: 'Hi');
    await ack.timeout(const Duration(seconds: 4));

    expect(creates, 1);
    expect(await statuses(id), {1: 'SENT'});
    expect(gateway.frames.where((frame) => frame['type'] == 'SEND_MESSAGE')
        .single['local_id'], 'first');
  });

  test('a first incoming message can precede the conversation update', () async {
    await chat.dispose();
    chat = newService(client: MockClient((request) async {
      if (request.url.path.endsWith('/conversations/new-direct')) {
        return http.Response(
          '{"conversation":{"conversation_id":"new-direct","type":"DIRECT","title":"Peer"}}',
          200,
        );
      }
      return http.Response('{}', 200);
    }));
    await chat.ensureConnected();
    final received = chat.frames.firstWhere((frame) => frame['type'] == 'PUSH_MESSAGE');
    await gateway.push({
      'type': 'PUSH_MESSAGE',
      'message': {
        'local_id': 'first-incoming',
        'conversation_id': 'new-direct',
        'sender_id': 'peer',
        'seq_id': 1,
        'text': 'Hi',
      },
    });
    await received.timeout(const Duration(seconds: 4));

    expect(await statuses('new-direct'), {1: 'DELIVERED'});
    expect((await chat.loadCachedMessages('new-direct')).single.text, 'Hi');
  });

  test('a missing send acknowledgement retries the same message on the open socket', () async {
    await seedConversation('d1', ['peer'], mySeqs: [2]);
    await chat.ensureConnected();
    gateway.dropNextSendAck = true;
    final ack = chat.frames.firstWhere((frame) =>
        frame['type'] == 'SEND_ACK' && frame['local_id'] == 'missing-ack');
    await chat.sendTextMessage(
      localId: 'missing-ack',
      conversationId: 'd1',
      text: 'Hi',
    );
    await ack.timeout(const Duration(seconds: 18));

    expect(await statuses('d1'), {1: 'SENT', 2: 'SENT'});
    final retry = gateway.frames.singleWhere((frame) => frame['type'] == 'SEND_BATCH');
    expect((retry['messages'] as List).single['local_id'], 'missing-ack');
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

  group('own read cursor never marks own messages READ (incident replay)',
      () {
    // Recipient delivered through 15 and read through 3; the sender's own
    // entries (18/18) are in the same BATCH_PUSH. 16-18 were sent while the
    // recipient was offline.
    Future<void> replay() async {
      await seedConversation('d1', ['peer'],
          mySeqs: [3, 15, 16, 17, 18]);
      gateway.batchFor['d1'] = batch(
        delivered: {'me': 18, 'peer': 15},
        reads: {'me': 18, 'peer': 3},
      );
      await chat.syncConversation('d1');
    }

    Future<int?> readCursorOf(String user) async {
      final rows = await db.query('conversation_members',
          columns: ['last_read_seq_id'],
          where: 'conversation_id = ? AND user_id = ?',
          whereArgs: ['d1', user]);
      return rows.single['last_read_seq_id'] as int?;
    }

    test('16-18 stay SENT; the recipient\'s cursors still give READ and '
        'DELIVERED to the earlier messages', () async {
      await replay();

      expect(await statuses('d1'), {
        3: 'READ',
        15: 'DELIVERED',
        16: 'SENT',
        17: 'SENT',
        18: 'SENT',
      });
      // What the chat screen merges into its bubbles after receipts change.
      expect(await const MessagesDao().getOwnSeqStatusMap('d1', 'me'), {
        3: 'READ',
        15: 'DELIVERED',
        16: 'SENT',
        17: 'SENT',
        18: 'SENT',
      });
    });

    test('the sender\'s read cursor advances, but no receipt is keyed by '
        'the sender', () async {
      await replay();

      expect(await readCursorOf('me'), 18);
      expect(await readCursorOf('peer'), 3);
      final rows = await receipts('d1');
      expect(rows.map((r) => r['user_id']).toSet(), {'peer'});
      expect(
        rows.where((r) => (r['seq_id'] as int) > 15),
        isEmpty,
        reason: 'nobody else has 16-18 yet',
      );
    });

    test('after a reload (fresh service) 16-18 are still Sent, one check '
        'each', (() async {
      await replay();
      await chat.dispose();
      chat = newService();
      gateway.batchFor['d1'] = batch();
      final cached = await chat.loadCachedMessages('d1');

      expect(
        {for (final m in cached) m.seqId: m.status},
        {
          3: ChatMessageStatus.read,
          15: ChatMessageStatus.delivered,
          16: ChatMessageStatus.sent,
          17: ChatMessageStatus.sent,
          18: ChatMessageStatus.sent,
        },
      );
    }));

    testWidgets('a Sent message renders one check, not two amber ones',
        (tester) async {
      late List<ChatMessage> cached;
      await tester.runAsync(() async {
        await replay();
        cached = await chat.loadCachedMessages('d1');
      });
      for (final m in cached.where((m) => m.seqId! >= 16)) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: m,
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              onDeleteUnsent: () {},
            ),
          ),
        ));
        expect(find.byIcon(Icons.done_rounded), findsOneWidget,
            reason: 'seq ${m.seqId}');
        expect(find.byIcon(Icons.done_all_rounded), findsNothing,
            reason: 'seq ${m.seqId}');
      }
      await tester.pumpWidget(const SizedBox());
    });

    test('a receipt row keyed by the sender (from an earlier version) never '
        'counts toward READ or DELIVERED', () async {
      await seedConversation('d1', ['peer'], mySeqs: [16, 17, 18]);
      for (final seq in [16, 17, 18]) {
        await db.insert('message_receipts', {
          'conversation_id': 'd1',
          'seq_id': seq,
          'user_id': 'me',
          'delivered_at': at(seq),
          'read_at': at(seq),
        });
      }

      await const MessagesDao()
          .applyAggregatedReceiptStatuses('d1', 'me', audienceSize: 1);
      expect(await statuses('d1'), {16: 'SENT', 17: 'SENT', 18: 'SENT'});

      // The next sync that carries the sender's own cursor drops them.
      gateway.batchFor['d1'] = batch(reads: {'me': 18});
      await chat.syncConversation('d1');
      expect(await receipts('d1'), isEmpty);
      expect(await statuses('d1'), {16: 'SENT', 17: 'SENT', 18: 'SENT'});
    });

    test('the live receipt paths ignore the sender too', () async {
      await seedConversation('d1', ['peer'], mySeqs: [16, 17, 18]);
      const dao = MessageReceiptsDao();

      await dao.markReadByMember(
          conversationId: 'd1', upToSeqId: 18, memberId: 'me', ownSenderId: 'me');
      await dao.markDeliveredByMember(
          conversationId: 'd1', upToSeqId: 18, memberId: 'me', ownSenderId: 'me');
      await dao.applyMemberReadReceiptTransaction(
          conversationId: 'd1', seqId: 18, memberId: 'me', ownSenderId: 'me');

      expect(await receipts('d1'), isEmpty);
      expect(await readCursorOf('me'), 18, reason: 'the cursor still moves');
      expect(await statuses('d1'), {16: 'SENT', 17: 'SENT', 18: 'SENT'});
    });
  });

  group('Sent -> Delivered -> Read, live and after reconnect', () {
    /// Waits for frame processing: polls until [seq] has [status].
    Future<void> expectStatus(String conv, int seq, String status) async {
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (DateTime.now().isBefore(deadline)) {
        if ((await statuses(conv))[seq] == status) return;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect((await statuses(conv))[seq], status, reason: 'seq $seq');
    }

    /// Lets in-flight frames finish, then checks [seq] did NOT change.
    Future<void> expectStays(String conv, int seq, String status) async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect((await statuses(conv))[seq], status, reason: 'seq $seq');
    }

    Map<String, dynamic> receipt(
      String type,
      String conv,
      String member,
      int seq,
    ) =>
        {
          'type': type,
          'conversation_id': conv,
          'sender_id': member,
          'seq_id': seq,
        };

    Future<void> sendNew(String conv, String localId) async {
      await chat.ensureConnected();
      await chat.sendTextMessage(
        localId: localId,
        conversationId: conv,
        text: 'new $localId',
      );
    }

    test('direct chat: Sent, then Delivered, then Read; my own echoes '
        'change nothing', () async {
      await seedConversation('d1', ['peer'], mySeqs: [1]);
      gateway.nextAckSeq = 2;
      await sendNew('d1', 'n2');
      await expectStatus('d1', 2, 'SENT');

      // Echoes of my own delivered/read position (e.g. my other device).
      await gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'me', 2));
      await gateway.push(receipt('MESSAGE_READ', 'd1', 'me', 2));
      await expectStays('d1', 2, 'SENT');

      await gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'peer', 2));
      await expectStatus('d1', 2, 'DELIVERED');

      await gateway.push(receipt('MESSAGE_READ', 'd1', 'me', 2));
      await expectStays('d1', 2, 'DELIVERED');

      await gateway.push(receipt('MESSAGE_READ', 'd1', 'peer', 2));
      await expectStatus('d1', 2, 'READ');

      // A late, duplicate delivered event never moves it back.
      await gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'peer', 2));
      await expectStays('d1', 2, 'READ');
      expect(
        (await receipts('d1')).map((r) => r['user_id']).toSet(),
        {'peer'},
      );
    });

    test('group: Delivered only once everyone else has it, Read only once '
        'everyone else read it', () async {
      await seedConversation('g1', ['p1', 'p2'], mySeqs: [1]);
      gateway.nextAckSeq = 2;
      await sendNew('g1', 'g2');
      await expectStatus('g1', 2, 'SENT');

      await gateway.push(receipt('MESSAGE_DELIVERED', 'g1', 'p1', 2));
      await gateway.push(receipt('MESSAGE_READ', 'g1', 'me', 2));
      await expectStays('g1', 2, 'SENT');

      await gateway.push(receipt('MESSAGE_DELIVERED', 'g1', 'p2', 2));
      await expectStatus('g1', 2, 'DELIVERED');

      await gateway.push(receipt('MESSAGE_READ', 'g1', 'p1', 2));
      await expectStays('g1', 2, 'DELIVERED');

      await gateway.push(receipt('MESSAGE_READ', 'g1', 'p2', 2));
      await expectStatus('g1', 2, 'READ');
    });

    test('a receipt arriving before the send confirmation still lands; my '
        'own echo before it does not', () async {
      await seedConversation('d1', ['peer'], mySeqs: [1]);
      gateway.nextAckSeq = 2;
      gateway.dropNextSendAck = true;
      await sendNew('d1', 'late');
      // Wait for the send to reach the gateway (its ack is withheld).
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!gateway.frames.any((f) => f['type'] == 'SEND_MESSAGE') &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      await gateway.push(receipt('MESSAGE_READ', 'd1', 'me', 2));
      await gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'peer', 2));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await gateway.push({
        'type': 'SEND_ACK',
        'local_id': 'late',
        'seq_id': 2,
        'status': 'SENT',
      });

      await expectStatus('d1', 2, 'DELIVERED');
      await expectStays('d1', 2, 'DELIVERED');
    });

    test('sent while the recipient is offline, then a reconnect with my '
        'own cursors ahead: Sent, then Delivered, then Read by sync',
        () async {
      await seedConversation('d1', ['peer'], mySeqs: [1]);
      gateway.nextAckSeq = 2;
      await sendNew('d1', 'off');
      await expectStatus('d1', 2, 'SENT');
      // Connecting started a catch-up sync; a sync requested while it runs
      // joins it (and its earlier reply). Let it finish first.
      await chat.syncConversation('d1');

      gateway.batchFor['d1'] = batch(
        delivered: {'me': 2, 'peer': 1},
        reads: {'me': 2, 'peer': 1},
      );
      await chat.syncConversation('d1');
      expect(await statuses('d1'), {1: 'READ', 2: 'SENT'});

      gateway.batchFor['d1'] = batch(
        delivered: {'me': 2, 'peer': 2},
        reads: {'me': 2, 'peer': 1},
      );
      await chat.syncConversation('d1');
      expect(await statuses('d1'), {1: 'READ', 2: 'DELIVERED'});

      gateway.batchFor['d1'] = batch(
        delivered: {'me': 2, 'peer': 2},
        reads: {'me': 2, 'peer': 2},
      );
      await chat.syncConversation('d1');
      expect(await statuses('d1'), {1: 'READ', 2: 'READ'});
    });

    test('each stage survives an app restart, and a restart never promotes '
        'a message on its own', () async {
      await seedConversation('d1', ['peer'], mySeqs: [1, 2, 3]);
      gateway.batchFor['d1'] = batch(
        delivered: {'me': 3, 'peer': 2},
        reads: {'me': 3, 'peer': 1},
      );
      await chat.syncConversation('d1');
      Future<Map<int?, ChatMessageStatus>> afterRestart() async {
        await chat.dispose();
        chat = newService();
        // The reconnect again lists my own cursors ahead of the peer's.
        gateway.batchFor['d1'] = batch(
          delivered: {'me': 3, 'peer': 2},
          reads: {'me': 3, 'peer': 1},
        );
        await chat.syncConversation('d1');
        final cached = await chat.loadCachedMessages('d1');
        return {for (final m in cached) m.seqId: m.status};
      }

      expect(await afterRestart(), {
        1: ChatMessageStatus.read,
        2: ChatMessageStatus.delivered,
        3: ChatMessageStatus.sent,
      });
      expect(await afterRestart(), {
        1: ChatMessageStatus.read,
        2: ChatMessageStatus.delivered,
        3: ChatMessageStatus.sent,
      }, reason: 'a second restart changes nothing');
    });
  });
}
