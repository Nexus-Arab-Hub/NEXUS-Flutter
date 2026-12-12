import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/members_screen.dart';
import 'package:nexus/services/workspace_service.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// No SQLite in widget tests: the local users table is a no-op.
class NoCacheUsersDao extends UsersDao {
  const NoCacheUsersDao();

  @override
  Future<void> upsertUser(UserRow user) async {}
}

void main() {
  group('WorkspaceMember.matchesSearch', () {
    final gamal = WorkspaceMember(
      id: '1',
      userId: 'u1',
      workspaceId: 'w1',
      role: WorkspaceRole.member,
      name: 'Gamal Asran',
      username: 'gamal_99',
      email: 'g@x.edu',
    );

    test('finds by name or username, any case, with or without @', () {
      expect(gamal.matchesSearch('asran'), isTrue);
      expect(gamal.matchesSearch('GAMAL_9'), isTrue);
      expect(gamal.matchesSearch('@gamal_99'), isTrue);
      expect(gamal.matchesSearch('  _99 '), isTrue);
      expect(gamal.matchesSearch(''), isTrue);
      expect(gamal.matchesSearch('mona'), isFalse);
    });

    test("another member's email is not searchable; your own is", () {
      expect(gamal.matchesSearch('g@x.edu'), isFalse);
      expect(gamal.copyWith(isYou: true).matchesSearch('g@x.edu'), isTrue);
    });
  });

  testWidgets('members load names and usernames in one request, and the '
      'search finds people by username', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final summaryCalls = <Object?>[];
    final profileCalls = <String>[];
    final service = WorkspaceService(
        usersDao: const NoCacheUsersDao(),
        client: MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/workspaces/w1/members')) {
        return http.Response(
            jsonEncode({
              'members': [
                {'user_id': 'me', 'role': 'ADMIN'},
                {'user_id': 'u1', 'role': 'MEMBER'},
                {'user_id': 'u2', 'role': 'MEMBER'},
                {'user_id': 'u3', 'role': 'MEMBER'},
                // The search box shows from 7 members.
                for (var i = 4; i <= 7; i++)
                  {'user_id': 'u$i', 'role': 'MEMBER'},
              ],
              'has_more': false,
            }),
            200);
      }
      if (path.endsWith('/users/summaries')) {
        summaryCalls.add(jsonDecode(r.body));
        return http.Response(
            jsonEncode([
              {'id': 'me', 'username': 'aline', 'display_name': 'Aline'},
              {'id': 'u1', 'username': 'gamal_99', 'display_name': 'Gamal Asran'},
              {'id': 'u2', 'username': 'mona.k', 'display_name': 'Mona'},
              {'id': 'u3', 'username': 'mo_shaban', 'display_name': 'Mo'},
              for (var i = 4; i <= 7; i++)
                {'id': 'u$i', 'username': 'user$i', 'display_name': 'Person $i'},
            ]),
            200);
      }
      if (path.startsWith('/api/v1/users/')) {
        profileCalls.add(path);
        return http.Response(
            jsonEncode({'id': 'me', 'display_name': 'Aline', 'email': 'a@x.edu'}),
            200);
      }
      return http.Response('{}', 404);
    }));

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MembersScreen(
        workspace: WorkspaceModel.fromJson(
            {'id': 'w1', 'name': 'Networks', 'role': 'ADMIN'}),
        service: service,
      ),
    ));
    await settle(tester, 25);

    expect(summaryCalls, hasLength(1), reason: 'one batch for everyone');
    // No per-member profile lookups (at most my own, for my email).
    expect(profileCalls.where((p) => !p.endsWith('/me')), isEmpty);
    expect(find.text('@gamal_99'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration?.hintText,
      'Search by name or username',
    );

    await tester.enterText(find.byType(TextField), '@mo_sh');
    await settle(tester);
    expect(find.text('Mo'), findsOneWidget);
    expect(find.text('Mona'), findsNothing);
    expect(find.text('Gamal Asran'), findsNothing);

    await tester.enterText(find.byType(TextField), 'gamal');
    await settle(tester);
    expect(find.text('Gamal Asran'), findsOneWidget);
    expect(find.text('Mo'), findsNothing);
  });
}
