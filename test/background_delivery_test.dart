import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_refresh_bridge.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/background_delivery.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub, {int exp = 4102444800}) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': exp})}.s';
}

class OnlineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Local gateway: answers SYNC_CONVERSATION with [batchFor], records every
/// frame, and can refuse the handshake or stay silent.
class Gateway {
  late HttpServer _server;
  final Map<String, Map<String, dynamic>> batchFor = {};
  final frames = <Map<String, dynamic>>[];
  int handshakes = 0;
  bool rejectHandshake = false;
  bool silent = false;

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      handshakes++;
      if (rejectHandshake) {
        request.response.statusCode = 401;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        frames.add(frame);
        if (silent) return;
        if (frame['type'] == 'SYNC_CONVERSATION') {
          final conv = frame['conversation_id'] as String;
          socket.add(jsonEncode(batchFor[conv] ??
              {'type': 'BATCH_PUSH', 'messages': [], 'has_more': false}));
        }
      });
    });
  }

  Iterable<Map<String, dynamic>> ofType(String type) =>
      frames.where((f) => f['type'] == type);

  Future<void> stop() => _server.close(force: true);
}

Map<String, dynamic> pushData(String conv, int seq) => {
      'notification_id': '$conv:$seq:me',
      'type': 'chat.message',
      'conversation_id': conv,
      'message_seq_id': '$seq',
    };

Map<String, dynamic> peerMessage(String conv, int seq) => {
      'sender_id': 'peer',
      'local_id': 'peer-$seq',
      'conversation_id': conv,
      'text': 'hello $seq',
      'created_at': '2026-11-24T09:00:0${seq}Z',
      'seq_id': seq,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late Gateway gateway;
  late int refreshes;

  ChatService backgroundService() => ChatService(
        client: MockClient((_) async => http.Response('{}', 200)),
        authSession: AuthSession(() async => refreshes++),
        connectivityFactory: () => OnlineConnectivity(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
        backgroundTask: true,
      );

  Future<void> seedConversation(String conv, {int cursor = 1}) async {
    await db.insert('conversations', {
      'id': conv,
      'type': 'DIRECT',
      'title': conv,
      'created_at': '2026-11-24T08:00:00Z',
    });
    for (final user in ['me', 'peer']) {
      await db.insert('conversation_members', {
        'conversation_id': conv,
        'user_id': user,
        'role': 'MEMBER',
        'joined_at': '2026-11-24T08:00:00Z',
        'last_synced_seq_id': user == 'me' ? cursor : 0,
      });
    }
    await db.insert('messages', {
      'local_id': '$conv-1',
      'conversation_id': conv,
      'sender_id': 'peer',
      'seq_id': 1,
      'text': 'earlier',
      'status': 'DELIVERED',
      'created_at': '2026-11-24T08:00:01Z',
      'updated_at': '2026-11-24T08:00:01Z',
    });
  }

  Future<bool> stored(String conv, int seq) async => (await db.query(
        'messages',
        where: 'conversation_id = ? AND seq_id = ?',
        whereArgs: [conv, seq],
      ))
          .isNotEmpty;

  setUp(() async {
    ChatService.clearAllCachedIdentities();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    refreshes = 0;
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        singleInstance: false,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'me');
    gateway = Gateway();
    await gateway.start();
  });

  tearDown(() async {
    await gateway.stop();
    await db.close();
  });

  group('push-triggered delivery (app closed)', () {
    test('the pushed message is fetched, stored, then acknowledged; '
        'nothing else is synced or sent', () async {
      await seedConversation('d1');
      await seedConversation('other');
      // An unsent message of mine: the app sends it on open, not here.
      await db.insert('messages', {
        'local_id': 'mine-pending',
        'conversation_id': 'other',
        'sender_id': 'me',
        'text': 'draft',
        'status': 'PENDING',
        'created_at': '2026-11-24T08:30:00Z',
        'updated_at': '2026-11-24T08:30:00Z',
      });
      gateway.batchFor['d1'] = {
        'type': 'BATCH_PUSH',
        'messages': [peerMessage('d1', 2)],
        'has_more': false,
      };

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(outcome, BackgroundDeliveryOutcome.delivered);
      expect(await stored('d1', 2), isTrue);
      final acks = gateway.ofType('ACK_DELIVERY').toList();
      expect(acks.map((f) => f['seq_id']), everyElement(2));
      expect(acks, isNotEmpty);
      expect(gateway.ofType('SYNC_ACK').single['updated_last_seq_id'], 2);
      // Stored before acknowledged: the sync page is committed first.
      final order = gateway.frames.map((f) => f['type']).toList();
      expect(order.first, 'SYNC_CONVERSATION');
      expect(
        gateway.ofType('SYNC_CONVERSATION').map((f) => f['conversation_id']),
        ['d1'],
        reason: 'only the conversation the push named',
      );
      expect(gateway.ofType('SEND_BATCH'), isEmpty);
      expect(gateway.ofType('SEND_MESSAGE'), isEmpty);
      expect(gateway.ofType('ACK_READ'), isEmpty, reason: 'never marks read');
      expect(refreshes, 0);
    });

    test('a message already stored (duplicate push, or an ack that never '
        'reached the server) is acknowledged again', () async {
      await seedConversation('d1', cursor: 2);
      await db.insert('messages', {
        'local_id': 'peer-2',
        'conversation_id': 'd1',
        'sender_id': 'peer',
        'seq_id': 2,
        'text': 'hello 2',
        'status': 'DELIVERED',
        'created_at': '2026-11-24T09:00:02Z',
        'updated_at': '2026-11-24T09:00:02Z',
      });

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(outcome, BackgroundDeliveryOutcome.delivered);
      expect(gateway.ofType('ACK_DELIVERY').map((f) => f['seq_id']),
          contains(2));
    });

    test('a message that could not be fetched is not acknowledged',
        () async {
      await seedConversation('d1');
      // The server answers, but without message 2.

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(outcome, BackgroundDeliveryOutcome.notDelivered);
      expect(await stored('d1', 2), isFalse);
      expect(
        gateway.ofType('ACK_DELIVERY').where((f) => f['seq_id'] == 2),
        isEmpty,
      );
    });

    test('an expired session is renewed (app closed for over an hour), '
        'then the message is delivered', () async {
      await seedConversation('d1');
      FlutterSecureStorage.setMockInitialValues({
        'access_token': jwtFor('me', exp: 1000000000),
        'refresh_token': 'r1',
      });
      gateway.batchFor['d1'] = {
        'type': 'BATCH_PUSH',
        'messages': [peerMessage('d1', 2)],
        'has_more': false,
      };
      var renewals = 0;

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
        refreshSession: () async {
          renewals++;
          await TokenStorage().saveTokens(
            accessToken: jwtFor('me'),
            refreshToken: 'r2',
          );
          return RefreshResult.refreshed;
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(renewals, 1);
      expect(outcome, BackgroundDeliveryOutcome.delivered);
      expect(gateway.ofType('ACK_DELIVERY').map((f) => f['seq_id']),
          contains(2));
      expect(refreshes, 0, reason: 'the socket itself never refreshes');
    });

    test('if the session cannot be renewed, nothing connects and the user '
        'stays signed in', () async {
      await seedConversation('d1');
      final expired = jwtFor('me', exp: 1000000000);
      FlutterSecureStorage.setMockInitialValues({
        'access_token': expired,
        'refresh_token': 'r1',
      });

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
        refreshSession: () async => RefreshResult.temporaryFailure,
      );

      expect(outcome, BackgroundDeliveryOutcome.sessionExpired);
      expect(gateway.handshakes, 0);
      expect(await TokenStorage().getAccessToken(), expired);
    });

    test('the first message of a chat this device has never seen: the chat '
        'is stored first, then the message, then it is acknowledged',
        () async {
      // No local row for 'new-chat' at all.
      gateway.batchFor['new-chat'] = {
        'type': 'BATCH_PUSH',
        'messages': [peerMessage('new-chat', 1)],
        'has_more': false,
      };
      final rest = <String>[];
      ChatService service() => ChatService(
            client: MockClient((request) async {
              rest.add('${request.method} ${request.url.path}');
              if (request.url.path == '/api/v1/conversations/new-chat') {
                return http.Response(
                  jsonEncode({
                    'id': 'new-chat',
                    'type': 'DIRECT',
                    'title': '',
                    'members': [
                      {'user_id': 'me', 'role': 'MEMBER'},
                      {'user_id': 'peer', 'role': 'MEMBER'},
                    ],
                  }),
                  200,
                );
              }
              return http.Response('{}', 404);
            }),
            authSession: AuthSession(() async => refreshes++),
            connectivityFactory: () => OnlineConnectivity(),
            webSocketConnector: (url, headers) =>
                WebSocket.connect(gateway.url, headers: headers),
            backgroundTask: true,
          );

      final outcome = await BackgroundDelivery.handle(
        pushData('new-chat', 1),
        createService: service,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(outcome, BackgroundDeliveryOutcome.delivered);
      expect(rest, contains('GET /api/v1/conversations/new-chat'));
      expect(
        (await db.query('conversations', where: 'id = ?',
                whereArgs: ['new-chat']))
            .length,
        1,
      );
      expect(await stored('new-chat', 1), isTrue);
      expect(gateway.ofType('ACK_DELIVERY').map((f) => f['seq_id']),
          contains(1));
      // At most the one batched name lookup; no per-member profile fetches.
      expect(rest.where((r) => r.startsWith('GET /api/v1/users/')), isEmpty,
          reason: 'no member profiles fetched in the background');
    });

    test('a handshake the server rejects is not retried with a refresh',
        () async {
      await seedConversation('d1');
      gateway.rejectHandshake = true;

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
      );

      expect(outcome, BackgroundDeliveryOutcome.notDelivered);
      expect(refreshes, 0,
          reason: 'single-use refresh tokens: only the app refreshes');
      expect(await TokenStorage().getAccessToken(), isNotNull,
          reason: 'still signed in');
    });

    test('signed out, or not a chat push: nothing happens', () async {
      FlutterSecureStorage.setMockInitialValues({});
      expect(
        await BackgroundDelivery.handle(pushData('d1', 2),
            createService: backgroundService),
        BackgroundDeliveryOutcome.signedOut,
      );
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      expect(
        await BackgroundDelivery.handle({'type': 'workspace.task'},
            createService: backgroundService),
        BackgroundDeliveryOutcome.ignored,
      );
      expect(
        await BackgroundDelivery.handle(
            {'type': 'chat.message', 'conversation_id': 'd1'},
            createService: backgroundService),
        BackgroundDeliveryOutcome.ignored,
      );
      expect(gateway.handshakes, 0);
    });

    test('a server that never answers is cut off at the time limit',
        () async {
      await seedConversation('d1');
      gateway.silent = true;
      final watch = Stopwatch()..start();

      final outcome = await BackgroundDelivery.handle(
        pushData('d1', 2),
        createService: backgroundService,
        limit: const Duration(seconds: 1),
      );

      expect(outcome, BackgroundDeliveryOutcome.notDelivered);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(gateway.ofType('ACK_DELIVERY'), isEmpty);
    });
  });

  group('renewing the session from the background', () {
    tearDown(AuthRefreshBridge.stopServing);

    test('while the app runs, the app refreshes (one shared refresh)',
        () async {
      var appRefreshes = 0;
      var localRefreshes = 0;
      AuthRefreshBridge.serve(AuthSession(() async => appRefreshes++));

      final result = await AuthRefreshBridge.refreshFromBackground(
        localSession: AuthSession(() async => localRefreshes++),
      );

      expect(result, RefreshResult.refreshed);
      expect(appRefreshes, 1);
      expect(localRefreshes, 0, reason: 'never two refreshes at once');
    });

    test('when the app is not running, the background refreshes itself',
        () async {
      var localRefreshes = 0;
      final result = await AuthRefreshBridge.refreshFromBackground(
        localSession: AuthSession(() async => localRefreshes++),
      );
      expect(result, RefreshResult.refreshed);
      expect(localRefreshes, 1);
    });
  });

  group('the app closes its socket soon after going to the background', () {
    testWidgets('closed after the grace period, reopened on resume',
        (tester) async {
      var connected = false;
      var closes = 0;
      var connects = 0;
      final manager = ChatConnectionManager(
        connect: () async {
          connects++;
          connected = true;
        },
        isConnected: () => connected,
        closeForBackground: () async {
          closes++;
          connected = false;
        },
        connectivityFactory: () => OnlineConnectivity(),
      );
      await manager.start();
      await tester.pump();
      expect(connected, isTrue);

      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 4));
      expect(closes, 0, reason: 'a quick app switch keeps the socket');
      await tester.pump(const Duration(seconds: 2));
      expect(closes, 1);
      expect(connected, isFalse);
      expect(manager.state.value, ChatConnectionState.disconnected);

      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(connected, isTrue);
      expect(connects, 2);

      manager.dispose();
    });

    testWidgets('returning within the grace period keeps the socket',
        (tester) async {
      var connected = false;
      var closes = 0;
      final manager = ChatConnectionManager(
        connect: () async => connected = true,
        isConnected: () => connected,
        closeForBackground: () async {
          closes++;
          connected = false;
        },
        connectivityFactory: () => OnlineConnectivity(),
      );
      await manager.start();
      await tester.pump();

      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 3));
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 10));

      expect(closes, 0);
      expect(connected, isTrue);
      manager.dispose();
    });

    testWidgets('a detached app closes at once', (tester) async {
      var connected = false;
      var closes = 0;
      final manager = ChatConnectionManager(
        connect: () async => connected = true,
        isConnected: () => connected,
        closeForBackground: () async {
          closes++;
          connected = false;
        },
        connectivityFactory: () => OnlineConnectivity(),
      );
      await manager.start();
      await tester.pump();

      manager.didChangeAppLifecycleState(AppLifecycleState.detached);
      await tester.pump();
      expect(closes, 1);
      manager.dispose();
    });
  });
}
