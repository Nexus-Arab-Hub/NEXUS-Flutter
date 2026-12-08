// Backend chat update (messaging PR #102): emoji reactions, typing
// indicators and the forwarded flag.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/message_reactions_dao.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/local_storage/tables.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/forward_picker_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/chat_typing.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class AlwaysOnline implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Local gateway stand-in: records client frames and can push frames.
class TwoWayGateway {
  late HttpServer _server;
  WebSocket? _client;
  final List<Map<String, dynamic>> frames = [];

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      _client = socket;
      socket.listen((data) {
        frames.add(jsonDecode(data as String) as Map<String, dynamic>);
      });
    });
  }

  bool get hasClient => _client != null;

  void push(Map<String, dynamic> frame) => _client!.add(jsonEncode(frame));

  List<Map<String, dynamic>> ofType(String type) =>
      frames.where((f) => f['type'] == type).toList();

  Future<void> stop() => _server.close(force: true);
}

Future<void> waitUntil(FutureOr<bool> Function() condition,
    {int seconds = 5}) async {
  final deadline = DateTime.now().add(Duration(seconds: seconds));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition not met in ${seconds}s');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

ChatMessage message({
  int? seq = 5,
  String text = 'hello',
  ChatAttachment? attachment,
  bool isMe = false,
  bool deleted = false,
  List<ChatReaction> reactions = const [],
  bool forwarded = false,
  Uint8List? waveform,
}) =>
    ChatMessage(
      localId: 'l$seq',
      conversationId: 'c1',
      senderId: isMe ? 'me' : 'peer',
      senderName: isMe ? 'Me' : 'Peer',
      isMe: isMe,
      kind: deleted ? ChatMessageKind.deleted : ChatMessageKind.text,
      text: text,
      attachment: attachment,
      voiceWaveform: waveform,
      status: ChatMessageStatus.sent,
      seqId: seq,
      createdAt: DateTime(2026, 11, 30, 10),
      isDeleted: deleted,
      reactions: reactions,
      isForwarded: forwarded,
    );

ChatReaction reaction(String user, String emoji) =>
    ChatReaction(userId: user, emoji: emoji, createdAt: DateTime(2026));

Future<Database> openTestDb() async {
  final db = await databaseFactoryFfi.openDatabase(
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
  await db.insert('conversations',
      {'id': 'c2', 'type': 'DIRECT', 'title': 'c2', 'created_at': '2026'});
  return db;
}

Future<void> insertSent(Database db, int seq,
        {String sender = 'peer', String? assetId}) =>
    db.insert('messages', {
      'local_id': 'm$seq',
      'conversation_id': 'c1',
      'sender_id': sender,
      'seq_id': seq,
      'text': 'hello $seq',
      'asset_id': assetId,
      'status': 'DELIVERED',
      'created_at': '2026-11-30T09:00:0${seq}Z',
      'updated_at': '2026-11-30T09:00:0${seq}Z',
    });

Widget app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('model', () {
    test('gateway payload: is_forwarded and reactions are read', () {
      final m = ChatMessage.fromGatewayMessage({
        'sender_id': 'peer',
        'local_id': 'a',
        'conversation_id': 'c1',
        'text': 'hi',
        'seq_id': 51,
        'is_forwarded': true,
        'reactions': [
          {'user_id': 'u1', 'emoji': '👍', 'created_at': '2026-11-29T10:00:00Z'},
          {'user_id': 'me', 'emoji': '❤️'},
          {'user_id': '', 'emoji': '😂'}, // dropped: no user
        ],
      }, currentUserId: 'me');
      expect(m.isForwarded, isTrue);
      expect(m.reactions.map((r) => '${r.userId}:${r.emoji}'),
          ['u1:👍', 'me:❤️']);

      final plain = ChatMessage.fromGatewayMessage(
          {'sender_id': 'peer', 'seq_id': 2, 'text': 'x'},
          currentUserId: 'me');
      expect(plain.isForwarded, isFalse, reason: 'omitted when false');
      expect(plain.reactions, isEmpty);
    });

    test('the forwarded flag survives the local database row', () {
      final row = message(forwarded: true).toRow();
      expect(row.toMap()['is_forwarded'], 1);
      expect(message().toRow().toMap().containsKey('is_forwarded'), isFalse);
      final back = ChatMessage.fromRow(MessageRow.fromMap(row.toMap()),
          currentUserId: 'me');
      expect(back.isForwarded, isTrue);
    });

    test('only sent, not deleted messages can be reacted to or forwarded',
        () {
      expect(message().canReact, isTrue);
      expect(message(seq: null).canReact, isFalse, reason: 'not sent yet');
      expect(message(deleted: true).canReact, isFalse);
      expect(message().canForward, isTrue);
      expect(message(seq: null).canForward, isFalse);
      expect(message(deleted: true).canForward, isFalse);
      final uploading = ChatAttachment(
        assetId: 'local_file:/x.png',
        fileName: 'x.png',
        mimeType: 'image/png',
        sizeBytes: 1,
        uploadState: ChatUploadState.uploading,
      );
      expect(message(text: '', attachment: uploading).canForward, isFalse,
          reason: 'its file is not on the server');
    });

    test('reactions group per emoji, mine marked', () {
      final groups = ChatReactionGroup.of([
        reaction('a', '👍'),
        reaction('me', '❤️'),
        reaction('b', '👍'),
      ], 'me');
      expect(groups.map((g) => '${g.emoji}${g.count}${g.mine}'),
          ['👍2false', '❤️1true']);
    });
  });

  group('typing tracker', () {
    testWidgets('a pulse shows "typing", expires after 3.5 s, false clears',
        (tester) async {
      final tracker = ChatTypingTracker();
      tracker.onTyping('c1', 'peer', true);
      expect(tracker.typingIn('c1'), ['peer']);
      await tester.pump(const Duration(seconds: 2));
      tracker.onTyping('c1', 'peer', true); // renewed
      await tester.pump(const Duration(seconds: 3));
      expect(tracker.typingIn('c1'), ['peer'], reason: 'renewed 3 s ago');
      await tester.pump(const Duration(milliseconds: 600));
      expect(tracker.typingIn('c1'), isEmpty, reason: 'expired');

      tracker.onTyping('c1', 'a', true);
      tracker.onTyping('c1', 'b', true);
      expect(tracker.typingIn('c1'), ['a', 'b']);
      tracker.onTyping('c1', 'a', false);
      expect(tracker.typingIn('c1'), ['b']);
      tracker.clearAll();
      expect(tracker.typing.value, isEmpty);
      tracker.dispose();
    });

    testWidgets('sender: one pulse per 2 s, "stopped" after 3 s idle',
        (tester) async {
      final sent = <String>[];
      final sender = ChatTypingSender(send: (conv, typing) {
        sent.add('$conv:$typing');
        return true;
      });
      sender.notify('c1');
      await tester.pump(const Duration(milliseconds: 500));
      sender.notify('c1');
      await tester.pump(const Duration(milliseconds: 500));
      sender.notify('c1');
      expect(sent, ['c1:true'], reason: 'throttled to one pulse per 2 s');
      await tester.pump(const Duration(seconds: 3));
      expect(sent, ['c1:true', 'c1:false'], reason: 'idle for 3 s');

      sender.stop('c1');
      expect(sent.length, 2, reason: 'nothing announced, nothing to stop');
    });
  });

  group('database', () {
    late Database db;
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      db = await openTestDb();
    });
    tearDown(() => db.close());

    test('upgrading from v8 keeps messages and adds the new column and table',
        () async {
      final old = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await old.execute(Tables.conversations);
      await old.execute('''
CREATE TABLE messages (
  local_id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL,
  sender_id TEXT NOT NULL, seq_id INTEGER, text TEXT, asset_id TEXT,
  reply_to_seq_id INTEGER, duration_ms INTEGER, voice_waveform BLOB,
  status TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await old.insert('conversations',
          {'id': 'c1', 'type': 'DIRECT', 'created_at': '2026'});
      await old.insert('messages', {
        'local_id': 'old',
        'conversation_id': 'c1',
        'sender_id': 'peer',
        'seq_id': 1,
        'text': 'kept',
        'status': 'READ',
        'created_at': '2026',
        'updated_at': '2026',
      });
      await AppDatabase.upgradeSchema(old, 8);
      final row = MessageRow.fromMap((await old.query('messages')).single);
      expect(row.text, 'kept');
      expect(row.isForwarded, isFalse);
      await old.insert('message_reactions', {
        'conversation_id': 'c1',
        'seq_id': 1,
        'user_id': 'peer',
        'emoji': '👍',
        'created_at': '2026',
      });
      await old.close();
    });

    test('a sync page replaces reactions; deleting a message clears them',
        () async {
      await insertSent(db, 1);
      await insertSent(db, 2);
      const dao = MessageReactionsDao();
      await dao.addReaction(
          conversationId: 'c1', seqId: 1, userId: 'old', emoji: '😢');
      await const MessagesDao().applySyncPage(
        'c1',
        'me',
        ownMessages: const [],
        incomingMessages: const [],
        deletedSeqIds: const [],
        reactionsBySeqId: {
          1: [reaction('a', '👍'), reaction('b', '👍')],
          2: [reaction('me', '🔥')],
        },
      );
      var stored = await dao.getReactions('c1', [1, 2]);
      expect(stored[1]!.map((r) => r.userId), ['a', 'b'],
          reason: 'the page is the complete list');
      expect(stored[2]!.single.emoji, '🔥');

      await const MessagesDao().deleteMessagesBySeqIds('c1', [1]);
      stored = await dao.getReactions('c1', [1, 2]);
      expect(stored.containsKey(1), isFalse);
      expect(stored[2], isNotNull);
    });
  });

  group('service over the WebSocket', () {
    late Database db;
    late TwoWayGateway gateway;
    late ChatService chat;
    late List<Map<String, dynamic>> seen;
    late StreamSubscription<Map<String, dynamic>> sub;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      db = await openTestDb();
      gateway = TwoWayGateway();
      await gateway.start();
      chat = ChatService(
        client: MockClient((_) async => http.Response('{}', 200)),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => AlwaysOnline(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );
      seen = [];
      sub = chat.frames.listen(seen.add);
      await chat.connect();
      await waitUntil(() => chat.isConnected && gateway.hasClient);
    });

    tearDown(() async {
      await sub.cancel();
      await chat.dispose();
      await gateway.stop();
      await db.close();
    });

    test('a reaction is saved at once and sent as REACT_MESSAGE', () async {
      await insertSent(db, 5);
      await chat.reactToMessage(
          conversationId: 'c1', seqId: 5, emoji: '👍', add: true);
      final stored = await chat.loadReactions('c1', [5]);
      expect(stored[5]!.single.userId, 'me');
      await waitUntil(() => gateway.ofType('REACT_MESSAGE').isNotEmpty);
      expect(gateway.ofType('REACT_MESSAGE').single, {
        'type': 'REACT_MESSAGE',
        'conversation_id': 'c1',
        'seq_id': 5,
        'emoji': '👍',
        'action': 'ADD',
      });
    });

    test('REACTION_FAILED undoes the reaction and names its message',
        () async {
      await insertSent(db, 5);
      await chat.reactToMessage(
          conversationId: 'c1', seqId: 5, emoji: '❤️', add: true);
      await waitUntil(() => gateway.ofType('REACT_MESSAGE').isNotEmpty);
      gateway.push({
        'type': 'ERROR',
        'code': 'REACTION_FAILED',
        'message': 'failed to react to message',
      });
      await waitUntil(() => seen.any((f) => f['code'] == 'REACTION_FAILED'));
      expect(await chat.loadReactions('c1', [5]), isEmpty);
      final error = seen.firstWhere((f) => f['code'] == 'REACTION_FAILED');
      expect(error['conversation_id'], 'c1');
      expect(error['seq_id'], 5);
    });

    test('MESSAGE_REACTION from someone else is stored and removed', () async {
      await insertSent(db, 7, sender: 'me');
      gateway.push({
        'type': 'MESSAGE_REACTION',
        'conversation_id': 'c1',
        'seq_id': 7,
        'user_id': 'peer',
        'emoji': '😂',
        'action': 'ADD',
        'created_at': '2026-11-30T10:00:00Z',
      });
      await waitUntil(() async =>
          (await chat.loadReactions('c1', [7]))[7]?.isNotEmpty ?? false);
      gateway.push({
        'type': 'MESSAGE_REACTION',
        'conversation_id': 'c1',
        'seq_id': 7,
        'user_id': 'peer',
        'emoji': '😂',
        'action': 'REMOVE',
      });
      await waitUntil(() async => (await chat.loadReactions('c1', [7])).isEmpty);
    });

    test('TYPING shows who types; their message ends it; mine is ignored',
        () async {
      gateway.push({
        'type': 'TYPING',
        'conversation_id': 'c1',
        'user_id': 'peer',
        'is_typing': true,
      });
      gateway.push({
        'type': 'TYPING',
        'conversation_id': 'c1',
        'user_id': 'me',
        'is_typing': true,
      });
      await waitUntil(() => chat.typingTracker.typingIn('c1').isNotEmpty);
      await waitUntil(() => seen.where((f) => f['type'] == 'TYPING').length == 2);
      expect(chat.typingTracker.typingIn('c1'), ['peer']);

      gateway.push({
        'type': 'PUSH_MESSAGE',
        'message': {
          'sender_id': 'peer',
          'local_id': 'p1',
          'conversation_id': 'c1',
          'text': 'done typing',
          'seq_id': 9,
          'created_at': '2026-11-30T10:00:00Z',
        },
      });
      await waitUntil(() => chat.typingTracker.typingIn('c1').isEmpty);
    });

    test('typing sends one TYPING pulse, then is_typing false', () async {
      chat.notifyTyping('c1');
      chat.notifyTyping('c1');
      chat.stopTyping('c1');
      await waitUntil(() => gateway.ofType('TYPING').length == 2);
      expect(gateway.ofType('TYPING').map((f) => f['is_typing']),
          [true, false]);
      expect(gateway.ofType('TYPING').first['conversation_id'], 'c1');
    });

    test('forwarding re-sends the text and the same asset, marked forwarded',
        () async {
      final photo = ChatAttachment(
        assetId: 'asset-1',
        fileName: 'photo.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 10,
        uploadState: ChatUploadState.uploaded,
      );
      var n = 0;
      final failed = await chat.forwardMessages(
        [
          message(seq: 8, text: 'second'),
          message(seq: 3, text: 'photo.jpg', attachment: photo),
          message(seq: null, text: 'not sent'), // skipped
        ],
        ['c2'],
        newLocalId: () => 'fwd${n++}',
      );
      expect(failed, 0);
      await waitUntil(() => gateway.ofType('SEND_MESSAGE').length == 2);
      final sent = gateway.ofType('SEND_MESSAGE');
      expect(sent.map((f) => f['text']), ['photo.jpg', 'second'],
          reason: 'oldest first');
      expect(sent.every((f) => f['is_forwarded'] == true), isTrue);
      expect(sent.every((f) => f['conversation_id'] == 'c2'), isTrue);
      expect(sent.first['asset_id'], 'asset-1', reason: 'not uploaded again');
      final rows = await db.query('messages',
          where: 'conversation_id = ?', whereArgs: ['c2']);
      expect(rows.every((r) => r['is_forwarded'] == 1), isTrue);
    });

    test('a normal send carries no forwarded flag', () async {
      await chat.sendTextMessage(
          localId: 'n1', conversationId: 'c1', text: 'plain');
      await waitUntil(() => gateway.ofType('SEND_MESSAGE').isNotEmpty);
      expect(gateway.ofType('SEND_MESSAGE').single.containsKey('is_forwarded'),
          isFalse);
    });
  });

  group('widgets', () {
    Widget bubble(ChatMessage m, {ValueChanged<ChatMessage>? onReactionsTap}) =>
        app(NexusScope(
          palette: NexusPalette.light,
          child: Scaffold(
            body: Center(
              child: ConversationMessageBubble(
                message: m,
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                currentUserId: 'me',
                onReactionsTap: onReactionsTap,
              ),
            ),
          ),
        ));

    testWidgets('a forwarded message says so', (tester) async {
      await tester.pumpWidget(bubble(message(forwarded: true)));
      expect(find.byKey(const ValueKey('forwarded-label')), findsOneWidget);
      expect(find.text('Forwarded'), findsOneWidget);
      await tester.pumpWidget(bubble(message()));
      expect(find.byKey(const ValueKey('forwarded-label')), findsNothing);
    });

    testWidgets('reactions show as one pill with the top emojis and a total',
        (tester) async {
      ChatMessage? tapped;
      final m = message(reactions: [
        reaction('a', '👍'),
        reaction('b', '👍'),
        reaction('me', '❤️'),
      ]);
      await tester.pumpWidget(bubble(m, onReactionsTap: (x) => tapped = x));
      // One WhatsApp-style pill: the emojis (most used first) and a total.
      expect(find.byKey(const ValueKey('message-reactions')), findsOneWidget);
      final emojis = tester
          .widgetList<Text>(find.descendant(
              of: find.byKey(const ValueKey('message-reactions')),
              matching: find.byType(Text)))
          .map((t) => t.data)
          .toList();
      expect(emojis, ['👍', '❤️', '3']);
      await tester.tap(find.byKey(const ValueKey('message-reactions')));
      expect(tapped, same(m));
      await tester.pumpWidget(bubble(message(deleted: true, reactions: [
        reaction('a', '👍'),
      ])));
      expect(find.byKey(const ValueKey('message-reactions')), findsNothing);
    });

    testWidgets('forward picker returns the chosen chats', (tester) async {
      List<ChatConversation>? result;
      final chats = [
        ChatConversation.fromJson(
            {'id': 'c1', 'type': 'CONVERSATION_TYPE_GROUP', 'title': 'Networks'}),
        ChatConversation.fromJson({
          'id': 'c2',
          'type': 'CONVERSATION_TYPE_DIRECT',
          'title': 'Mona',
          'members': [
            {'user_id': 'me', 'role': 'owner', 'is_me': true},
            {'user_id': 'u2', 'role': 'member', 'username': 'mona'},
          ],
        }),
      ];
      final photoRequests = <String>[];
      await tester.pumpWidget(app(NexusScope(
        palette: NexusPalette.light,
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<List<ChatConversation>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ForwardPickerScreen(
                      loadChats: () async => chats,
                      loadPhoto: (id) async {
                        photoRequests.add(id);
                        return null;
                      },
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byKey(const ValueKey('forward-send')), findsNothing,
          reason: 'nothing picked yet');
      expect(photoRequests, ['u2'],
          reason: "the other person's photo, never my own");
      expect(find.text('@mona'), findsOneWidget);
      expect(find.byType(NexusOverLabel), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'mon');
      await tester.pump();
      expect(find.text('Networks'), findsNothing);
      await tester.tap(find.text('Mona'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // bar slides in
      expect(find.text('1 chat selected'), findsOneWidget);
      expect(find.byKey(const ValueKey('forward-names')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('forward-send')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(result!.map((c) => c.id), ['c2']);
    });
  });
}
