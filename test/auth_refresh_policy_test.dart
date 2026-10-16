import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/token_storage.dart';

/// Unsigned JWT with the given subject — enough for JwtDecoder.decode.
String fakeJwt(String sub) {
  String part(Map<String, dynamic> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({
        'sub': sub,
        'exp': 4102444800,
      })}.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TokenStorage storage;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'old-access',
      'refresh_token': 'old-refresh',
    });
    storage = TokenStorage();
  });

  AuthService serviceReturning(http.Response response) =>
      AuthService(client: MockClient((_) async => response));

  group('AuthService.refreshToken session policy (F-2)', () {
    for (final status in [400, 401, 404]) {
      test('$status ends the session and clears the stored tokens', () async {
        final service = serviceReturning(
          http.Response(jsonEncode({'error': 'invalid refresh token'}), status),
        );

        await expectLater(
          service.refreshToken(),
          throwsA(isA<SessionExpiredException>()),
        );
        expect(await storage.getAccessToken(), isNull);
        expect(await storage.getRefreshToken(), isNull);
      });
    }

    for (final status in [500, 502, 503, 504]) {
      test('$status is temporary and keeps the stored tokens', () async {
        final service = serviceReturning(
          http.Response(jsonEncode({'error': 'unavailable'}), status),
        );

        await expectLater(
          service.refreshToken(),
          throwsA(isA<AuthTemporaryException>()),
        );
        expect(await storage.getAccessToken(), 'old-access');
        expect(await storage.getRefreshToken(), 'old-refresh');
      });
    }

    test('a network failure is temporary and keeps the stored tokens',
        () async {
      final service = AuthService(
        client: MockClient((_) async {
          throw http.ClientException('connection refused');
        }),
      );

      await expectLater(
        service.refreshToken(),
        throwsA(isA<AuthTemporaryException>()),
      );
      expect(await storage.getRefreshToken(), 'old-refresh');
    });

    test('a missing refresh token is a definitive session end', () async {
      FlutterSecureStorage.setMockInitialValues({});

      await expectLater(
        serviceReturning(http.Response('', 200)).refreshToken(),
        throwsA(isA<SessionExpiredException>()),
      );
    });

    test('a successful refresh stores the rotated pair', () async {
      final access = fakeJwt('user-1');
      final service = serviceReturning(http.Response(
        jsonEncode({'access_token': access, 'refresh_token': 'new-refresh'}),
        200,
      ));

      final tokens = await service.refreshToken();

      expect(tokens.userId, 'user-1');
      expect(await storage.getAccessToken(), access);
      expect(await storage.getRefreshToken(), 'new-refresh');
    });

    test('both new exception types are still AuthServiceExceptions', () {
      expect(SessionExpiredException('x'), isA<AuthServiceException>());
      expect(AuthTemporaryException('x'), isA<AuthServiceException>());
    });
  });
}
