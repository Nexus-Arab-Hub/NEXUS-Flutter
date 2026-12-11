import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/announcements_screen.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/screens/notifications_screen.dart';
import 'package:nexus/screens/tasks_screen.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/new_task_sheet.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Home implements HomeService {
  _Home(this.data);
  final HomeData data;
  @override
  Future<HomeData> fetchHomeData() async => data;
}

final _workspace = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Finance'});

Announcement _announcement({bool linked = true}) => Announcement(
      category: 'Finance',
      title: 'Office closed',
      body: 'On Monday',
      postedAt: DateTime(2026, 11, 20),
      id: linked ? 'a1' : '',
      workspaceId: linked ? 'w1' : '',
      workspace: linked ? _workspace : null,
    );

HomeData _data({
  List<Announcement> announcements = const [],
  List<DeadlineItem> deadlines = const [],
}) =>
    HomeData(
      userName: 'Sara Khalil',
      avatarUrl: '',
      hasUnreadNotifications: false,
      upcomingDeadlines: deadlines,
      announcements: announcements,
      workspaces: [_workspace],
    );

Widget _app(Widget home, {double scale = 1}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    );

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late List<String> requests;
  late int publishStatus;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
    requests = [];
    publishStatus = 200;
  });

  MockClient client() => MockClient((r) async {
        requests.add('${r.method} ${r.url.path}');
        if (r.url.path.endsWith('/role')) {
          return http.Response(jsonEncode({'role': 'ADMIN'}), 200);
        }
        if (r.method == 'POST' && r.url.path.endsWith('/w1/tasks')) {
          return http.Response(
              jsonEncode({'id': 't9', 'title': 'Budget', 'workspace_id': 'w1'}),
              201);
        }
        if (r.method == 'POST' && r.url.path.endsWith('/tasks/t9')) {
          return http.Response(
              jsonEncode({'id': 't9', 'title': 'Budget'}), publishStatus);
        }
        if (r.url.path.endsWith('/w1/tasks')) {
          return http.Response(jsonEncode({'tasks': []}), 200);
        }
        return http.Response('{}', 404);
      });

  group('new task', () {
    Future<void> create(WidgetTester t, String button) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await http.runWithClient(() async {
        await t.pumpWidget(_app(Scaffold(
          body: NexusBackdrop(
            child: TasksScreen(
              workspace: _workspace.copyWith(myRole: WorkspaceRole.admin),
              embedded: true,
            ),
          ),
        )));
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('tasks-new-task')));
        await _settle(t);
        final l10n =
            t.element(find.byType(NewTaskSheet)).l10n;
        expect(find.text(l10n.newTaskPublishHint), findsOneWidget);
        await t.enterText(
          find
              .descendant(
                of: find.byType(NewTaskSheet),
                matching: find.byType(TextField),
              )
              .first,
          'Budget',
        );
        await t.pump();
        await t.tap(find.descendant(
          of: find.byType(NewTaskSheet),
          matching: find.text(button),
        ));
        await _settle(t);
      }, client);
      expect(requests, contains('POST /api/v1/workspaces/w1/tasks'));
    }

    testWidgets('Publish creates it and shows it to members', (t) async {
      await create(t, 'Publish');
      expect(requests, contains('POST /api/v1/tasks/t9'));
      expect(find.text('Task published to members.'), findsOneWidget);
    });

    testWidgets('Save as draft does not publish, and says so', (t) async {
      await create(t, 'Save as draft');
      expect(requests, isNot(contains('POST /api/v1/tasks/t9')));
      expect(find.textContaining('Saved as a draft.'), findsOneWidget);
    });

    testWidgets('a failed publish says the draft was kept', (t) async {
      publishStatus = 500;
      await create(t, 'Publish');
      expect(find.textContaining('couldn’t be published'), findsOneWidget);
      expect(find.text('Budget'), findsOneWidget);
    });
  });

  group('notifications', () {
    Future<void> open(WidgetTester t, Announcement a) async {
      await t.pumpWidget(_app(NotificationsScreen(
        service: _Home(_data(announcements: [a])),
        workspaceService: WorkspaceService(client: client()),
      )));
      await _settle(t);
      await t.tap(find.text('Office closed'), warnIfMissed: false);
      await _settle(t);
    }

    testWidgets('tapping an announcement opens it', (t) async {
      await open(t, _announcement());
      final page =
          t.widget<AnnouncementsScreen>(find.byType(AnnouncementsScreen));
      expect(page.focusAnnouncementId, 'a1');
      expect(page.role, WorkspaceRole.admin);
    });

    testWidgets('one without a workspace stays a summary', (t) async {
      await open(t, _announcement(linked: false));
      expect(find.byType(AnnouncementsScreen), findsNothing);
      expect(requests, isEmpty);
    });
  });

  for (final scale in [1.0, 1.6, 2.0]) {
    for (final width in [320.0, 390.0]) {
      testWidgets('Home fits at ${scale}x text on $width px', (t) async {
        t.view.physicalSize = Size(width, 2600);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final now = DateTime.now();
        DeadlineItem due(String id, int days) => DeadlineItem(
              id: id,
              title: 'Review the landing page',
              dueDate: now.add(Duration(days: days)),
              workspaceId: 'w1',
              workspaceName: 'Finance',
              workspace: _workspace,
            );
        await t.pumpWidget(_app(
          Scaffold(
            body: HomeScreen(
              service: _Home(_data(
                announcements: [_announcement()],
                deadlines: [due('1', -1), due('2', 1), due('3', 3)],
              )),
              workspaceService: WorkspaceService(client: client()),
            ),
            bottomNavigationBar: NexusThemeScope(
              builder: (_, _) => ChatTabBar(selectedIndex: 0, onTap: (_) {}),
            ),
          ),
          scale: scale,
        ));
        await _settle(t);
        expect(find.text('Review the landing page'), findsWidgets);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('a raised snack bar clears the message box', (t) async {
    const box = 60.0;
    await t.pumpWidget(_app(Scaffold(
      body: NexusThemeScope(
        builder: (context, _) => Stack(children: [
          Center(
            child: TextButton(
              onPressed: () =>
                  showNexusSnack(context, 'Saved', bottomOffset: box - 8),
              child: const Text('show'),
            ),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(key: ValueKey('box'), height: box, width: 400),
          ),
        ]),
      ),
    )));
    await t.tap(find.text('show'));
    await _settle(t);
    final bar = find.descendant(
      of: find.byType(SnackBar),
      matching: find.byType(Material),
    );
    expect(
      t.getBottomLeft(bar.first).dy,
      lessThanOrEqualTo(t.getTopLeft(find.byKey(const ValueKey('box'))).dy),
    );
  });
}
