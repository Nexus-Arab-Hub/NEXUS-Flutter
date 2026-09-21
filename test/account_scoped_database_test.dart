import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'read') {
          return null;
        }
        return null;
      },
    );
  });

  group('AppDatabase Account Scoping & Preconditions', () {
    test('Accessing database without authenticated user session throws StateError', () async {
      await AppDatabase.instance.close();
      expect(
        () => AppDatabase.instance.database,
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Cannot access chat database without an authenticated user session'),
        )),
      );
    });

    test('AppDatabase.close resets active connection state cleanly', () async {
      await AppDatabase.instance.close();
      // Verifies idempotent clean close without exceptions
      await AppDatabase.instance.close();
    });
  });
}
