import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/message_preview_preference.dart';
import 'package:nexus/services/push_notification_service.dart';
import 'package:nexus/widgets/message_previews_row.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake gateway: records every PUT body and answers with [status] (or
/// waits on [gate] first, to hold a request in flight).
class FakeGateway {
  final List<Map<String, dynamic>> puts = [];
  int status = 204;
  Completer<void>? gate;

  late final http.Client client = MockClient((request) async {
    // The answer is fixed when the request arrives, as on a real server.
    final answer = status;
    if (request.method == 'PUT') {
      puts.add(jsonDecode(request.body) as Map<String, dynamic>);
      final wait = gate;
      if (wait != null) await wait.future;
    }
    return http.Response('', answer);
  });

  Map<String, dynamic> get last => puts.last;
}

void main() {
  late FakeGateway gateway;
  late String? account;
  late PushNotificationService push;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': 'token'});
    PushNotificationService.messagePreviewsSupported = true;
    gateway = FakeGateway();
    account = 'alice';
    push = PushNotificationService.forTesting(
      client: gateway.client,
      accountId: () async => account,
    )..debugActivate('fid-1');
  });

  tearDown(() {
    PushNotificationService.messagePreviewsSupported = false;
  });

  test('no saved choice: shown on, and registration omits the field',
      () async {
    expect(await push.loadMessagePreviews(), isTrue);
    await push.debugFidReceived('fid-1');
    expect(gateway.last['firebase_installation_id'], 'fid-1');
    expect(gateway.last.containsKey('show_message_previews'), isFalse);
  });

  test('an opt-out is sent explicitly, saved after 204, and reapplied on '
      'FID rotation and re-registration', () async {
    expect(await push.setMessagePreviews(false), isTrue);
    expect(gateway.last['show_message_previews'], isFalse);
    expect(await push.loadMessagePreviews(), isFalse);

    await push.debugFidReceived('fid-2'); // rotation
    expect(gateway.last['firebase_installation_id'], 'fid-2');
    expect(gateway.last['show_message_previews'], isFalse);

    // "Restart": a new service instance reads the same saved choice.
    final restarted = PushNotificationService.forTesting(
      client: gateway.client,
      accountId: () async => account,
    )..debugActivate('fid-2');
    expect(await restarted.loadMessagePreviews(), isFalse);
    await restarted.debugFidReceived('fid-2');
    expect(gateway.last['show_message_previews'], isFalse);
  });

  test('a failed opt-out keeps the old choice; a retry sends false',
      () async {
    gateway.status = 502;
    expect(await push.setMessagePreviews(false), isFalse);
    expect(await push.loadMessagePreviews(), isTrue, reason: 'unchanged');
    expect(await MessagePreviewPreference.savedFor('alice'), isNull);

    gateway.status = 204;
    expect(await push.setMessagePreviews(false), isTrue);
    expect(gateway.last['show_message_previews'], isFalse);
    expect(await push.loadMessagePreviews(), isFalse);
  });

  test('a registration queued behind a toggle sends the newer choice',
      () async {
    gateway.gate = Completer<void>();
    final toggle = push.setMessagePreviews(false);
    await pumpEventQueue();
    final refresh = push.debugFidReceived('fid-1'); // automatic, queued
    await pumpEventQueue();
    expect(gateway.puts, hasLength(1), reason: 'writes are serialized');

    gateway.gate!.complete();
    gateway.gate = null;
    expect(await toggle, isTrue);
    await refresh;
    expect(gateway.puts, hasLength(2));
    expect(gateway.puts[1]['show_message_previews'], isFalse,
        reason: 'the refresh does not overwrite the opt-out');
  });

  test('a registration queued behind a FAILED toggle does not send it',
      () async {
    await push.setMessagePreviews(true); // confirmed on
    gateway.status = 502;
    gateway.gate = Completer<void>();
    final toggle = push.setMessagePreviews(false);
    await pumpEventQueue();
    final refresh = push.debugFidReceived('fid-1');
    await pumpEventQueue();
    gateway.status = 204;
    gateway.gate!.complete();
    gateway.gate = null;
    expect(await toggle, isFalse);
    await refresh;
    expect(gateway.last['show_message_previews'], isTrue,
        reason: 'the last confirmed choice, not the failed one');
  });

  test('each account on the phone keeps its own choice', () async {
    await push.setMessagePreviews(false); // alice opts out

    account = 'bob';
    expect(await push.loadMessagePreviews(), isTrue, reason: 'default');
    await push.debugFidReceived('fid-1');
    expect(gateway.last.containsKey('show_message_previews'), isFalse,
        reason: "bob never chose: the server's default applies");

    account = 'alice';
    expect(await push.loadMessagePreviews(), isFalse);
  });

  test('an account switch mid-request does not save the old choice',
      () async {
    gateway.gate = Completer<void>();
    final toggle = push.setMessagePreviews(false);
    await pumpEventQueue();
    account = 'bob';
    gateway.gate!.complete();
    expect(await toggle, isFalse);
    expect(await MessagePreviewPreference.savedFor('alice'), isNull);
    expect(await MessagePreviewPreference.savedFor('bob'), isNull);
  });

  test('older gateways: with the flag off the field is never sent',
      () async {
    await MessagePreviewPreference.save('alice', false);
    PushNotificationService.messagePreviewsSupported = false;
    await push.debugFidReceived('fid-1');
    expect(gateway.last.containsKey('show_message_previews'), isFalse);
    expect(await push.setMessagePreviews(true), isFalse);
  });

  group('AuthenticatedClient.sameAccount', () {
    String jwt(String sub) {
      String part(Map<String, Object> m) =>
          base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
      return 'Bearer ${part({'alg': 'none'})}.'
          '${part({'sub': sub, 'exp': 9999999999})}.sig';
    }

    test('a refreshed token of another account is not replayed', () {
      expect(AuthenticatedClient.sameAccount(jwt('a'), jwt('a')), isTrue);
      expect(AuthenticatedClient.sameAccount(jwt('a'), jwt('b')), isFalse);
      expect(AuthenticatedClient.sameAccount('Bearer x', jwt('b')), isTrue,
          reason: 'unreadable tokens keep the old behaviour');
    });
  });

  group('MessagePreviewsRow', () {
    Future<void> pumpRow(
      WidgetTester tester,
      MessagePreviewsController controller,
    ) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: MessagePreviewsRow(controller: controller)),
      ));
      await tester.pump();
    }

    bool switchValue(WidgetTester tester) => tester
        .widget<NexusSwitch>(
            find.byKey(const ValueKey('message-previews-switch')))
        .value;

    testWidgets('on by default, with the helper text', (tester) async {
      await pumpRow(tester, _FakeController());
      expect(switchValue(tester), isTrue);
      expect(
        find.textContaining('may appear on your lock screen'),
        findsOneWidget,
      );
    });

    testWidgets('a failed opt-out stays on and offers Retry; Retry sends '
        'false and the switch turns off', (tester) async {
      final fake = _FakeController()..succeed = false;
      await pumpRow(tester, fake);

      await tester.tap(find.byKey(const ValueKey('message-previews-switch')));
      await tester.pump();
      await tester.pump();
      expect(switchValue(tester), isTrue, reason: 'not confirmed');
      expect(find.byKey(const ValueKey('message-previews-retry')),
          findsOneWidget);

      fake.succeed = true;
      await tester.tap(find.byKey(const ValueKey('message-previews-retry')));
      await tester.pump();
      await tester.pump();
      expect(fake.sent, [false, false]);
      expect(switchValue(tester), isFalse);
      expect(find.byKey(const ValueKey('message-previews-retry')),
          findsNothing);
    });

    testWidgets('a saved opt-out shows off', (tester) async {
      await pumpRow(tester, _FakeController()..saved = false);
      expect(switchValue(tester), isFalse);
    });
  });
}

class _FakeController implements MessagePreviewsController {
  bool saved = true;
  bool succeed = true;
  final List<bool> sent = [];

  @override
  Future<bool> loadMessagePreviews() async => saved;

  @override
  Future<bool> setMessagePreviews(bool value) async {
    sent.add(value);
    if (succeed) saved = value;
    return succeed;
  }
}
