import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/screens/workspace_overview_screen.dart';
import 'package:nexus/screens/workspace_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/create_workspace_sheet.dart';
import 'package:nexus/widgets/detailed_workspace_card.dart';
import 'package:nexus/widgets/join_workspace_sheet.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const addKey = ValueKey('workspace-add-button');
const navBarKey = ValueKey('fake-tab-bar');
const navBarHeight = 96.0;

/// A fake backend: [count] workspaces, plus join and create.
class Backend {
  Backend({this.count = 3, this.joinError});

  final int count;
  final String? joinError;
  final posts = <String>[];

  /// Joined or created here: the list includes them from then on, like
  /// the real server (the tab reloads after either).
  final added = <Map<String, Object?>>[];

  late final WorkspaceService service = WorkspaceService(
    client: MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST') {
        posts.add('$path ${request.body}');
      }
      if (request.method == 'GET' && path == '/api/v1/workspaces') {
        return http.Response(
          jsonEncode({
            'workspaces': [
              for (var i = 1; i <= count; i++)
                {'id': 'w$i', 'name': 'Course $i', 'is_archived': false},
              ...added,
            ],
          }),
          200,
        );
      }
      if (request.method == 'POST' && path == '/api/v1/workspaces/join') {
        if (joinError != null) {
          return http.Response(jsonEncode({'error': joinError}), 400);
        }
        added.insert(0, {'id': 'wj', 'name': 'Joined Course'});
        return http.Response(
          jsonEncode({
            'workspace': {'id': 'wj', 'name': 'Joined Course'},
          }),
          200,
        );
      }
      if (request.method == 'POST' && path == '/api/v1/workspaces') {
        final name = (jsonDecode(request.body) as Map)['name'];
        added.insert(0, {'id': 'wc', 'name': name});
        return http.Response(
          jsonEncode({
            'workspace': {'id': 'wc', 'name': name},
          }),
          200,
        );
      }
      if (path.endsWith('/members')) {
        return http.Response(jsonEncode({'members': []}), 200);
      }
      return http.Response('{}', 404);
    }),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> settle(WidgetTester tester, [int frames = 15]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  /// The Workspaces tab as MainLayout shows it: the tab bar is drawn over
  /// the page (extendBody), with the home-indicator inset below it.
  Future<void> pumpTab(WidgetTester tester, Backend backend) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.padding = const FakeViewPadding(bottom: 34 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        extendBody: true,
        body: WorkspaceScreen(service: backend.service),
        bottomNavigationBar: const SafeArea(
          top: false,
          child: SizedBox(key: navBarKey, height: navBarHeight),
        ),
      ),
    ));
    await settle(tester);
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(addKey));
    await settle(tester);
  }

  /// The workspace page opened for [id]; going back, it is in the list.
  Future<void> expectOpenedThenListed(
    WidgetTester tester,
    String id,
    String name,
  ) async {
    final overview = find.byType(WorkspaceOverviewScreen);
    expect(overview, findsOneWidget);
    expect(tester.widget<WorkspaceOverviewScreen>(overview).workspace.id, id);
    Navigator.of(tester.element(overview)).pop();
    await settle(tester);
    expect(overview, findsNothing);
    expect(
      find.descendant(
        of: find.byType(DetailedWorkspaceCard),
        matching: find.text(name),
      ),
      findsOneWidget,
    );
  }

  Future<void> closeAll(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('one "+" is the only entry point: no separate Join or Create '
      'buttons on the page', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTab(tester, Backend());

    expect(find.byKey(addKey), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget,
        reason: 'only the floating +');
    expect(find.byIcon(Icons.login_rounded), findsNothing);
    expect(find.text('Create'), findsNothing);
    expect(find.text('Join'), findsNothing);
    expect(find.byKey(const ValueKey('workspace-create-button')), findsNothing);
    expect(find.bySemanticsLabel('Join or create a workspace'),
        findsOneWidget);

    // Bottom right, just above the tab bar.
    final rect = tester.getRect(find.byKey(addKey));
    final barTop = tester.getTopLeft(find.byKey(navBarKey)).dy;
    expect(rect.right, moreOrLessEquals(390 - 20));
    expect(rect.bottom, lessThanOrEqualTo(barTop));
    expect(barTop - rect.bottom, lessThan(24));

    await closeAll(tester);
    semantics.dispose();
  });

  testWidgets('"+" opens a small menu with Join and Create, each with an '
      'icon and label; closing it opens nothing', (tester) async {
    await pumpTab(tester, Backend());
    await openMenu(tester);

    expect(find.text('Add a workspace'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.text('Create'), findsOneWidget);
    expect(find.text('Enter a code from a workspace admin'), findsOneWidget);
    expect(find.text('Start a new workspace and invite others'),
        findsOneWidget);
    expect(find.byIcon(Icons.login_rounded), findsOneWidget);

    await tester.tapAt(const Offset(195, 60)); // the dimmed backdrop
    await settle(tester);
    expect(find.text('Add a workspace'), findsNothing);
    expect(find.byType(JoinWorkspaceSheet), findsNothing);
    expect(find.byType(CreateWorkspaceSheet), findsNothing);

    await closeAll(tester);
  });

  testWidgets('Join: the menu closes, the existing join flow opens, and '
      'joining completes', (tester) async {
    final backend = Backend();
    await pumpTab(tester, backend);
    await openMenu(tester);

    await tester.tap(find.text('Join'));
    await settle(tester);
    expect(find.text('Add a workspace'), findsNothing, reason: 'menu closed');
    expect(find.byType(JoinWorkspaceSheet), findsOneWidget);

    // Existing validation: Join stays disabled until 8 characters.
    final field = find.descendant(
      of: find.byType(JoinWorkspaceSheet),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'abc');
    await settle(tester, 4);
    await tester.tap(find.widgetWithText(InkWell, 'Join').last,
        warnIfMissed: false);
    await settle(tester, 4);
    expect(find.byType(JoinWorkspaceSheet), findsOneWidget);
    expect(backend.posts, isEmpty);

    await tester.enterText(field, 'k9x2p4wq');
    await settle(tester, 4);
    await tester.tap(find.descendant(
      of: find.byType(JoinWorkspaceSheet),
      matching: find.text('Join'),
    ));
    await settle(tester, 20);

    expect(backend.posts,
        ['/api/v1/workspaces/join {"code":"K9X2P4WQ"}']);
    // Opens the joined workspace, as before. (Its page loads with the real
    // client, which fails in tests, so its own error replaces the "Joined"
    // message here; the page itself is checked instead.)
    await expectOpenedThenListed(tester, 'wj', 'Joined Course');

    await closeAll(tester);
  });

  testWidgets('Join: a server error is shown, as before', (tester) async {
    final backend = Backend(joinError: 'Invalid join code');
    await pumpTab(tester, backend);
    await openMenu(tester);
    await tester.tap(find.text('Join'));
    await settle(tester);

    await tester.enterText(
      find.descendant(
        of: find.byType(JoinWorkspaceSheet),
        matching: find.byType(TextField),
      ),
      'ZZZZZZZZ',
    );
    await settle(tester, 4);
    await tester.tap(find.descendant(
      of: find.byType(JoinWorkspaceSheet),
      matching: find.text('Join'),
    ));
    await settle(tester, 20);

    expect(backend.posts, hasLength(1));
    expect(find.textContaining('Invalid join code'), findsOneWidget);
    expect(find.byType(WorkspaceOverviewScreen), findsNothing);

    await closeAll(tester);
  });

  testWidgets('Create: the menu closes, the existing create flow opens, and '
      'creating completes', (tester) async {
    final backend = Backend();
    await pumpTab(tester, backend);
    await openMenu(tester);

    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(find.text('Add a workspace'), findsNothing, reason: 'menu closed');
    expect(find.byType(CreateWorkspaceSheet), findsOneWidget);
    final createButton = find.descendant(
      of: find.byType(NexusButton),
      matching: find.text('Create workspace'),
    );

    // Existing validation: nothing is sent without a name.
    await tester.tap(createButton, warnIfMissed: false);
    await settle(tester, 4);
    expect(find.byType(CreateWorkspaceSheet), findsOneWidget);
    expect(backend.posts, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, 'e.g. Marketing team'),
      'Robotics Lab',
    );
    await settle(tester, 4);
    await tester.tap(createButton);
    await settle(tester, 20);

    expect(backend.posts, hasLength(1));
    expect(backend.posts.single, startsWith('/api/v1/workspaces '));
    expect(backend.posts.single, contains('"name":"Robotics Lab"'));
    // Opens the new workspace, as before.
    await expectOpenedThenListed(tester, 'wc', 'Robotics Lab');

    await closeAll(tester);
  });

  testWidgets('the last workspace card scrolls fully into view above the '
      'floating "+"', (tester) async {
    await pumpTab(tester, Backend(count: 12));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
    await settle(tester);

    final last = find.byType(DetailedWorkspaceCard).last;
    expect(
      find.descendant(of: last, matching: find.text('Course 12')),
      findsOneWidget,
    );
    expect(
      tester.getBottomLeft(last).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byKey(addKey)).dy),
    );

    await closeAll(tester);
  });
}
