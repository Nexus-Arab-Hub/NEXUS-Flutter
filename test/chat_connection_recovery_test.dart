import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  int get openSockets =>
      accepted.where((s) => s.readyState == WebSocket.open).length;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      authHeaders.add(request.headers.value('authorization'));
      final socket = await WebSocketTransformer.upgrade(request);
      accepted.add(socket);
      socket.listen((_) {}, onDone: () {});
    });
  }

  Future<void> dropAll() async {
    for (final s in accepted) {
      await s.close(WebSocketStatus.goingAway);
    }
  }

  Future<void> stop() => _server.close(force: true);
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

  late LocalGateway gateway;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    gateway = LocalGateway();
    await gateway.start();
  });

  tearDown(() => gateway.stop());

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
