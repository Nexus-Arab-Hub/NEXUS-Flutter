import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/widgets/nexus_ui/nexus_glass.dart';
import 'package:nexus/services/app_data_events.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// HomeService whose responses the test completes explicitly.
class ControlledHomeService implements HomeService {
  final List<Completer<HomeData>> calls = [];

  @override
  Future<HomeData> fetchHomeData() {
    final completer = Completer<HomeData>();
    calls.add(completer);
    return completer.future;
  }
}

HomeData homeData({
  String name = 'Sara',
  List<DeadlineItem> deadlines = const [],
  List<Announcement> announcements = const [],
}) =>
    HomeData(
      userName: name,
      avatarUrl: '',
      hasUnreadNotifications: false,
      upcomingDeadlines: deadlines,
      announcements: announcements,
    );

UserProfile profile(String displayName) => UserProfile.fromJson({
      'id': 'u1',
      'username': 'sara',
      'display_name': displayName,
    });

void main() {
  late ControlledHomeService service;
  late DateTime now;
  late ValueNotifier<int> shown;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
    CurrentUserProfileStore.clear();
    service = ControlledHomeService();
    now = DateTime(2026, 10, 16, 9);
    shown = ValueNotifier(0);
  });

  WorkspaceService unusedWorkspaceService() => WorkspaceService(
        client: MockClient((_) async => http.Response('{}', 404)),
      );

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        service: service,
        workspaceService: unusedWorkspaceService(),
        shownSignal: shown,
        clock: () => now,
      ),
    ));
  }

  Future<void> completeLatest(WidgetTester tester, HomeData data) async {
    service.calls.last.complete(data);
    await tester.pump();
    await tester.pump();
  }

  group('Home refresh (issue 1)', () {
    testWidgets('initial load shows a spinner, then the data', (tester) async {
      await pumpHome(tester);
      // Redesign: a list skeleton in the shape of Home replaces the bare
      // spinner while the first load runs.
      expect(find.byType(NexusListSkeleton), findsOneWidget);
      expect(service.calls, hasLength(1));

      await completeLatest(tester, homeData(name: 'Sara'));
      expect(find.text('Hello, Sara'), findsOneWidget);
    });

    testWidgets('a profile edit updates the greeting with no refetch',
        (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData(name: 'Sara'));

      final seq = CurrentUserProfileStore.beginFetch();
      CurrentUserProfileStore.publish(profile('Sara Ahmed'), seq);
      await tester.pump();

      expect(find.text('Hello, Sara Ahmed'), findsOneWidget);
      expect(service.calls, hasLength(1));
    });

    testWidgets('a burst of local data changes triggers ONE silent refresh',
        (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData(name: 'Sara'));

      AppDataEvents.notify(AppDataChange.tasks);
      AppDataEvents.notify(AppDataChange.announcements);
      AppDataEvents.notify(AppDataChange.tasks);
      await tester.pump(HomeScreen.changeDebounce);

      expect(service.calls, hasLength(2));
      // Silent: the old content stays visible while refreshing.
      expect(find.text('Hello, Sara'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await completeLatest(tester, homeData(name: 'Sara', deadlines: [
        DeadlineItem(
          id: 't1',
          title: 'Lab 3',
          dueDate: DateTime(2026, 10, 20),
          workspaceId: 'w1',
          workspaceName: 'Networks',
        ),
      ]));
      expect(find.text('Lab 3'), findsOneWidget);
    });

    testWidgets(
        'changes during an in-flight fetch cause exactly one follow-up, '
        'and the follow-up result wins', (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData(name: 'Sara'));

      AppDataEvents.notify(AppDataChange.tasks);
      await tester.pump(HomeScreen.changeDebounce);
      expect(service.calls, hasLength(2));

      // More changes while fetch #2 is running.
      AppDataEvents.notify(AppDataChange.tasks);
      await tester.pump(HomeScreen.changeDebounce);
      AppDataEvents.notify(AppDataChange.announcements);
      await tester.pump(HomeScreen.changeDebounce);
      expect(service.calls, hasLength(2), reason: 'no overlapping fetches');

      service.calls[1].complete(homeData(name: 'Old snapshot'));
      await tester.pump();
      await tester.pump();
      expect(service.calls, hasLength(3), reason: 'one coalesced follow-up');

      await completeLatest(tester, homeData(name: 'Newest'));
      expect(find.text('Hello, Newest'), findsOneWidget);
      expect(service.calls, hasLength(3));
    });

    testWidgets('a failed refresh keeps the last good data on screen',
        (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData(name: 'Sara'));

      AppDataEvents.notify(AppDataChange.workspaces);
      await tester.pump(HomeScreen.changeDebounce);
      service.calls.last.completeError(HomeServiceException('offline'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Hello, Sara'), findsOneWidget);
      expect(find.text('offline'), findsNothing);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('initial failure shows Retry, and Retry recovers',
        (tester) async {
      await pumpHome(tester);
      service.calls.last.completeError(HomeServiceException('offline'));
      await tester.pump();
      await tester.pump();
      expect(find.text('offline'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(service.calls, hasLength(2));
      await completeLatest(tester, homeData(name: 'Sara'));
      expect(find.text('Hello, Sara'), findsOneWidget);
    });

    testWidgets('showing Home again refetches only when the data is stale',
        (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData());

      now = now.add(const Duration(seconds: 10));
      shown.value++;
      await tester.pump();
      expect(service.calls, hasLength(1), reason: 'fresh data: no request');

      now = now.add(HomeScreen.staleAfter);
      shown.value++;
      await tester.pump();
      expect(service.calls, hasLength(2));
      await completeLatest(tester, homeData());
    });

    testWidgets('app resume refetches stale data', (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData());

      now = now.add(const Duration(minutes: 5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(service.calls, hasLength(2));
      await completeLatest(tester, homeData());
    });

    testWidgets('a stale profile response cannot overwrite a newer name',
        (tester) async {
      await pumpHome(tester);
      await completeLatest(tester, homeData(name: 'Sara'));

      final older = CurrentUserProfileStore.beginFetch(); // sent first
      final newer = CurrentUserProfileStore.beginFetch(); // read-back after edit
      CurrentUserProfileStore.publish(profile('Sara Ahmed'), newer);
      CurrentUserProfileStore.publish(profile('Sara'), older); // late arrival
      await tester.pump();

      expect(find.text('Hello, Sara Ahmed'), findsOneWidget);
    });
  });

  group('Upcoming deadlines show their workspace (issue 2)', () {
    testWidgets('same-named tasks are told apart by workspace name',
        (tester) async {
      final networks = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'});
      final compilers =
          WorkspaceModel.fromJson({'id': 'w2', 'name': 'Compilers'});
      await pumpHome(tester);
      await completeLatest(tester, homeData(deadlines: [
        DeadlineItem(
          id: 't1',
          title: 'Assignment 1',
          dueDate: DateTime(2026, 10, 20),
          workspaceId: 'w1',
          workspaceName: 'Networks',
          workspace: networks,
        ),
        DeadlineItem(
          id: 't2',
          title: 'Assignment 1',
          dueDate: DateTime(2026, 10, 22),
          workspaceId: 'w2',
          workspaceName: 'Compilers',
          workspace: compilers,
        ),
      ]));

      final first = find.byKey(const ValueKey('deadline-w1-t1'));
      final second = find.byKey(const ValueKey('deadline-w2-t2'));
      expect(
        find.descendant(of: first, matching: find.textContaining('Networks')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.textContaining('Compilers')),
        findsOneWidget,
      );
    });

    testWidgets('a task that no longer exists shows the server message',
        (tester) async {
      final ws = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'});
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          service: service,
          clock: () => now,
          workspaceService: WorkspaceService(
            client: MockClient((request) async {
              if (request.url.path.endsWith('/role')) {
                return http.Response('{"role":"MEMBER"}', 200);
              }
              return http.Response('{"error":"task not found"}', 404);
            }),
          ),
        ),
      ));
      await completeLatest(tester, homeData(deadlines: [
        DeadlineItem(
          id: 'gone',
          title: 'Old task',
          dueDate: DateTime(2026, 10, 20),
          workspaceId: 'w1',
          workspaceName: 'Networks',
          workspace: ws,
        ),
      ]));

      // The redesigned Home places the card below the fold of the test
      // window: bring it into view, as a user scrolling would.
      final card = find.byKey(const ValueKey('deadline-w1-gone'));
      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(card);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // A friendly message, not the server's raw "task not found" (C10).
      expect(
        find.text('We couldn’t find that. It may have been removed.'),
        findsOneWidget,
      );
      // Home re-fetches afterwards (the task list may have changed).
      expect(service.calls, hasLength(2));
      await completeLatest(tester, homeData());
    });
  });
}
