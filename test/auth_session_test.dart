import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/token_storage.dart';

final Uri apiBase = Uri.parse('http://api.test:8080');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TokenStorage storage;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'old-token',
      'refresh_token': 'refresh-1',
    });
    storage = TokenStorage();
  });

  /// Refresher that rotates the stored access token, counting invocations.
  ({AuthSession session, int Function() calls}) rotatingSession({
    Duration delay = Duration.zero,
  }) {
    var calls = 0;
    final session = AuthSession(() async {
      calls++;
      await Future<void>.delayed(delay);
      await storage.saveTokens(
        accessToken: 'new-token',
        refreshToken: 'refresh-2',
      );
    });
    return (session: session, calls: () => calls);
  }

  group('AuthSession single-flight refresh', () {
    test('concurrent refresh() calls share one attempt', () async {
      final s = rotatingSession(delay: const Duration(milliseconds: 20));

      final results = await Future.wait(
        List.generate(5, (_) => s.session.refresh()),
      );

      expect(s.calls(), 1);
      expect(results, everyElement(RefreshResult.refreshed));
    });

    test('SessionExpiredException maps to sessionExpired and emits event',
        () async {
      final session = AuthSession(() async {
        throw SessionExpiredException('revoked');
      });
      final events = <void>[];
      final sub = session.onSessionExpired.listen(events.add);

      expect(await session.refresh(), RefreshResult.sessionExpired);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      await sub.cancel();
    });

    test('transient failure maps to temporaryFailure without expiry event',
        () async {
      final session = AuthSession(() async {
        throw AuthTemporaryException('503');
      });
      var expired = false;
      final sub = session.onSessionExpired.listen((_) => expired = true);

      expect(await session.refresh(), RefreshResult.temporaryFailure);
      await Future<void>.delayed(Duration.zero);
      expect(expired, isFalse);
      await sub.cancel();
    });

    test('a new attempt starts after the previous one completed', () async {
      final s = rotatingSession();
      await s.session.refresh();
      await s.session.refresh();
      expect(s.calls(), 2);
    });

    test('after a transient failure, refreshes within the cooldown do not '
        'call the server', () async {
      var now = DateTime(2026, 10, 27, 15);
      var calls = 0;
      var fail = true;
      final session = AuthSession(
        () async {
          calls++;
          if (fail) throw AuthTemporaryException('500');
        },
        const Duration(seconds: 30),
        () => now,
      );

      expect(await session.refresh(), RefreshResult.temporaryFailure);
      for (var i = 0; i < 10; i++) {
        expect(await session.refresh(), RefreshResult.temporaryFailure);
      }
      expect(calls, 1, reason: 'a failing refresh endpoint must not be hammered');

      // Once the cooldown has passed, the server is tried again.
      now = now.add(const Duration(seconds: 31));
      fail = false;
      expect(await session.refresh(), RefreshResult.refreshed);
      expect(calls, 2);

      // A success clears the cooldown.
      expect(await session.refresh(), RefreshResult.refreshed);
      expect(calls, 3);
    });

    test('a 401 storm during the cooldown sends each request once, '
        'with no refresh calls', () async {
      var calls = 0;
      final session = AuthSession(() async {
        calls++;
        throw AuthTemporaryException('500');
      });
      var sends = 0;
      final client = AuthenticatedClient(
        inner: MockClient((_) async {
          sends++;
          return http.Response('', 401);
        }),
        session: session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      for (var i = 0; i < 20; i++) {
        final response = await client.get(
          apiBase.resolve('/api/v1/tasks/$i'),
          headers: {'Authorization': 'Bearer old-token'},
        );
        expect(response.statusCode, 401);
      }

      expect(calls, 1);
      expect(sends, 20);
    });
  });

  group('AuthenticatedClient', () {
    test('401 triggers one refresh and replays the request with the new token',
        () async {
      final s = rotatingSession();
      final seen = <({String? auth, String body})>[];
      final inner = MockClient((request) async {
        seen.add((auth: request.headers['Authorization'], body: request.body));
        return http.Response(
          '',
          request.headers['Authorization'] == 'Bearer new-token' ? 200 : 401,
        );
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.post(
        apiBase.resolve('/api/v1/workspaces'),
        headers: {
          'Authorization': 'Bearer old-token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'name': 'Algorithms'}),
      );

      expect(response.statusCode, 200);
      expect(s.calls(), 1);
      expect(seen, hasLength(2));
      expect(seen[0].auth, 'Bearer old-token');
      expect(seen[1].auth, 'Bearer new-token');
      // The body is replayed intact on the retry.
      expect(seen[1].body, seen[0].body);
      expect(jsonDecode(seen[1].body), {'name': 'Algorithms'});
    });

    test('concurrent 401s refresh exactly once', () async {
      final s = rotatingSession(delay: const Duration(milliseconds: 20));
      final inner = MockClient((request) async {
        return http.Response(
          '',
          request.headers['Authorization'] == 'Bearer new-token' ? 200 : 401,
        );
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final responses = await Future.wait(List.generate(
        5,
        (i) => client.get(
          apiBase.resolve('/api/v1/tasks/$i'),
          headers: {'Authorization': 'Bearer old-token'},
        ),
      ));

      expect(s.calls(), 1);
      expect(responses.map((r) => r.statusCode), everyElement(200));
    });

    test('a request that raced a finished refresh retries without refreshing',
        () async {
      final s = rotatingSession();
      // Simulate another request having already rotated the token.
      await storage.saveTokens(
        accessToken: 'new-token',
        refreshToken: 'refresh-2',
      );
      final inner = MockClient((request) async {
        return http.Response(
          '',
          request.headers['Authorization'] == 'Bearer new-token' ? 200 : 401,
        );
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.get(
        apiBase.resolve('/api/v1/workspaces'),
        headers: {'Authorization': 'Bearer old-token'},
      );

      expect(response.statusCode, 200);
      expect(s.calls(), 0);
    });

    test('a 401 after the retry is returned without a second refresh',
        () async {
      final s = rotatingSession();
      var sends = 0;
      final inner = MockClient((request) async {
        sends++;
        return http.Response('', 401);
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.get(
        apiBase.resolve('/api/v1/workspaces'),
        headers: {'Authorization': 'Bearer old-token'},
      );

      expect(response.statusCode, 401);
      expect(s.calls(), 1);
      expect(sends, 2);
    });

    test('a failed refresh returns the original 401 without retrying',
        () async {
      var sends = 0;
      final session = AuthSession(() async {
        throw SessionExpiredException('revoked');
      });
      final inner = MockClient((request) async {
        sends++;
        return http.Response('', 401);
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.get(
        apiBase.resolve('/api/v1/workspaces'),
        headers: {'Authorization': 'Bearer old-token'},
      );

      expect(response.statusCode, 401);
      expect(sends, 1);
    });

    test('never sends a bearer token to a non-API host and never retries it',
        () async {
      final s = rotatingSession();
      final seenAuth = <String?>[];
      final inner = MockClient((request) async {
        seenAuth.add(request.headers['Authorization']);
        return http.Response('', 401);
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      // Same host, different port (MinIO) and a foreign host.
      await client.get(
        Uri.parse('http://api.test:9000/media-uploads/x?X-Amz-Signature=s'),
        headers: {'Authorization': 'Bearer old-token'},
      );
      await client.get(
        Uri.parse('https://example.com/file'),
        headers: {'authorization': 'Bearer old-token'},
      );

      expect(seenAuth, [null, null]);
      expect(s.calls(), 0);
    });

    test('unauthenticated API requests are not retried', () async {
      final s = rotatingSession();
      var sends = 0;
      final inner = MockClient((request) async {
        sends++;
        return http.Response('', 401);
      });
      final client = AuthenticatedClient(
        inner: inner,
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.get(apiBase.resolve('/api/v1/public'));

      expect(response.statusCode, 401);
      expect(sends, 1);
      expect(s.calls(), 0);
    });

    test('non-401 responses pass through untouched', () async {
      final s = rotatingSession();
      final client = AuthenticatedClient(
        inner: MockClient((_) async => http.Response('nope', 403)),
        session: s.session,
        tokenStorage: storage,
        apiBaseUri: apiBase,
      );

      final response = await client.get(
        apiBase.resolve('/api/v1/workspaces'),
        headers: {'Authorization': 'Bearer old-token'},
      );

      expect(response.statusCode, 403);
      expect(response.body, 'nope');
      expect(s.calls(), 0);
    });
  });
}
