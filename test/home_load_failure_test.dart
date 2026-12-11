import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoopUsersDao extends Fake implements UsersDao {
  @override
  Future<void> upsertUser(UserRow user) async {}
}

class ScriptedHomeService implements HomeService {
  final List<Object> results = [];
  @override
  Future<HomeData> fetchHomeData() async {
    final next = results.removeAt(0);
    if (next is HomeData) return next;
    throw next;
  }
}

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

final _data = HomeData(
  userName: 'Sara',
  avatarUrl: '',
  hasUnreadNotifications: false,
  upcomingDeadlines: const [],
  announcements: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // First: it needs the real storage channel, which setMockInitialValues
  // replaces for the rest of the file.
  test('the single-use refresh token is saved before the access token',
      () async {
    final written = <String>[];
    const channel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'write') {
        written.add((call.arguments as Map)['key'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await TokenStorage().saveTokens(accessToken: 'a', refreshToken: 'r');
    expect(written, ['refresh_token', 'access_token']);
  });

  group('Home', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('u1')});
      SharedPreferences.setMockInitialValues({});
      CurrentUserProfileStore.clear();
    });

    test('a failed workspace list is an error, not an empty Home', () async {
      final client = MockClient((request) async =>
          request.url.path.endsWith('/workspaces')
              ? http.Response('{}', 500)
              : http.Response(jsonEncode({'id': 'u1'}), 200));
      await expectLater(
        ApiHomeService(
          userService: UserService(client: client, usersDao: NoopUsersDao()),
          workspaceService: WorkspaceService(client: client),
        ).fetchHomeData(),
        throwsA(isA<HomeServiceException>()),
      );
    });

    Future<void> pump(WidgetTester tester, HomeService service) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            service: service,
            workspaceService: WorkspaceService(
              client: MockClient((_) async => http.Response('{}', 404)),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a first load failure offers Retry, which recovers',
        (tester) async {
      final service = ScriptedHomeService()
        ..results.addAll([HomeServiceException('No connection.'), _data]);
      await pump(tester, service);
      expect(find.text('No connection.'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Hello, Sara'), findsOneWidget);
    });

    testWidgets('a failed pull-to-refresh keeps the data and says so',
        (tester) async {
      final service = ScriptedHomeService()
        ..results.addAll([_data, HomeServiceException('No connection.')]);
      await pump(tester, service);
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1200,
      );
      await tester.pumpAndSettle();
      expect(find.text('Hello, Sara'), findsOneWidget);
      expect(find.text('No connection.'), findsOneWidget);
    });
  });
}
