// Shots of the launch splash (logo screen) in English and Arabic.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/screens/auth_gate.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harness.dart';

String _expiredJwt() {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': 'me', 'exp': 1000})}.s';
}

void main() {
  setUpAll(loadUxFonts);
  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('splash_${locale.languageCode}', (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        'access_token': _expiredJwt(),
        'refresh_token': 'r',
      });
      phone(t);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => '.',
      );
      // A refresh that never answers keeps the splash up.
      final session = AuthSession(() => Completer<void>().future);
      await t.pumpWidget(app(
        AuthGate(
          authSession: session,
          appBuilder: (_) => const Scaffold(body: Text('APP')),
          loginBuilder: (_) => const Scaffold(body: Text('LOGIN')),
        ),
        locale: locale,
      ));
      await settle(t, 15);
      await snap(t, 'after_splash_${locale.languageCode}');
      // ...but only for a few seconds: then the app opens anyway.
      for (var i = 0; i < 50 && find.text('APP').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('APP'), findsOneWidget);
    });
  }
}
