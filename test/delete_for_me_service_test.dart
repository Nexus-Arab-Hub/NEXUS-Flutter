import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OfflineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Local gateway stand-in that records every frame a client sends.
class RecordingGateway {
  late HttpServer _server;
  final List<Map<String, dynamic>> frames = [];

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((data) {
        frames.add(jsonDecode(data as String) as Map<String, dynamic>);
      });
    });
  }

  Future<void> stop() => _server.close(force: true);
}

Future<void> waitUntil(bool Function() condition, {int seconds = 5}) async {
  final deadline = DateTime.now().add(Duration(seconds: seconds));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('condition not met in ${seconds}s');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

Future<void> insertMessage(
  Database db,
  String id,
  int seq, {
  String sender = 'peer',
  String text = 'hello',
  int? replyTo,
}) =>
    db.insert('messages', {
      'local_id': id,
      'conversation_id': 'c1',
      'sender_id': sender,
      'seq_id': seq,
      'text': text,
      'reply_to_seq_id': replyTo,
      'status': sender == 'me' ? 'SENT' : 'DELIVERED',
      'created_at': '2026-10-16T09:00:0${seq}Z',
      'updated_at': '2026-10-16T09:00:0${seq}Z',
    });

ChatMessage msg(int? seq, {String local = 'x'}) => ChatMessage(
      localId: '$local$seq',
      clientLabel: 'l',
      conversationId: 'c1',
      senderId: 'peer',
      senderName: 'Peer',
      senderUsername: 'peer',
      senderAvatar: '',
      isMe: false,
      kind: ChatMessageKind.text,
      text: 't',
      status: ChatMessageStatus.delivered,
      seqId: seq,
      createdAt: DateTime(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late RecordingGateway gateway;
  late int httpCalls;
  late ChatService chat;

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
    await db.insert('conversations',
        {'id': 'c1', 'type': 'GROUP', 'title': 'c1', 'created_at': '2026'});

    gateway = RecordingGateway();
    await gateway.start();
    httpCalls = 0;

    chat = ChatService(
      client: MockClient((_) async {
        httpCalls++;
        return http.Response('{}', 200);
      }),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => OfflineConnectivity(),
      webSocketConnector: (url, headers) =>
          WebSocket.connect(gateway.url, headers: headers),
    );
  });

  tearDown(() async {
    await chat.dispose();
    await gateway.stop();
    await db.close();
  });

  test('local-only history does not fetch missing attachment metadata',
      () async {
    await insertMessage(db, 'asset-message', 1);
    await db.update(
      'messages',
      {'asset_id': 'asset-without-metadata'},
      where: 'local_id = ?',
      whereArgs: ['asset-message'],
    );

    final messages = await chat.loadCachedMessages(
      'c1',
      resolveMissingMetadata: false,
    );

    expect(messages.single.attachment?.assetId, 'asset-without-metadata');
    expect(httpCalls, 0);
  });

  group('Delete for me is local only', () {
    test('sends no WebSocket frame and makes no HTTP request', () async {
      await insertMessage(db, 'a', 1);
      await chat.ensureConnected();
      await waitUntil(() => chat.isConnected);
      // Let the connect-time catch-up traffic finish, then measure only what
      // the delete itself causes.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final framesBefore = gateway.frames.length;
      final httpBefore = httpCalls;

      final hidden = await chat.deleteMessageForMe(conversationId: 'c1', seqId: 1);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(hidden, isTrue);
      expect(gateway.frames.length, framesBefore,
          reason: 'nothing is broadcast to the server or other participants');
      expect(gateway.frames.where((f) => f['type'] == 'DELETE_MESSAGE'), isEmpty);
      expect(httpCalls, httpBefore);
    });

    test('works while disconnected (no connection is opened for it)', () async {
      await insertMessage(db, 'a', 1);

      expect(await chat.deleteMessageForMe(conversationId: 'c1', seqId: 1), isTrue);

      expect(chat.isConnected, isFalse);
      expect(gateway.frames, isEmpty);
    });

    test('loadCachedMessages hides it; others and replies stay', () async {
      await insertMessage(db, 'a', 1, text: 'one');
      await insertMessage(db, 'b', 2, text: 'two');
      await insertMessage(db, 'c', 3, text: 'three', replyTo: 2);

      await chat.deleteMessageForMe(conversationId: 'c1', seqId: 2);

      final loaded = await chat.loadCachedMessages('c1');
      expect(loaded.map((m) => m.text), ['one', 'three']);

      final reply = loaded.last;
      expect(reply.replyTo?.seqId, 2, reason: 'reply relationship intact');
      expect(reply.replyTo?.previewText, 'two',
          reason: 'the quote of the hidden message is still shown');
    });

    test('a hidden message does not come back through a sync/push replay',
        () async {
      await insertMessage(db, 'a', 1);
      await chat.deleteMessageForMe(conversationId: 'c1', seqId: 1);

      await chat.messagesDao.upsertIncomingMessage(
        (await chat.messagesDao.getMessagesForConversation(
          'c1',
          includeLocallyDeleted: true,
        ))
            .single,
      );

      expect(await chat.loadCachedMessages('c1'), isEmpty);
    });
  });

  group('Delete for everyone keeps using the server', () {
    test('sends the existing DELETE_MESSAGE frame', () async {
      await insertMessage(db, 'mine', 4, sender: 'me');

      await chat.deleteMessage(conversationId: 'c1', seqId: 4);
      await waitUntil(
        () => gateway.frames.any((f) => f['type'] == 'DELETE_MESSAGE'),
      );

      final frame =
          gateway.frames.firstWhere((f) => f['type'] == 'DELETE_MESSAGE');
      expect(frame['conversation_id'], 'c1');
      expect(frame['seq_id'], 4);
      // Not hidden locally by this path: the server's MESSAGE_DELETED
      // broadcast is what turns it into the "deleted" placeholder.
      expect(await chat.getLocallyDeletedSeqIds('c1'), isEmpty);
    });

    test('a request that cannot be sent fails visibly and changes nothing',
        () async {
      await insertMessage(db, 'mine', 4, sender: 'me');
      final offline = ChatService(
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) async =>
            throw const SocketException('network down'),
      );

      await expectLater(
        offline.deleteMessage(conversationId: 'c1', seqId: 4),
        throwsA(isA<ChatServiceException>()),
      );

      final rows = await db.query('messages', where: "local_id = 'mine'");
      expect(rows.single['status'], 'SENT', reason: 'no false "deleted" state');
      expect(rows.single['text'], 'hello');
      await offline.dispose();
    });

    test('an invalid sequence id is rejected before anything is sent', () async {
      await expectLater(
        chat.deleteMessage(conversationId: 'c1', seqId: 0),
        throwsA(isA<ChatServiceException>()),
      );
      expect(gateway.frames, isEmpty);
    });
  });

  group('pure helpers used by the chat screen', () {
    test('excludeLocallyDeleted drops hidden seq ids and keeps unsent drafts', () {
      final list = [msg(1), msg(2), msg(null, local: 'draft'), msg(3)];

      final result = ChatService.excludeLocallyDeleted(list, {2, 3});

      expect(result.map((m) => m.seqId), [1, null]);
      expect(ChatService.excludeLocallyDeleted(list, {}), same(list));
    });

    test('the read cursor covers hidden messages too', () {
      final visible = [msg(1), msg(2)];

      expect(ChatService.highestReceivedSeqId(visible, {}), 2);
      expect(ChatService.highestReceivedSeqId(visible, {5}), 5,
          reason: 'a hidden newest message must still be acknowledged as read');
      expect(ChatService.highestReceivedSeqId(const [], {}), 0);
    });
  });
}
