import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/navigation/workspace_requests.dart';
import 'package:nexus/screens/announcements_screen.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FixedHomeService implements HomeService {
  FixedHomeService(this.data);
  HomeData data;
  int calls = 0;

  @override
  Future<HomeData> fetchHomeData() async {
    calls++;
    return data;
  }
}

final networks = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'});

// Home's clock is Sunday 22 Nov 2026, 09:00; due later the same day is
// "this week".
DeadlineItem deadline(String id, {DateTime? due}) => DeadlineItem(
      id: id,
      title: 'Task $id',
      dueDate: due ?? DateTime(2026, 11, 22, 18),
      workspaceId: 'w1',
      workspaceName: 'Networks',
      workspace: networks,
    );

Announcement announcement(String id, {bool withWorkspace = true}) =>
    Announcement(
      category: 'Networks',
      title: 'Notice $id',
      body: 'Body of $id',
      postedAt: DateTime(2026, 11, 20),
      id: withWorkspace ? id : '',
      workspaceId: withWorkspace ? 'w1' : '',
      workspace: withWorkspace ? networks : null,
    );

HomeData homeData({
  List<DeadlineItem> deadlines = const [],
  List<Announcement> announcements = const [],
  List<WorkspaceModel> workspaces = const [],
}) =>
    HomeData(
      userName: 'Sara',
      avatarUrl: '',
      hasUnreadNotifications: false,
      upcomingDeadlines: deadlines,
      announcements: announcements,
      workspaces: workspaces,
    );

void main() {
  late List<String> requests;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
    CurrentUserProfileStore.clear();
    requests = [];
  });

  WorkspaceService workspaceService({
    Future<http.Response> Function(http.Request)? onRole,
  }) =>
      WorkspaceService(
        client: MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path.endsWith('/role') && onRole != null) {
            return onRole(request);
          }
          return http.Response('{}', 404);
        }),
      );

  Future<void> pumpHome(
    WidgetTester tester,
    HomeData data, {
    WorkspaceService? workspace,
    ValueChanged<WorkspaceAddRequest>? onAddWorkspace,
  }) async {
    // Tall enough to show every section without scrolling.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        service: FixedHomeService(data),
        workspaceService: workspace ?? workspaceService(),
        clock: () => DateTime(2026, 11, 22, 9),
        onAddWorkspace: onAddWorkspace,
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Home opens the private assistant', (tester) async {
    await pumpHome(tester, homeData());
    await tester.tap(find.byIcon(Icons.auto_awesome_rounded).first);
    await settle(tester);
    expect(find.text('How can I help?'), findsOneWidget);
  });

  testWidgets('deadlines and announcements each have one place; no dead '
      'links', (tester) async {
    await pumpHome(
      tester,
      homeData(
        deadlines: [deadline('t1'), deadline('t2')],
        announcements: [announcement('a1'), announcement('a2')],
      ),
    );

    expect(find.text('Upcoming deadlines'), findsOneWidget,
        reason: 'one deadlines section, no separate counter tile');
    expect(find.text('New announcements'), findsNothing,
        reason: 'no separate announcements counter tile');
    expect(find.text('Announcements'), findsOneWidget);
    expect(find.text('View all'), findsNothing, reason: 'it did nothing');
    expect(find.text('Open'), findsNothing, reason: 'it did nothing');
    // The summary is part of the deadlines section ("due soon" = the next
    // 7 days, the same rule as Notifications; overdue is counted apart).
    expect(find.textContaining('deadlines due soon'), findsOneWidget);
    // Deadline cards keep their existing key and tap target.
    expect(find.byKey(const ValueKey('deadline-w1-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('deadline-w1-t2')), findsOneWidget);
  });

  testWidgets('a new account with nothing yet gets one next step: '
      'join or create a workspace', (tester) async {
    final asked = <WorkspaceAddRequest>[];
    await pumpHome(tester, homeData(), onAddWorkspace: asked.add);
    expect(find.byKey(const ValueKey('home-get-started')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-join-workspace')));
    expect(asked, [WorkspaceAddRequest.join]);
    expect(find.text('You’re all caught up'), findsNothing);
  });

  testWidgets('no deadlines: one "caught up" message, not two',
      (tester) async {
    await pumpHome(
      tester,
      homeData(workspaces: [
        WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'}),
      ]),
    );
    expect(find.byKey(const ValueKey('home-get-started')), findsNothing);
    expect(find.text('You’re all caught up'), findsOneWidget);
    expect(find.textContaining('No upcoming deadlines'), findsNothing);
  });

  testWidgets('tapping an announcement opens its workspace announcements, '
      'focused on it, with the viewer\'s role', (tester) async {
    await pumpHome(
      tester,
      homeData(announcements: [announcement('a1')]),
      workspace: workspaceService(
        onRole: (_) async => http.Response(jsonEncode({'role': 'ADMIN'}), 200),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('announcement-w1-a1')));
    await settle(tester);

    expect(requests, contains('GET /api/v1/workspaces/w1/role'));
    final screen =
        tester.widget<AnnouncementsScreen>(find.byType(AnnouncementsScreen));
    expect(screen.workspaceId, 'w1');
    expect(screen.workspaceTitle, 'Networks');
    expect(screen.role, WorkspaceRole.admin);
    expect(screen.focusAnnouncementId, 'a1');
  });

  testWidgets('if the role cannot be loaded, Home says so and stays',
      (tester) async {
    await pumpHome(
      tester,
      homeData(announcements: [announcement('a1')]),
      workspace: workspaceService(
        onRole: (_) async => throw http.ClientException('offline'),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('announcement-w1-a1')));
    await settle(tester);

    expect(find.byType(AnnouncementsScreen), findsNothing);
    expect(
      find.text('Couldn’t reach the server. Check your connection and try again.'),
      findsOneWidget,
    );
  });

  testWidgets('an announcement without a workspace is a static summary',
      (tester) async {
    await pumpHome(
      tester,
      homeData(announcements: [announcement('x', withWorkspace: false)]),
    );

    expect(find.text('Notice x'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('Notice x'), matching: find.byType(InkWell)),
      findsNothing,
      reason: 'nothing to tap',
    );
    await tester.tap(find.text('Notice x'), warnIfMissed: false);
    await settle(tester);
    expect(requests.where((r) => r.endsWith('/role')), isEmpty,
        reason: 'no attempt to open it');
    expect(find.byType(AnnouncementsScreen), findsNothing);
  });

  testWidgets('more than three announcements: "Show all" expands in place',
      (tester) async {
    await pumpHome(
      tester,
      homeData(announcements: [
        for (var i = 1; i <= 5; i++) announcement('a$i'),
      ]),
    );

    expect(find.text('Notice a3'), findsOneWidget);
    expect(find.text('Notice a4'), findsNothing);

    await tester.tap(find.text('Show all (5)'));
    await settle(tester);
    expect(find.text('Notice a5'), findsOneWidget);

    await tester.tap(find.text('Show less'));
    await settle(tester);
    expect(find.text('Notice a4'), findsNothing);
  });

  testWidgets('three or fewer announcements: no action at all',
      (tester) async {
    await pumpHome(
      tester,
      homeData(announcements: [announcement('a1'), announcement('a2')]),
    );
    expect(find.textContaining('Show all'), findsNothing);
  });

  testWidgets('the announcements page scrolls to and highlights the one '
      'opened from Home', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = WorkspaceService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/announcements')) {
          return http.Response(
            jsonEncode({
              'announcements': [
                for (var i = 1; i <= 12; i++)
                  {
                    'id': 'n$i',
                    'workspace_id': 'w-focus',
                    'title': 'Item $i',
                    'content': 'Body $i',
                    'created_at': DateTime.utc(2026, 11, 20 - i)
                        .toIso8601String(),
                  },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: AnnouncementsScreen(
        workspaceId: 'w-focus',
        role: WorkspaceRole.member,
        workspaceTitle: 'Focus',
        focusAnnouncementId: 'n11',
        service: service,
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // "Item 11" starts far below the first screen; it is scrolled into view.
    final item = find.text('Item 11');
    expect(item, findsOneWidget);
    final y = tester.getTopLeft(item).dy;
    expect(y, inInclusiveRange(0, 900), reason: 'visible (y = $y)');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
