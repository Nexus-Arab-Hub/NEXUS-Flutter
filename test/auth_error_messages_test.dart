import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/screens/otp_screen.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/utils/user_messages.dart';

/// Sign-in, code, delete and restore errors are worded in the app's
/// language; the server's text and "Request failed (404)" are never shown.
void main() {
  final ar = lookupAppLocalizations(const Locale('ar'));
  final en = lookupAppLocalizations(const Locale('en'));

  AuthService answering(int status, [String body = '']) => AuthService(
    client: MockClient((_) async => http.Response(body, status)),
  );

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('every known failure has its own sentence, in both languages', () {
    String error(String text) => jsonEncode({'error': text});
    final cases = <(int, String, String Function(AppLocalizations))>[
      (404, '', (l) => l.somethingWentWrongTryAgain),
      (404, error('otp transaction not found'), (l) => l.errorWrongCode),
      (400, error('invalid otp'), (l) => l.errorWrongCode),
      (400, error('otp expired'), (l) => l.thisCodeHasExpiredRequestA),
      (
        429,
        error('otp max attempts exceeded'),
        (l) => l.tooManyIncorrectAttemptsRequestA,
      ),
      (429, error('too many requests'), (l) => l.tooManyAttemptsPleaseWaitA),
      (404, error('user not found'), (l) => l.errorAccountNotFound),
      (
        403,
        error(
          'user soft deleted, if you want to login please restore your '
          'account.',
        ),
        (l) => l.errorAccountDeleted,
      ),
      (400, error('invalid email: a@b'), (l) => l.errorInvalidEmailOrPhone),
      (500, error('pq: deadlock'), (l) => l.otpServerError),
      (502, '<html>', (l) => l.otpServerError),
    ];
    for (final (status, body, expected) in cases) {
      for (final l in [ar, en]) {
        final text = body.startsWith('{')
            ? (jsonDecode(body) as Map)['error'] as String
            : 'Request failed ($status)';
        final shown = authErrorMessage(
          AuthServiceException(text, statusCode: status),
          l,
        );
        expect(shown, expected(l), reason: '$status $body');
        if (l == ar) expect(shown, isNot(matches('[A-Za-z]')));
      }
    }
  });

  test('a refused profile or privacy change says what to fix, in the '
      "app's language", () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'token'});
    AppLocaleController.locale.value = const Locale('ar');
    addTearDown(() => AppLocaleController.locale.value = null);

    // The server's own texts (user-service validation.go / errors.go).
    final cases = <(int, String, String Function(AppLocalizations))>[
      (409, 'user already exists', (l) => l.errorUsernameTaken),
      (
        400,
        'username can only contain english letters, numbers, and underscores.',
        (l) => l.errorUsernameCharacters,
      ),
      (
        400,
        'username cannot exceed 50 characters (got 60)',
        (l) => l.errorUsernameTooLong,
      ),
      (
        400,
        'display name cannot exceed 50 characters (got 60)',
        (l) => l.errorDisplayNameTooLong,
      ),
      (
        400,
        'bio cannot exceed 250 characters (got 300)',
        (l) => l.errorBioTooLong,
      ),
      (
        400,
        'birth date cannot be in the future',
        (l) => l.errorBirthDateFuture,
      ),
      (
        400,
        'invalid last seen visibility: x',
        (l) => l.somethingWentWrongTryAgain,
      ),
      (400, 'invalid JSON payload', (l) => l.somethingWentWrongTryAgain),
      (401, 'unauthorized access', (l) => l.errorSessionExpired),
      (500, 'internal server error', (l) => l.errorServer),
    ];
    for (final (status, text, expected) in cases) {
      expect(profileErrorMessage(status, text, en), expected(en));
      final users = UserService(
        client: MockClient(
          (_) async => http.Response(jsonEncode({'error': text}), status),
        ),
      );
      await expectLater(
        users.updateCurrentUser(username: 'x'),
        throwsA(
          isA<UserServiceException>()
              .having((e) => e.message, 'message', expected(ar))
              .having((e) => e.message, 'no English', isNot(matches('[A-Za-z]'))),
        ),
        reason: text,
      );
    }
  });

  test('restore and delete keep the status and tell "no connection" apart',
      () async {
    Future<AuthServiceException> failure(Future<void> request) async {
      try {
        await request;
      } on AuthServiceException catch (e) {
        return e;
      }
      fail('expected a failure');
    }

    final offline = AuthService(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    for (final call in <Future<void> Function(AuthService)>[
      (s) => s.restoreAccount(email: 'a@b.co'),
      (s) => s.verifyRestoreOtp(email: 'a@b.co', otp: '123456'),
      (s) => s.verifyDeleteOtp(email: 'a@b.co', otp: '123456'),
    ]) {
      final refused = await failure(call(answering(503)));
      expect(refused.statusCode, 503);
      expect(authErrorMessage(refused, ar), ar.otpServerError);

      final unreachable = await failure(call(offline));
      expect(authErrorMessage(unreachable, ar), ar.errorNetwork);
    }
  });

  testWidgets('the code screen in Arabic shows no English error', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OtpScreen(email: 'a@b.co', authService: answering(404)),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, '123456');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(ar.somethingWentWrongTryAgain), findsOneWidget);
    expect(find.textContaining('Request failed'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
