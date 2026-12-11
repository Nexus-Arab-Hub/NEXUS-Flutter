import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/screens/auth_gate.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

String jwtExpiringAt(DateTime expiry) {
  String part(Map<String, dynamic> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({
        'sub': 'user-1',
        'exp': expiry.millisecondsSinceEpoch ~/ 1000,
      })}.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final expired = jwtExpiringAt(DateTime(2020));
  final valid = jwtExpiringAt(DateTime.now().add(const Duration(hours: 1)));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpGate(
    WidgetTester tester, {
    required Map<String, String> stored,
    required AuthSession session,
  }) async {
    FlutterSecureStorage.setMockInitialValues(stored);
    await tester.pumpWidget(MaterialApp(
      home: AuthGate(
        authSession: session,
        appBuilder: (_) => const Text('APP'),
        loginBuilder: (_) => const Text('LOGIN'),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('valid session leaves splash without a minimum delay', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'access_token': valid});
    await tester.pumpWidget(MaterialApp(home: AuthGate(
      authSession: AuthSession(() async {}),
      appBuilder: (_) => const Text('READY'),
    )));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('READY'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [false, true]) {
    testWidgets('splash fills the screen in ${dark ? 'dark' : 'light'} mode',
        (tester) async {
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      NexusThemeController.instance.value = dark;
      addTearDown(() => NexusThemeController.instance.value = false);
      FlutterSecureStorage.setMockInitialValues({
        'access_token': expired,
        'refresh_token': 'r',
      });
      await tester.pumpWidget(MaterialApp(
        home: AuthGate(
          authSession: AuthSession(() => Completer<void>().future),
          appBuilder: (_) => const Text('APP'),
        ),
      ));
      await tester.pump(const Duration(seconds: 2));

      final ground =
          (dark ? NexusPalette.night : NexusPalette.light).ground;
      final background = find.descendant(
        of: find.byType(NexusBackdrop),
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == ground,
        ),
      );
      expect(
        tester.getRect(background.first),
        const Rect.fromLTWH(0, 0, 412, 915),
      );
      // Centred, not stuck to one side.
      expect(tester.getCenter(find.byType(Image)).dx, closeTo(206, 1));

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  group('AuthGate launch routing (F-4)', () {
    testWidgets('no access token goes to login', (tester) async {
      var refreshes = 0;
      await pumpGate(
        tester,
        stored: const {},
        session: AuthSession(() async => refreshes++),
      );
      expect(find.text('LOGIN'), findsOneWidget);
      expect(refreshes, 0);
    });

    testWidgets('valid access token goes straight to the app', (tester) async {
      var refreshes = 0;
      await pumpGate(
        tester,
        stored: {'access_token': valid, 'refresh_token': 'r'},
        session: AuthSession(() async => refreshes++),
      );
      expect(find.text('APP'), findsOneWidget);
      expect(refreshes, 0);
    });

    testWidgets('expired token + successful refresh goes to the app',
        (tester) async {
      await pumpGate(
        tester,
        stored: {'access_token': expired, 'refresh_token': 'r'},
        session: AuthSession(() async {}),
      );
      expect(find.text('APP'), findsOneWidget);
    });

    testWidgets('expired token + offline refresh still enters the app',
        (tester) async {
      await pumpGate(
        tester,
        stored: {'access_token': expired, 'refresh_token': 'r'},
        session: AuthSession(() async {
          throw AuthTemporaryException('Could not connect to the server.');
        }),
      );
      expect(find.text('APP'), findsOneWidget);
      expect(find.text('LOGIN'), findsNothing);
    });

    testWidgets('a refresh that never answers opens the app after a few '
        'seconds instead of hanging on the logo', (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'access_token': expired,
        'refresh_token': 'r',
      });
      final hanging = Completer<void>();
      await tester.pumpWidget(MaterialApp(
        home: AuthGate(
          authSession: AuthSession(() => hanging.future),
          appBuilder: (_) => const Text('APP'),
          loginBuilder: (_) => const Text('LOGIN'),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('APP'), findsNothing, reason: 'still waiting briefly');
      await tester.pump(AuthGate.refreshWaitOnLaunch);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('APP'), findsOneWidget);
      hanging.complete();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('expired token + rejected refresh token goes to login',
        (tester) async {
      await pumpGate(
        tester,
        stored: {'access_token': expired, 'refresh_token': 'r'},
        session: AuthSession(() async {
          throw SessionExpiredException('refresh token revoked');
        }),
      );
      expect(find.text('LOGIN'), findsOneWidget);
      expect(find.text('APP'), findsNothing);
    });
  });
}
