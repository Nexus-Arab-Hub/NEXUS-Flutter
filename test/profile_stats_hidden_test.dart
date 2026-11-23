import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/screens/profile_screen.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoCacheUsersDao extends UsersDao {
  const NoCacheUsersDao();

  @override
  Future<void> upsertUser(UserRow user) async {}
}

String fakeJwt(String userId) {
  String part(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'sub': userId, 'exp': 4102444800})}.sig';
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': fakeJwt('u1')});
    SharedPreferences.setMockInitialValues({});
    CurrentUserProfileStore.clear();
  });

  testWidgets('the Friends / Followers / Following / Posts row is hidden; '
      'identity and account actions stay', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);

    final client = MockClient((request) async {
      if (request.url.path == '/api/v1/users/u1') {
        return http.Response(
          jsonEncode({
            'id': 'u1',
            'username': 'sara_a',
            'display_name': 'Sara Ahmed',
            'bio': 'Hello there',
            // Even with counts present, the row stays hidden.
            'friends_count': 12,
            'followers_count': 34,
            'following_count': 56,
            'posts_count': 7,
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ProfileScreen(
          userService: UserService(
            client: client,
            usersDao: const NoCacheUsersDao(),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    expect(ProfileScreen.showSocialStats, isFalse);
    for (final label in ['Friends', 'Followers', 'Following', 'Posts']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    for (final count in ['12', '34', '56', '7']) {
      expect(find.text(count), findsNothing, reason: count);
    }

    // Identity and account actions are still there.
    expect(find.text('Sara Ahmed'), findsOneWidget);
    expect(find.text('@sara_a'), findsOneWidget);
    expect(find.text('Hello there'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Privacy & Visibility'), findsOneWidget);
    expect(find.text('Log Out'), findsOneWidget);

    // No leftover gap: the settings start one 22px gap below the header's
    // Edit profile button (the stats card and its 18px gap are gone).
    final editBottom = tester.getBottomLeft(find.byType(NexusButton)).dy;
    final settingsTop = tester.getTopLeft(find.byType(NexusDarkModeRow)).dy;
    expect(settingsTop - editBottom, moreOrLessEquals(22, epsilon: 0.5));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
