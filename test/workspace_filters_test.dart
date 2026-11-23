import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/screens/workspace_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An account with two active workspaces and one archived one.
WorkspaceService accountWithArchived() => WorkspaceService(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/workspaces') {
          return http.Response(
            jsonEncode({
              'workspaces': [
                {'id': 'w1', 'name': 'Networks', 'is_archived': false},
                {'id': 'w2', 'name': 'Compilers', 'is_archived': false},
                {'id': 'w3', 'name': 'Old Seminar', 'is_archived': true},
              ],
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

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkspaceScreen(service: accountWithArchived()),
    ));
    await settle(tester);
  }

  Set<String> shownWorkspaces() => {
        for (final name in ['Networks', 'Compilers', 'Old Seminar'])
          if (find.text(name).evaluate().isNotEmpty) name,
      };

  NexusSegmentedTabs tabs(WidgetTester tester) =>
      tester.widget<NexusSegmentedTabs>(find.byType(NexusSegmentedTabs));

  testWidgets('filters read Active, Archived, All; Active is selected on '
      'entry and shows only active workspaces', (tester) async {
    await pumpScreen(tester);

    expect(tabs(tester).labels, ['Active', 'Archived', 'All']);
    expect(tabs(tester).counts, [2, 1, 3]);
    expect(tabs(tester).selected, 0, reason: 'Active');
    expect(shownWorkspaces(), {'Networks', 'Compilers'});

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Archived shows only archived; All shows both; Active again '
      'hides archived', (tester) async {
    await pumpScreen(tester);

    tabs(tester).onChanged(1);
    await settle(tester);
    expect(tabs(tester).selected, 1);
    expect(shownWorkspaces(), {'Old Seminar'});

    tabs(tester).onChanged(2);
    await settle(tester);
    expect(tabs(tester).selected, 2);
    expect(shownWorkspaces(), {'Networks', 'Compilers', 'Old Seminar'});

    tabs(tester).onChanged(0);
    await settle(tester);
    expect(shownWorkspaces(), {'Networks', 'Compilers'});

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('tapping the tab labels switches the filter', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Archived'));
    await settle(tester);
    expect(shownWorkspaces(), {'Old Seminar'});

    await tester.tap(find.text('All'));
    await settle(tester);
    expect(shownWorkspaces(), {'Networks', 'Compilers', 'Old Seminar'});

    await tester.tap(find.text('Active'));
    await settle(tester);
    expect(shownWorkspaces(), {'Networks', 'Compilers'});

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
