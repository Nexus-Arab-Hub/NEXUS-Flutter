import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The exact failure dart:io raises when the gateway rejects the upgrade.
WebSocketException handshake401() => const WebSocketException(
      "Connection to 'http://gateway/ws' was not upgraded to websocket",
      401,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late Uri serverUri;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'expired-token',
      'refresh_token': 'refresh-1',
    });
    SharedPreferences.setMockInitialValues({});

    // Real local WebSocket endpoint for the successful handshake.
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    serverUri = Uri.parse('ws://127.0.0.1:${server.port}/ws');
    server.listen((request) async {
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((_) {}, onDone: () {});
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  AuthSession rotatingSession(void Function() onRefresh) {
    return AuthSession(() async {
      onRefresh();
      await TokenStorage().saveTokens(
        accessToken: 'fresh-token',
        refreshToken: 'refresh-2',
      );
    });
  }

  group('ChatService WebSocket 401 recovery (F-1)', () {
    test('401 then success: connect() completes and uses the fresh token',
        () async {
      var refreshes = 0;
      final sentTokens = <Object?>[];
      final service = ChatService(
        authSession: rotatingSession(() => refreshes++),
        webSocketConnector: (url, headers) async {
          sentTokens.add(headers['Authorization']);
          if (sentTokens.length == 1) throw handshake401();
          return WebSocket.connect(serverUri.toString(), headers: headers);
        },
      );

      // Before the fix this future never completed (it awaited itself).
      await service.connect().timeout(const Duration(seconds: 5));

      expect(service.isConnected, isTrue);
      expect(refreshes, 1);
      expect(sentTokens, ['Bearer expired-token', 'Bearer fresh-token']);

      // Later callers are not wedged on a stuck in-flight attempt.
      await service.connect().timeout(const Duration(seconds: 5));

      await service.dispose();
    });

    test('repeated 401s fail after one refresh instead of hanging or looping',
        () async {
      var refreshes = 0;
      var handshakes = 0;
      final service = ChatService(
        authSession: rotatingSession(() => refreshes++),
        webSocketConnector: (url, headers) async {
          handshakes++;
          throw handshake401();
        },
      );

      await expectLater(
        service.connect().timeout(const Duration(seconds: 5)),
        throwsA(isA<ChatServiceException>()),
      );
      expect(refreshes, 1);
      expect(handshakes, 2);
      expect(service.isConnected, isFalse);

      // The in-flight slot was released: a new attempt really runs again.
      await expectLater(
        service.connect().timeout(const Duration(seconds: 5)),
        throwsA(isA<ChatServiceException>()),
      );
      expect(handshakes, 4);

      await service.dispose();
    });

    test('a failed refresh surfaces an error without retrying the handshake',
        () async {
      var handshakes = 0;
      final service = ChatService(
        authSession: AuthSession(() async {
          throw Exception('refresh service unavailable');
        }),
        webSocketConnector: (url, headers) async {
          handshakes++;
          throw handshake401();
        },
      );

      await expectLater(
        service.connect().timeout(const Duration(seconds: 5)),
        throwsA(isA<ChatServiceException>()),
      );
      expect(handshakes, 1);

      await service.dispose();
    });

    test('concurrent connect() calls share a single handshake', () async {
      var handshakes = 0;
      final service = ChatService(
        authSession: rotatingSession(() {}),
        webSocketConnector: (url, headers) async {
          handshakes++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return WebSocket.connect(serverUri.toString(), headers: headers);
        },
      );

      await Future.wait([
        service.connect(),
        service.connect(),
        service.connect(),
      ]).timeout(const Duration(seconds: 5));

      expect(handshakes, 1);
      expect(service.isConnected, isTrue);

      await service.dispose();
    });
  });
}
