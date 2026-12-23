import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/widgets/sticker_icon.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/chat_schema_v4_v5.dart';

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

/// Local gateway with the real one's 64 KB read limit.
class FakeGateway {
  late HttpServer _server;
  WebSocket? socket;
  final frames = <Map<String, dynamic>>[];
  Map<String, dynamic> syncReply = {
    'type': 'BATCH_PUSH',
    'messages': <Object>[],
    'has_more': false,
  };
  bool failEdits = false;
  bool overLimit = false;

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final ws = socket = await WebSocketTransformer.upgrade(request);
      ws.listen((data) {
        if (utf8.encode(data as String).length > 65536) {
          overLimit = true;
          unawaited(ws.close(WebSocketStatus.messageTooBig));
          return;
        }
        final frame = jsonDecode(data) as Map<String, dynamic>;
        frames.add(frame);
        switch (frame['type']) {
          case 'SYNC_CONVERSATION':
            unawaited(push(syncReply));
          case 'EDIT_MESSAGE' when failEdits:
            unawaited(push({
              'type': 'ERROR',
              'code': 'EDIT_FAILED',
              'message': 'failed to edit message',
            }));
        }
      });
    });
  }

  Future<void> push(Map<String, dynamic> frame) async {
    while (socket == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    socket!.add(jsonEncode(frame));
  }

  Iterable<Map<String, dynamic>> ofType(String type) =>
      frames.where((f) => f['type'] == type);

  Future<void> stop() => _server.close(force: true);
}

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'timed out');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('service', () {
    late Database db;
    late FakeGateway gateway;
    late ChatService chat;

    Future<void> addMessage(
      int? seq, {
      String sender = 'peer',
      String text = 'before',
      String status = 'SENT',
      String? assetId,
      String? localId,
    }) => db.insert('messages', {
      'local_id': localId ?? 'm$seq',
      'conversation_id': 'c1',
      'sender_id': sender,
      'seq_id': seq,
      'text': text,
      'asset_id': assetId,
      'status': status,
      'created_at': '2026-11-01T09:00:00Z',
      'updated_at': '2026-11-01T09:00:00Z',
    });

    Future<Map<String, Object?>> row(int seq) async => (await db.query(
      'messages',
      where: 'seq_id = ?',
      whereArgs: [seq],
    )).single;

    setUp(() async {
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
      await db.insert('conversations', {
        'id': 'c1',
        'type': 'DIRECT',
        'title': 'c1',
        'created_at': '2026-11-01T09:00:00Z',
      });
      for (final user in ['me', 'peer']) {
        await db.insert('conversation_members', {
          'conversation_id': 'c1',
          'user_id': user,
          'role': 'MEMBER',
          'joined_at': '2026-11-01T09:00:00Z',
        });
      }
      gateway = FakeGateway();
      await gateway.start();
      chat = ChatService(
        client: MockClient((_) async => http.Response('{}', 200)),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OnlineConnectivity(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );
    });

    tearDown(() async {
      await chat.dispose();
      await gateway.stop();
      await db.close();
    });

    test('a live edit replaces the stored content and is acknowledged',
        () async {
      await addMessage(1, assetId: 'a1');
      await chat.ensureConnected();
      await gateway.push({
        'type': 'MESSAGE_EDITED',
        'conversation_id': 'c1',
        'seq_id': 1,
        'text': 'after',
      });
      await until(() => gateway.ofType('EDIT_ACK').isNotEmpty);

      expect(gateway.ofType('EDIT_ACK').single, {
        'type': 'EDIT_ACK',
        'conversation_id': 'c1',
        'seq_id': 1,
      });
      expect((await row(1))['text'], 'after');
      expect((await row(1))['asset_id'], isNull);
      expect((await chat.loadCachedMessages('c1')).single.isEdited, isTrue);
    });

    test('an edit never brings a deleted message back', () async {
      await addMessage(1, text: '', status: 'DELETED');
      await chat.ensureConnected();
      await gateway.push({
        'type': 'MESSAGE_EDITED',
        'conversation_id': 'c1',
        'seq_id': 1,
        'text': 'after',
      });
      await until(() => gateway.ofType('EDIT_ACK').isNotEmpty);

      expect((await row(1))['text'], '');
      expect((await row(1))['status'], 'DELETED');
    });

    test('edits made while offline arrive with the sync', () async {
      await addMessage(1);
      gateway.syncReply = {
        'type': 'BATCH_PUSH',
        'messages': <Object>[],
        'edited_messages': [
          {'seq_id': 1, 'text': 'after'},
        ],
        'has_more': false,
      };
      final announced = chat.frames.firstWhere(
        (f) => f['type'] == 'MESSAGE_EDITED',
      );
      await chat.syncConversation('c1');

      expect((await row(1))['text'], 'after');
      expect((await announced)['seq_id'], 1);
      await until(() => gateway.ofType('SYNC_ACK').isNotEmpty);
      expect(gateway.ofType('SYNC_ACK').last['acked_edited_seq_ids'], [1]);
    });

    test('editing my message stores it and sends EDIT_MESSAGE', () async {
      await addMessage(1, sender: 'me');
      await chat.editMessage(conversationId: 'c1', seqId: 1, text: ' after ');
      await until(() => gateway.ofType('EDIT_MESSAGE').isNotEmpty);

      expect(gateway.ofType('EDIT_MESSAGE').single, {
        'type': 'EDIT_MESSAGE',
        'conversation_id': 'c1',
        'seq_id': 1,
        'text': 'after',
      });
      expect((await row(1))['text'], 'after');
      expect((await row(1))['is_edited'], 1);
    });

    test('a refused edit is undone, not taken for a failed delete', () async {
      await addMessage(1, sender: 'me');
      await addMessage(2, sender: 'me', text: 'other');
      gateway.failEdits = true;
      await chat.ensureConnected();
      final error = chat.frames.firstWhere((f) => f['code'] == 'EDIT_FAILED');
      await chat.editMessage(conversationId: 'c1', seqId: 1, text: 'after');

      expect((await error)['seq_id'], 1);
      expect((await row(1))['text'], 'before');
      expect((await row(1))['is_edited'], 0);
      expect((await row(2))['text'], 'other');
    });

    test("another member's message cannot be edited", () async {
      await addMessage(1);
      await expectLater(
        chat.editMessage(conversationId: 'c1', seqId: 1, text: 'after'),
        throwsA(isA<ChatServiceException>()),
      );
      expect((await row(1))['text'], 'before');
    });

    test('a large outbox is sent in frames the gateway accepts', () async {
      // 20 × 10 KB: one batch of these used to be ~200 KB.
      for (var i = 0; i < 20; i++) {
        await addMessage(
          null,
          localId: 'p$i',
          sender: 'me',
          status: 'PENDING',
          text: 'س' * 5000,
        );
      }
      await addMessage(
        null,
        localId: 'huge',
        sender: 'me',
        status: 'PENDING',
        text: 'س' * 40000,
      );
      await chat.ensureConnected();
      await until(
        () =>
            gateway
                .ofType('SEND_BATCH')
                .expand((f) => f['messages'] as List)
                .length ==
            20,
      );

      expect(gateway.overLimit, isFalse);
      final huge = await db.query('messages', where: "local_id = 'huge'");
      expect(huge.single['status'], 'FAILED');
    });

    test('a message too long for a frame is refused before it is queued',
        () async {
      await expectLater(
        chat.sendTextMessage(
          localId: 'x',
          conversationId: 'c1',
          text: 'س' * 40000,
        ),
        throwsA(isA<ChatServiceException>()),
      );
      expect(await db.query('messages'), isEmpty);
    });
  });

  test('batches keep order and the 50-message limit', () {
    final batches = ChatService.splitIntoBatches([
      for (var i = 0; i < 120; i++) {'local_id': '$i', 'text': 'x'},
    ]);
    expect(batches.map((b) => b.length), [50, 50, 20]);
    expect(
      batches.expand((b) => b).map((m) => m['local_id']),
      [for (var i = 0; i < 120; i++) '$i'],
    );
  });

  test('an older database gains the edited flag and keeps its messages',
      () async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    await createChatSchemaV5(db);
    await AppDatabase.upgradeSchema(db, 5);
    await AppDatabase.upgradeSchema(db, 9); // replay after a rollback
    final columns = await db.rawQuery('PRAGMA table_info(messages)');
    expect(columns.where((c) => c['name'] == 'is_edited'), hasLength(1));
  });

  test('only my own sent plain text can be edited', () {
    ChatMessage m({
      bool isMe = true,
      int? seqId = 1,
      ChatMessageKind kind = ChatMessageKind.text,
    }) => ChatMessage(
      localId: 'l',
      conversationId: 'c1',
      senderId: 'me',
      senderName: '',
      isMe: isMe,
      kind: kind,
      text: 'hi',
      status: ChatMessageStatus.sent,
      seqId: seqId,
      createdAt: DateTime(2026),
    );
    expect(m().canEdit, isTrue);
    expect(m(isMe: false).canEdit, isFalse);
    expect(m(seqId: null).canEdit, isFalse);
    expect(m(kind: ChatMessageKind.voice).canEdit, isFalse);
  });

  for (final locale in ['en', 'ar']) {
    testWidgets('the composer shows edit mode and saves ($locale)',
        (tester) async {
      var saved = 0, cancelled = 0;
      final controller = TextEditingController(text: 'hello');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ConversationComposer(
              controller: controller,
              replyingTo: null,
              editing: true,
              editingText: 'hello',
              onCancelEdit: () => cancelled++,
              pendingOfflineCount: 0,
              isRecording: false,
              onSendText: () => saved++,
              onCancelReply: () {},
              onRetryAll: () {},
              onAttachmentPressed: () {},
              onStickerPressed: () {},
              onStartVoiceRecording: () async {},
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('composer-editing')), findsOneWidget);
      expect(find.byIcon(Icons.attach_file_rounded), findsNothing);
      expect(find.byType(StickerIcon), findsNothing);
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect((saved, cancelled), (1, 1));
      expect(tester.takeException(), isNull);
    });
  }
}
