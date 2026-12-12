import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/workspace_overview_screen.dart';
import 'package:nexus/services/app_data_events.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/notifications_seen.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoopUsersDao extends Fake implements UsersDao {
  @override
  Future<void> upsertUser(UserRow user) async {}
}

String jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('u1')});
    SharedPreferences.setMockInitialValues({});
    NotificationsSeen.seenAt.value = null;
  });

  ApiHomeService homeOver(
    Future<http.Response> Function(String path) answer,
  ) {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/users/u1')) {
        return http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200);
      }
      if (path.endsWith('/role')) {
        return http.Response(jsonEncode({'role': 'MEMBER'}), 200);
      }
      return answer(path);
    });
    return ApiHomeService(
      userService: UserService(client: client, usersDao: NoopUsersDao()),
      workspaceService: WorkspaceService(client: client),
    );
  }

  group('Home', () {
    test('a workspace whose tasks failed marks the deadlines incomplete',
        () async {
      final data = await homeOver((path) async {
        if (path.endsWith('/workspaces')) {
          return http.Response(
            jsonEncode({
              'workspaces': [
                {'id': 'w1', 'name': 'A'},
                {'id': 'w2', 'name': 'B'},
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/w1/tasks')) return http.Response('{"error":"x"}', 500);
        if (path.endsWith('/w2/tasks')) return http.Response('{"tasks":[]}', 200);
        if (path.endsWith('/announcements')) {
          return http.Response('{"announcements":[]}', 200);
        }
        return http.Response('{}', 404);
      }).fetchHomeData();
      expect(data.deadlinesIncomplete, isTrue);
      expect(data.upcomingDeadlines, isEmpty);
    });

    test('all tasks loaded: not incomplete', () async {
      final data = await homeOver((path) async {
        if (path.endsWith('/workspaces')) {
          return http.Response(
            jsonEncode({'workspaces': [{'id': 'w1', 'name': 'A'}]}),
            200,
          );
        }
        if (path.endsWith('/tasks')) return http.Response('{"tasks":[]}', 200);
        if (path.endsWith('/announcements')) {
          return http.Response('{"announcements":[]}', 200);
        }
        return http.Response('{}', 404);
      }).fetchHomeData();
      expect(data.deadlinesIncomplete, isFalse);
    });

    test('an announcement with no date is listed last, with no "ago"',
        () async {
      final data = await homeOver((path) async {
        if (path.endsWith('/workspaces')) {
          return http.Response(
            jsonEncode({'workspaces': [{'id': 'w1', 'name': 'A'}]}),
            200,
          );
        }
        if (path.endsWith('/tasks')) return http.Response('{"tasks":[]}', 200);
        if (path.endsWith('/announcements')) {
          return http.Response(
            jsonEncode({
              'announcements': [
                {'id': 'a-undated', 'title': 'No date', 'content': ''},
                {
                  'id': 'a-old',
                  'title': 'Old',
                  'content': '',
                  'created_at': '2026-11-01T10:00:00Z',
                },
                {
                  'id': 'a-new',
                  'title': 'New',
                  'content': '',
                  'created_at': '2026-12-01T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }).fetchHomeData();
      expect(data.announcements.map((a) => a.id), ['a-new', 'a-old', 'a-undated']);
      expect(data.announcements.last.postedAgoLabel, isEmpty);
      expect(data.announcements.first.postedAgoLabel, isNotEmpty);
    });
  });

  group('notifications dot', () {
    Announcement posted(DateTime at, {bool known = true}) => Announcement(
          category: 'A',
          title: 't',
          body: '',
          postedAt: at,
          postedAtKnown: known,
        );

    test('a first run counts everything so far as seen', () async {
      final now = DateTime.utc(2026, 12, 12, 10);
      final seen = await NotificationsSeen.load(clock: () => now);
      expect(seen, now);
      expect(
        NotificationsSeen.hasNew([posted(now.subtract(const Duration(days: 1)))], seen),
        isFalse,
      );
    });

    test('an announcement after the last visit shows the dot until the page '
        'is opened', () async {
      final visit = DateTime.utc(2026, 12, 12, 10);
      await NotificationsSeen.load(clock: () => visit);
      final later = posted(visit.add(const Duration(hours: 1)));
      expect(NotificationsSeen.hasNew([later], NotificationsSeen.seenAt.value), isTrue);
      // Undated announcements never light it.
      expect(
        NotificationsSeen.hasNew(
          [posted(visit.add(const Duration(hours: 1)), known: false)],
          NotificationsSeen.seenAt.value,
        ),
        isFalse,
      );

      await NotificationsSeen.markSeen(visit.add(const Duration(hours: 2)));
      expect(NotificationsSeen.hasNew([later], NotificationsSeen.seenAt.value), isFalse);

      // Kept across restarts.
      NotificationsSeen.seenAt.value = null;
      final reloaded = await NotificationsSeen.load(clock: () => visit);
      expect(reloaded, visit.add(const Duration(hours: 2)));
    });
  });

  group('members', () {
    test('listAllMembers reads every page when the server pages', () async {
      final pages = <String>[];
      final service = WorkspaceService(
        client: MockClient((request) async {
          final page = request.url.queryParameters['page']!;
          pages.add(page);
          return http.Response(
            jsonEncode({
              'members': [
                for (var i = 0; i < (page == '1' ? 100 : 30); i++)
                  {'id': 'm$page-$i', 'user_id': 'u$page-$i', 'role': 'MEMBER'},
              ],
              'has_more': page == '1',
            }),
            200,
          );
        }),
      );
      final all = await service.listAllMembers('w1');
      expect(all, hasLength(130));
      expect(pages, ['1', '2']);
    });

    test('a server that ignores paging is read once, not looped', () async {
      var calls = 0;
      final service = WorkspaceService(
        client: MockClient((request) async {
          calls++;
          return http.Response(
            jsonEncode({
              'members': [
                for (var i = 0; i < 150; i++)
                  {'id': 'm$i', 'user_id': 'u$i', 'role': 'MEMBER'},
              ],
            }),
            200,
          );
        }),
      );
      expect(await service.listAllMembers('w1'), hasLength(150));
      expect(calls, 1);
    });
  });

  group('overview', () {
    testWidgets('removed from the workspace: the page closes, says so, and '
        'the lists are told', (tester) async {
      final events = <AppDataChange>[];
      final sub = AppDataEvents.changes.listen(events.add);
      addTearDown(sub.cancel);

      final service = WorkspaceService(
        client: MockClient((request) async =>
            http.Response('{"error":"permission denied"}', 403)),
      );
      WorkspaceOverviewResult? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await Navigator.push<WorkspaceOverviewResult>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WorkspaceOverviewScreen(
                        workspace: WorkspaceModel.fromJson(
                          {'id': 'w1', 'name': 'Networks'},
                        ),
                        service: service,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byType(WorkspaceOverviewScreen), findsNothing);
      expect(result?.left, isTrue);
      expect(find.text('You’re no longer in this workspace.'), findsOneWidget);
      expect(events, contains(AppDataChange.workspaces));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
