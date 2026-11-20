import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwt({required DateTime expiry}) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({
        'sub': 'u1',
        'exp': expiry.millisecondsSinceEpoch ~/ 1000,
      })}.sig';
}

/// Local gateway stand-in that records every accepted socket.
class LocalGateway {
  late HttpServer _server;
  final List<WebSocket> accepted = [];
  final List<String?> authHeaders = [];
  final List<Map<String, dynamic>> frames = [];
  final Set<WebSocket> _open = {};

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  int get openSockets => _open.length;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      authHeaders.add(request.headers.value('authorization'));
      final socket = await WebSocketTransformer.upgrade(request);
      accepted.add(socket);
      _open.add(socket);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        frames.add(frame);
        if (frame['type'] == 'SYNC_CONVERSATION') {
          socket.add(jsonEncode({'type': 'BATCH_PUSH', 'messages': [], 'has_more': false}));
        } else if (frame['type'] == 'SEND_BATCH') {
          for (final message in frame['messages'] as List) {
            socket.add(jsonEncode({
              'type': 'SEND_ACK',
              'local_id': message['local_id'],
              'seq_id': 1,
              'status': 'SENT',
            }));
          }
        }
      }, onDone: () => _open.remove(socket));
    });
  }

  Future<void> dropAll() async {
    for (final s in accepted) {
      await s.close(WebSocketStatus.goingAway);
    }
  }

  Future<void> stop() => _server.close(force: true);
}

/// Simulates a Dart socket whose stream is already done while readyState
/// still reports open, as observed after Android lost its network.
class StaleOpenSocket extends Stream<dynamic> implements WebSocket {
  StaleOpenSocket(this.delegate);

  final WebSocket delegate;

  @override
  int get readyState => WebSocket.open;

  @override
  int? get closeCode => delegate.closeCode;

  @override
  String? get closeReason => delegate.closeReason;

  @override
  set pingInterval(Duration? value) => delegate.pingInterval = value;

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => delegate.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  void add(dynamic data) => delegate.add(data);

  @override
  Future<void> close([int? code, String? reason]) async {
    await delegate.close(code, reason);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class AlwaysOnline implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

Future<void> waitUntil(bool Function() condition, {int seconds = 8}) async {
  final deadline = DateTime.now().add(Duration(seconds: seconds));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition not met within ${seconds}s');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalGateway gateway;
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'u1');
    gateway = LocalGateway();
    await gateway.start();
  });

  tearDown(() async {
    await gateway.stop();
    await AppDatabase.instance.close();
  });

  ChatService service({AuthSession? session}) => ChatService(
        authSession: session ?? AuthSession(() async {}),
        connectivityFactory: () => AlwaysOnline(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );

  test('a server-side drop is recovered automatically with ONE new socket',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime.now().add(const Duration(hours: 1))),
    });
    final chat = service();
    await chat.ensureConnected();
    expect(chat.isConnected, isTrue);
    await waitUntil(() => gateway.accepted.length == 1);

    await gateway.dropAll(); // e.g. gateway restart / network blip
    await waitUntil(() => gateway.accepted.length == 2 && chat.isConnected);

    expect(gateway.openSockets, 1, reason: 'no duplicate sockets');
    expect(chat.connectionState.value, ChatConnectionState.connected);

    // Nothing else trickles in afterwards.
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(gateway.accepted, hasLength(2));
    await chat.dispose();
  });

  test('a stale open socket is replaced and the outbox is replayed', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime.now().add(const Duration(hours: 1))),
    });
    var attempts = 0;
    final chat = ChatService(
      authSession: AuthSession(() async {}),
      connectivityFactory: AlwaysOnline.new,
      webSocketConnector: (_, headers) async {
        final socket = await WebSocket.connect(gateway.url, headers: headers);
        return ++attempts == 1 ? StaleOpenSocket(socket) : socket;
      },
    );
    addTearDown(chat.dispose);

    await db.insert('conversations', {
      'id': 'chat-1',
      'type': 'DIRECT',
      'created_at': '2026-11-01T09:00:00Z',
    });
    await chat.startConnectionManagement();
    await waitUntil(() => gateway.frames.any((frame) => frame['type'] == 'SYNC_ACK'));
    await db.insert('messages', {
      'local_id': 'queued-during-drop',
      'conversation_id': 'chat-1',
      'sender_id': 'u1',
      'status': 'PENDING',
      'text': 'reconnect test',
      'created_at': '2026-11-01T09:00:01Z',
      'updated_at': '2026-11-01T09:00:01Z',
    });
    final ack = chat.frames.firstWhere((frame) => frame['type'] == 'SEND_ACK');

    await gateway.dropAll();
    await waitUntil(() => attempts == 2 && chat.isConnected, seconds: 4);
    expect((await ack.timeout(const Duration(seconds: 4)))['local_id'], 'queued-during-drop');

    expect(gateway.accepted, hasLength(2));
    expect(chat.connectionState.value, ChatConnectionState.connected);
    final replay = gateway.frames.singleWhere((frame) => frame['type'] == 'SEND_BATCH');
    expect((replay['messages'] as List).single['local_id'], 'queued-during-drop');
    final message = (await db.query('messages')).single;
    expect(message['status'], 'SENT');
    expect(message['seq_id'], 1);
  });

  test('an intentional disconnect does not reconnect', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime.now().add(const Duration(hours: 1))),
    });
    final chat = service();
    await chat.ensureConnected();
    await waitUntil(() => gateway.accepted.length == 1);
    await chat.disconnect();

    await Future<void>.delayed(const Duration(seconds: 2));
    expect(gateway.accepted, hasLength(1));
    expect(chat.isConnected, isFalse);
    await chat.dispose();
  });

  test('no token: auth required, and no retry loop', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final chat = service();
    await chat.ensureConnected();

    expect(chat.connectionState.value, ChatConnectionState.authRequired);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(gateway.accepted, isEmpty);
    await chat.dispose();
  });

  test('an expired token is refreshed BEFORE the handshake', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime(2020)),
      'refresh_token': 'r1',
    });
    final fresh = jwt(expiry: DateTime.now().add(const Duration(hours: 1)));
    var refreshes = 0;
    final chat = service(
      session: AuthSession(() async {
        refreshes++;
        await TokenStorage().saveTokens(accessToken: fresh, refreshToken: 'r2');
      }),
    );

    await chat.ensureConnected();

    expect(chat.isConnected, isTrue);
    await waitUntil(() => gateway.authHeaders.length == 1);
    expect(refreshes, 1);
    expect(gateway.authHeaders, ['Bearer $fresh'],
        reason: 'one handshake, already with the fresh token');
    await chat.dispose();
  });

  test('a rejected refresh token stops reconnecting (auth required)',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime(2020)),
      'refresh_token': 'revoked',
    });
    final chat = service(
      session: AuthSession(() async {
        throw SessionExpiredException('refresh token revoked');
      }),
    );

    await chat.ensureConnected();

    expect(chat.connectionState.value, ChatConnectionState.authRequired);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(gateway.accepted, isEmpty);
    await chat.dispose();
  });

  test('logout teardown closes the socket and prevents any reconnect',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwt(expiry: DateTime.now().add(const Duration(hours: 1))),
    });
    final chat = service();
    await chat.ensureConnected();
    await waitUntil(() => gateway.accepted.length == 1);
    await chat.dispose(); // same teardown path resetShared() uses

    await gateway.dropAll();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(gateway.accepted, hasLength(1));
    expect(gateway.openSockets, 0);
  });
}
