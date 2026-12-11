import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the app navigator runs no hero pass (it crashed a Back and '
      'locked navigation)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '.',
    );
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 1));
    final navigator = tester.element(find.byType(Navigator).first);
    expect(HeroControllerScope.maybeOf(navigator), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
