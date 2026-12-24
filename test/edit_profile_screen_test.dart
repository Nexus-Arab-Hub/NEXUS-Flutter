import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/screens/edit_profile_screen.dart';
import 'package:nexus/services/auth_service.dart';
import 'package:nexus/services/avatar_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// No SQLite in widget tests: the local profile cache is a no-op.
class NoCacheUsersDao extends UsersDao {
  const NoCacheUsersDao();

  @override
  Future<void> upsertUser(UserRow user) async {}
}

/// Unsigned JWT: TokenStorage only reads the `sub` claim.
String fakeJwt(String userId) {
  String part(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'sub': userId, 'exp': 4102444800})}.sig';
}

/// Fake backend for GET /users/{id} and PATCH /users/.
class FakeBackend {
  final List<Map<String, dynamic>> patches = [];
  final List<String> authCalls = [];

  Map<String, dynamic> user = {
    'id': 'u1',
    'username': 'sara_a',
    'display_name': 'Sara Ahmed',
    'bio': 'Hello there',
    'email': 'sara@uni.edu',
    'birth_date': '2002-05-15T00:00:00Z',
  };

  late final http.Client users = MockClient((request) async {
    if (request.method == 'GET' && request.url.path == '/api/v1/users/u1') {
      return http.Response(jsonEncode(user), 200);
    }
    if (request.method == 'PATCH' && request.url.path == '/api/v1/users/') {
      patches.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response('{}', 200);
    }
    return http.Response('unexpected ${request.method} ${request.url}', 500);
  });

  late final http.Client auth = MockClient((request) async {
    authCalls.add('${request.method} ${request.url.path}');
    return http.Response('{}', 200);
  });

  late final http.Client avatars =
      MockClient((request) async => http.Response('not used', 500));
}

void main() {
  late FakeBackend backend;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': fakeJwt('u1')});
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend();
  });

  tearDown(() => NexusThemeController.instance.value = false);

  // The page background animates forever, so settle with bounded pumps.
  Future<void> settle(WidgetTester tester, [int frames = 20]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Opens Edit Profile from a home route; returns a getter for its result.
  Future<Object? Function()> open(
    WidgetTester tester, {
    Size logicalSize = const Size(390, 844),
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = logicalSize * 2;
    addTearDown(tester.view.reset);
    NexusThemeController.instance.value = dark;

    Object? result = 'not popped';
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => EditProfileScreen(
                    userService: UserService(
                      client: backend.users,
                      usersDao: const NoCacheUsersDao(),
                    ),
                    authService: AuthService(client: backend.auth),
                    avatarService: AvatarService(client: backend.avatars),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);
    return () => result;
  }

  Finder field(String hint) => find.widgetWithText(TextField, hint);

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    for (final size in const [Size(320, 568), Size(412, 915)]) {
      testWidgets(
          '$mode mode, ${size.width.toInt()}x${size.height.toInt()}: '
          'loads the profile with no overflow', (tester) async {
        await open(tester, logicalSize: size, dark: dark);

        // Any RenderFlex overflow would have been reported as an exception.
        expect(tester.takeException(), isNull);
        expect(find.text('Edit Profile'), findsOneWidget);
        expect(find.text('Sara Ahmed'), findsOneWidget);
        expect(find.text('sara_a'), findsOneWidget);
        expect(find.text('Hello there'), findsOneWidget);
        expect(find.text('05/15/2002'), findsOneWidget);
        expect(find.text('11 / 150'), findsOneWidget);
        expect(find.text('Deactivate Account'), findsOneWidget);
        expect(find.byType(NexusBackdrop), findsOneWidget);

        // Text takes the active palette's ink colour, not a fixed one.
        final palette = dark ? NexusPalette.night : NexusPalette.light;
        final title = tester.widget<Text>(find.text('Edit Profile'));
        expect(title.style?.color, palette.ink);
      });
    }
  }

  for (final dark in [false, true]) {
    testWidgets('the chosen birth day can be read (dark: $dark)', (
      tester,
    ) async {
      await open(tester, dark: dark);
      await tester.ensureVisible(find.text('05/15/2002'));
      await settle(tester);
      await tester.tap(find.text('05/15/2002'));
      await settle(tester);
      final day = find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('15'),
      );
      expect(tester.widget<Text>(day).style!.color, Colors.white);
    });
  }

  testWidgets('a photo can be removed: confirmed, sent as the nil id, and '
      'the placeholder returns', (tester) async {
    backend.user['profile_image_id'] = '11111111-2222-3333-4444-555555555555';
    final result = await open(tester);
    expect(find.text('Tap the photo to change or remove it'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.photo_camera_rounded));
    await settle(tester);
    expect(find.text('Choose a new photo'), findsOneWidget);
    await tester.tap(find.text('Remove photo'));
    await settle(tester);

    // Asked first; nothing is sent before the answer.
    expect(find.text('Remove your profile photo?'), findsOneWidget);
    expect(backend.patches, isEmpty);
    await tester.tap(find.text('Remove photo').last);
    await settle(tester, 40);

    expect(backend.patches, [
      {'profile_image_id': '00000000-0000-0000-0000-000000000000'},
    ]);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.text('Tap the photo to change it'), findsOneWidget);

    await tester.pageBack();
    await settle(tester);
    expect(result(), true, reason: 'the Profile page reloads on true');
  });

  testWidgets('without a photo, tapping it opens no remove choice', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Tap the photo to change it'), findsOneWidget);
    expect(find.text('Remove photo'), findsNothing);
  });

  testWidgets('Save sends the same PATCH as before and returns true', (
    tester,
  ) async {
    final result = await open(tester);

    await tester.enterText(field('Your name'), '  Sara A.  ');
    await tester.tap(find.widgetWithText(NexusButton, 'Save'));
    await settle(tester);

    expect(backend.patches, [
      {
        'username': 'sara_a',
        'display_name': 'Sara A.',
        'bio': 'Hello there',
        'birth_date': '2002-05-15T00:00:00.000Z',
      },
    ]);
    expect(result(), true, reason: 'the Profile page reloads on true');
  });

  testWidgets('an empty display name is rejected without a request', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(field('Your name'), '   ');
    await tester.tap(find.widgetWithText(NexusButton, 'Save'));
    await settle(tester, 5);

    expect(find.text('Display name cannot be empty.'), findsOneWidget);
    expect(backend.patches, isEmpty);
  });

  testWidgets('the bio stops at 150 characters', (tester) async {
    await open(tester);

    await tester.enterText(
      field('Tell people a little about yourself'),
      'x' * 200,
    );
    await settle(tester, 2);

    expect(find.text('150 / 150'), findsOneWidget);
    expect(find.text('x' * 150), findsOneWidget);
  });

  testWidgets('Deactivate asks first; Cancel does nothing', (tester) async {
    await open(tester);

    await tester.ensureVisible(find.text('Deactivate Account'));
    await tester.tap(find.text('Deactivate Account'));
    await settle(tester, 10);

    expect(
      find.text('Are you sure you want to deactivate your account? '
          'You can restore it later by logging in again.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(NexusButton, 'Cancel'));
    await settle(tester, 10);

    expect(backend.authCalls, isEmpty);
    expect(find.text('Edit Profile'), findsOneWidget, reason: 'still open');
  });

  testWidgets('leaving with back without changes returns null', (
    tester,
  ) async {
    final result = await open(tester);

    await tester.tap(find.byType(NexusBackButton));
    await settle(tester);

    expect(result(), isNull);
    expect(backend.patches, isEmpty);
  });
}
