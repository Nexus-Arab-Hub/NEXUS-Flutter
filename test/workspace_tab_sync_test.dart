import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/screens/workspace_screen.dart';
import 'package:nexus/services/app_data_events.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> pumpScreen(WidgetTester tester, WorkspaceService service) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: WorkspaceScreen(service: service)));
    await settle(tester);
  }

  NexusSegmentedTabs tabs(WidgetTester tester) =>
      tester.widget<NexusSegmentedTabs>(find.byType(NexusSegmentedTabs));

  Map<String, Object> ws(int i) =>
      {'id': 'w$i', 'name': 'Course $i', 'is_archived': false};

  http.Response members() => http.Response(jsonEncode({'members': []}), 200);

  testWidgets('every page of workspaces is listed, not just the first',
      (tester) async {
    final pages = <String>[];
    final service = WorkspaceService(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/workspaces') {
          final page = request.url.queryParameters['page'] ?? '1';
          pages.add(page);
          return http.Response(
            jsonEncode(page == '1'
                ? {
                    'workspaces': [for (var i = 1; i <= 50; i++) ws(i)],
                    'has_more': true,
                  }
                : {
                    'workspaces': [for (var i = 51; i <= 55; i++) ws(i)],
                    'has_more': false,
                  }),
            200,
          );
        }
        if (path.endsWith('/members')) return members();
        return http.Response('{}', 404);
      }),
    );

    await pumpScreen(tester, service);

    expect(pages, ['1', '2']);
    expect(tabs(tester).counts, [55, 0, 55]);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a workspace left elsewhere in the app leaves this tab too',
      (tester) async {
    var left = false;
    var lists = 0;
    final service = WorkspaceService(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/workspaces') {
          lists++;
          return http.Response(
            jsonEncode({
              'workspaces': [ws(1), if (!left) ws(2)],
            }),
            200,
          );
        }
        if (path.endsWith('/members')) return members();
        return http.Response('{}', 404);
      }),
    );

    await pumpScreen(tester, service);
    expect(find.text('Course 2'), findsOneWidget);
    expect(lists, 1);

    // E.g. "Leave" pressed in a workspace opened from Home.
    left = true;
    AppDataEvents.notify(AppDataChange.workspaces);
    await settle(tester);

    expect(lists, 2);
    expect(find.text('Course 2'), findsNothing);
    expect(find.text('Course 1'), findsOneWidget);

    // Other kinds of change don't reload the list.
    AppDataEvents.notify(AppDataChange.tasks);
    await settle(tester);
    expect(lists, 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('resuming the app reloads a list older than 30 seconds',
      (tester) async {
    var now = DateTime(2026, 12, 12, 10);
    var lists = 0;
    final service = WorkspaceService(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/workspaces') {
          lists++;
          return http.Response(jsonEncode({'workspaces': [ws(1)]}), 200);
        }
        if (path.endsWith('/members')) return members();
        return http.Response('{}', 404);
      }),
    );
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkspaceScreen(service: service, clock: () => now),
    ));
    await settle(tester);
    expect(lists, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(lists, 1, reason: 'still fresh');

    now = now.add(const Duration(seconds: 31));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(lists, 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
