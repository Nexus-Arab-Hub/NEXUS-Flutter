import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/notification_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  int cancelAllCalls = 0;

  @override
  Future<void> cancelAll() async => cancelAllCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingPlugin plugin;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access',
      'refresh_token': 'refresh',
    });
    plugin = _RecordingPlugin();
    NotificationService.setInstanceForTesting(
      NotificationService.custom(plugin: plugin),
    );
  });

  group('Account deletion local teardown (F-11)', () {
    test('a confirmed deletion clears notifications and tokens like logout',
        () async {
      final service = AuthService(
        client: MockClient((_) async => http.Response('{}', 200)),
      );

      await service.verifyDeleteOtp(email: 'a@uni.edu', otp: '123456');

      expect(plugin.cancelAllCalls, 1);
      expect(await TokenStorage().getAccessToken(), isNull);
      expect(await TokenStorage().getRefreshToken(), isNull);
    });

    test('logout performs the same teardown', () async {
      await AuthService().logout();

      expect(plugin.cancelAllCalls, 1);
      expect(await TokenStorage().getAccessToken(), isNull);
    });

    test('a rejected OTP tears nothing down', () async {
      final service = AuthService(
        client: MockClient(
          (_) async => http.Response('{"error":"invalid otp"}', 400),
        ),
      );

      await expectLater(
        service.verifyDeleteOtp(email: 'a@uni.edu', otp: '000000'),
        throwsA(isA<AuthServiceException>()),
      );
      expect(plugin.cancelAllCalls, 0);
      expect(await TokenStorage().getAccessToken(), 'access');
    });
  });
}
