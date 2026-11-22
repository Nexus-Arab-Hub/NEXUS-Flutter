import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/screens/delete_account_otp_screen.dart';
import 'package:nexus/screens/otp_screen.dart';
import 'package:nexus/services/auth_service.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

/// A fake auth backend: records requests; answers per [verify] / [login].
class FakeAuth {
  final requests = <({String path, Map<String, dynamic> body})>[];

  /// Next answers to POST /auth/verify-otp (last one repeats).
  List<Future<http.Response> Function()> verify = [() async => ok()];

  /// Answer to POST /auth/login (resend).
  Future<http.Response> Function() login = () async => http.Response('{}', 200);

  static http.Response ok() => http.Response(
        jsonEncode({
          'access_token': jwtFor('user-1'),
          'refresh_token': 'refresh-1',
        }),
        200,
      );

  int get verifyCalls =>
      requests.where((r) => r.path.endsWith('/auth/verify-otp')).length;
  int get loginCalls =>
      requests.where((r) => r.path.endsWith('/auth/login')).length;

  late final AuthService service = AuthService(
    client: MockClient((request) {
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      requests.add((path: request.url.path, body: body));
      if (request.url.path.endsWith('/auth/verify-otp')) {
        final index = verifyCalls - 1;
        final answer = verify[index < verify.length ? index : verify.length - 1];
        return answer();
      }
      return login();
    }),
  );
}

void main() {
  late FakeAuth auth;
  late DateTime now;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    auth = FakeAuth();
    now = DateTime(2026, 11, 13, 10);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: OtpScreen(
        email: 'student@uni.edu',
        authService: auth.service,
        now: () => now,
        appBuilder: (_) => const Scaffold(body: Text('APP HOME')),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 800)); // entry animations
  }

  Finder box(int i) => find.byType(TextField).at(i);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> type(WidgetTester tester, String digits, {int from = 0}) async {
    for (var k = 0; k < digits.length; k++) {
      await tester.enterText(box(from + k), digits[k]);
      await tester.pump();
    }
  }

  String boxes(WidgetTester tester) => [
        for (var i = 0; i < 6; i++)
          tester.widget<TextField>(box(i)).controller!.text,
      ].join();

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  testWidgets('the last digit submits the code once and opens the app',
      (tester) async {
    await open(tester);
    await type(tester, '12345');
    await settle(tester);
    expect(auth.verifyCalls, 0, reason: 'never an incomplete code');

    await type(tester, '6', from: 5);
    await settle(tester);

    expect(auth.verifyCalls, 1);
    expect(auth.requests.single.body,
        {'otp': '123456', 'email': 'student@uni.edu'});
    expect(find.text('APP HOME'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('only the first box requests email OTP autofill on Android',
      (tester) async {
    await open(tester);
    expect(tester.widget<TextField>(box(0)).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(box(0)).autofillHints, ['emailOTPCode']);
    expect(tester.widget<TextField>(box(1)).autofillHints, isNull);
    final input = tester.testTextInput;
    final autofill = input.setClientArgs!['autofill'] as Map<String, dynamic>;
    expect(autofill['hints'], ['emailOTPCode']);
    expect(input.log.map((call) => call.method),
        contains('TextInput.requestAutofill'));

    await tester.tap(box(1));
    await tester.pump();
    input.log.clear();
    await tester.tap(box(0));
    await tester.pump();
    expect(input.log.map((call) => call.method),
        contains('TextInput.requestAutofill'));

    // Android sends a value for the focused field as an editing update.
    input.updateEditingValue(const TextEditingValue(
      text: '012345',
      selection: TextSelection.collapsed(offset: 6),
    ));
    await settle(tester);
    expect(auth.verifyCalls, 1);
    expect(auth.requests.single.body['otp'], '012345');
    await leave(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('iOS requests the native one-time code suggestion',
      (tester) async {
    await open(tester);
    expect(tester.widget<TextField>(box(0)).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(box(0)).autofillHints,
        [AutofillHints.oneTimeCode]);
    await leave(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('paste is offered for a fresh six-digit clip and submits once',
      (tester) async {
    const channel = MethodChannel('nexus/otp_clipboard');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const code = '012345';
    DateTime? copiedAt;
    String? clipboard;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readCode');
      final since = (call.arguments as Map)['since'] as int;
      return copiedAt != null && copiedAt!.millisecondsSinceEpoch >= since
          ? clipboard
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> resume() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    final paste = find.text('Paste code');
    copiedAt = now.subtract(const Duration(seconds: 1));
    clipboard = code;
    await open(tester);
    expect(paste, findsNothing);

    copiedAt = now;
    clipboard = 'text $code';
    await resume();
    expect(paste, findsNothing);

    clipboard = code;
    await resume();
    expect(paste, findsOneWidget);

    clipboard = null;
    await tester.tap(paste);
    await tester.pump();
    expect(auth.verifyCalls, 0);
    expect(paste, findsNothing);

    clipboard = code;
    await resume();
    await tester.tap(paste);
    await settle(tester);
    expect(auth.verifyCalls, 1);
    expect(auth.requests.single.body['otp'], code);
    expect(find.text('APP HOME'), findsOneWidget);
    await leave(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('deactivation with a phone number keeps the SMS hint on Android',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: DeleteAccountOtpScreen(phone: '+15550100001'),
    ));
    await tester.pump(const Duration(milliseconds: 800));
    expect(tester.widget<TextField>(box(0)).autofillHints,
        [AutofillHints.oneTimeCode]);
    await leave(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('a pasted or autofilled code is spread over the boxes and '
      'submitted', (tester) async {
    await open(tester);
    // Autofill (oneTimeCode on the first box) and paste both deliver the
    // whole code into one box.
    await tester.enterText(box(0), '654321');
    await tester.pump();
    expect(boxes(tester), '654321');
    await settle(tester);
    expect(auth.verifyCalls, 1);
    expect(auth.requests.single.body['otp'], '654321');
    await leave(tester);
  });

  testWidgets('a whole code pasted into a later box still fills every box',
      (tester) async {
    auth.verify = [() => Completer<http.Response>().future]; // never answers
    await open(tester);
    await tester.enterText(box(3), '908172');
    await tester.pump();
    expect(boxes(tester), '908172');
    await leave(tester);
  });

  testWidgets('typing over a filled box replaces its digit', (tester) async {
    await open(tester);
    await type(tester, '12');
    await tester.enterText(box(0), '17'); // cursor after the old "1"
    await tester.pump();
    expect(boxes(tester).substring(0, 2), '72');
    expect(auth.verifyCalls, 0);
    await leave(tester);
  });

  testWidgets('while verifying, nothing else is sent and the boxes are '
      'locked', (tester) async {
    final answer = Completer<http.Response>();
    auth.verify = [() => answer.future];
    await open(tester);
    await tester.enterText(box(0), '111111');
    await tester.pump();
    await settle(tester);
    expect(auth.verifyCalls, 1);

    // The Verify button shows progress (its label is replaced by a
    // spinner, and it has no tap handler), and the boxes are inert.
    expect(find.text('Verify code'), findsNothing);
    await tester.enterText(box(5), '2');
    await settle(tester);
    expect(auth.verifyCalls, 1);
    expect(tester.widget<TextField>(box(0)).readOnly, isTrue);
    expect(tester.widget<TextField>(box(0)).enabled, isNot(false),
        reason: 'read-only, not disabled: the keyboard stays up');

    answer.complete(FakeAuth.ok());
    await settle(tester);
    expect(find.text('APP HOME'), findsOneWidget);
    expect(auth.verifyCalls, 1);
    await leave(tester);
  });

  testWidgets('a wrong code: error, no navigation, not re-sent unchanged; '
      'editing a digit submits the corrected code', (tester) async {
    auth.verify = [
      () async => http.Response(
            jsonEncode({'error': 'otp transaction not found'}),
            404,
          ),
      () async => FakeAuth.ok(),
    ];
    await open(tester);
    await tester.enterText(box(0), '123450');
    await tester.pump();
    await settle(tester);

    expect(find.textContaining("That code isn't right"), findsOneWidget);
    expect(find.text('APP HOME'), findsNothing);
    expect(auth.verifyCalls, 1);

    // Same code again (delete and retype the last digit): not re-sent.
    await tester.enterText(box(5), '');
    await tester.pump();
    await tester.enterText(box(5), '0');
    await settle(tester);
    expect(auth.verifyCalls, 1);

    // Corrected code: submitted.
    await tester.enterText(box(5), '');
    await tester.pump();
    await tester.enterText(box(5), '6');
    await settle(tester);
    expect(auth.verifyCalls, 2);
    expect(auth.requests.last.body['otp'], '123456');
    expect(find.text('APP HOME'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a code rejected after its 5-minute lifetime is reported as '
      'expired, with resend offered at once', (tester) async {
    auth.verify = [
      () async => http.Response(
            jsonEncode({'error': 'otp transaction not found'}),
            404,
          ),
    ];
    await open(tester);
    now = now.add(const Duration(minutes: 6));
    await tester.enterText(box(0), '123456');
    await tester.pump();
    await settle(tester);

    expect(find.textContaining('This code has expired'), findsOneWidget);
    expect(find.text('Resend code'), findsOneWidget,
        reason: 'no need to wait for the countdown');
    await leave(tester);
  });

  testWidgets('offline: a connection message, and Verify retries the same '
      'code', (tester) async {
    auth.verify = [
      () async => throw http.ClientException('offline'),
      () async => FakeAuth.ok(),
    ];
    await open(tester);
    await tester.enterText(box(0), '222222');
    await tester.pump();
    await settle(tester);
    expect(find.textContaining("Couldn't reach the server"), findsOneWidget);
    expect(auth.verifyCalls, 1);

    await tester.tap(find.text('Verify code'));
    await settle(tester);
    expect(auth.verifyCalls, 2);
    expect(find.text('APP HOME'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('rate limited: says when to retry and holds further attempts',
      (tester) async {
    auth.verify = [
      () async => http.Response(
            jsonEncode({
              'error': 'too many requests',
              'code': 'rate_limit_exceeded',
              'retry_after': 30,
            }),
            429,
            headers: {'retry-after': '30'},
          ),
    ];
    await open(tester);
    await tester.enterText(box(0), '333333');
    await tester.pump();
    await settle(tester);
    expect(find.textContaining('try again in 30 s'), findsOneWidget);

    await tester.tap(find.text('Verify code'));
    await settle(tester);
    expect(auth.verifyCalls, 1, reason: 'held until the wait is over');

    now = now.add(const Duration(seconds: 31));
    await tester.tap(find.text('Verify code'));
    await settle(tester);
    expect(auth.verifyCalls, 2);
    await leave(tester);
  });

  testWidgets('a server error reads friendly, not raw', (tester) async {
    auth.verify = [
      () async => http.Response(jsonEncode({'error': 'pq: deadlock'}), 500),
    ];
    await open(tester);
    await tester.enterText(box(0), '444444');
    await tester.pump();
    await settle(tester);
    expect(find.textContaining('Something went wrong on our side'),
        findsOneWidget);
    expect(find.textContaining('deadlock'), findsNothing);
    await leave(tester);
  });

  testWidgets('resend: after the countdown, one request, a confirmation, '
      'cleared boxes and a new countdown', (tester) async {
    final sent = Completer<http.Response>();
    auth.login = () => sent.future;
    await open(tester);
    expect(find.text('Resend code'), findsNothing);
    expect(find.textContaining('Resend code in 01:00'), findsOneWidget);

    await type(tester, '12');
    await tester.pump(const Duration(seconds: 61));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Resend code'));
    await tester.pump();
    await tester.tap(find.text('Resend code'), warnIfMissed: false);
    await tester.pump();
    expect(auth.loginCalls, 1, reason: 'no duplicate resend');
    expect(auth.requests.last.body, {'email': 'student@uni.edu'});

    sent.complete(http.Response('{}', 200));
    await settle(tester);
    expect(find.textContaining('A new code was sent'), findsOneWidget);
    expect(boxes(tester), '');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Resend code in'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('resend refused by the server\'s cooldown says so',
      (tester) async {
    auth.login = () async => http.Response(
          jsonEncode({'error': 'otp resend cooldown active'}),
          500,
        );
    await open(tester);
    await tester.pump(const Duration(seconds: 61));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Resend code'));
    await settle(tester);
    expect(find.textContaining('Please wait a little'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('leaving the screen while verifying is safe: no navigation, '
      'no error', (tester) async {
    final answer = Completer<http.Response>();
    auth.verify = [() => answer.future];
    await open(tester);
    await tester.enterText(box(0), '555555');
    await tester.pump();
    await settle(tester);
    expect(auth.verifyCalls, 1);

    await tester.pumpWidget(const MaterialApp(home: Text('ELSEWHERE')));
    answer.complete(FakeAuth.ok());
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('ELSEWHERE'), findsOneWidget);
    expect(find.text('APP HOME'), findsNothing);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });
}
