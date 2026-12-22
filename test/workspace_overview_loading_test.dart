import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/workspace_overview_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/classroom_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

String jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

/// A backend for one workspace with [taskCount] delivered tasks; every
/// answer takes [delay]. Counts how many requests of each kind run at once.
class SlowBackend {
  SlowBackend({
    this.taskCount = 0,
    this.delay = const Duration(milliseconds: 50),
    this.description = '',
  });

  final int taskCount;
  final Duration delay;
  final String description;
  final requests = <String>[];
  final _running = <String, int>{};
  final maxRunning = <String, int>{};

  String _kind(String path) {
    if (path.endsWith('/submissions/me')) return 'submission';
    if (path.endsWith('/role')) return 'role';
    if (path.endsWith('/tasks')) return 'tasks';
    if (path.endsWith('/members')) return 'members';
    if (path.endsWith('/announcements')) return 'announcements';
    if (path == '/api/v1/workspaces/w1') return 'workspace';
    return 'other';
  }

  late final WorkspaceService service = WorkspaceService(
    client: MockClient((request) async {
      final path = request.url.path;
      final kind = _kind(path);
      requests.add(kind);
      _running[kind] = (_running[kind] ?? 0) + 1;
      if (_running[kind]! > (maxRunning[kind] ?? 0)) {
        maxRunning[kind] = _running[kind]!;
      }
      await Future<void>.delayed(delay);
      _running[kind] = _running[kind]! - 1;
      return switch (kind) {
        'workspace' => http.Response(
            jsonEncode({
              'workspace': {
                'id': 'w1',
                'name': 'Networks',
                'owner_id': 'boss',
                'description': description,
              },
              'caller_role': 'MEMBER',
            }),
            200,
          ),
        'role' => http.Response(jsonEncode({'role': 'MEMBER'}), 200),
        'tasks' => http.Response(
            jsonEncode({
              'tasks': [
                for (var i = 0; i < taskCount; i++)
                  {
                    'id': 't$i',
                    'workspace_id': 'w1',
                    'title': 'Task $i',
                    'deadline': '2026-12-30T10:00:00Z',
                    'is_delivered': true,
                  },
              ],
            }),
            200,
          ),
        'members' => http.Response(jsonEncode({'members': []}), 200),
        'announcements' =>
          http.Response(jsonEncode({'announcements': []}), 200),
        _ => http.Response('{}', 404),
      };
    }),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('me')});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpOverview(WidgetTester tester, SlowBackend backend) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkspaceOverviewScreen(
        workspace: WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'}),
        service: backend.service,
      ),
    ));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('the name and the full description sit inside the band, with '
      'no monogram tile', (tester) async {
    const longText = 'Weekly labs on routing and switching. Bring your laptop '
        'and the lab sheet; we meet in hall B every Sunday at ten, and the '
        'final project is presented in the last week.';
    final backend = SlowBackend(description: longText);
    await pumpOverview(tester, backend);
    await settle(tester);
    final band = find.byKey(const ValueKey('overview-hero-band'));
    expect(band, findsOneWidget);
    final bandRect = tester.getRect(band);
    for (final text in ['Networks', longText]) {
      final f = find.descendant(of: band, matching: find.text(text));
      expect(f, findsOneWidget, reason: text);
      final r = tester.getRect(f);
      expect(r.top, greaterThanOrEqualTo(bandRect.top + 20));
      expect(r.bottom, lessThanOrEqualTo(bandRect.bottom - 20 + 1));
      expect(r.left, greaterThanOrEqualTo(bandRect.left + 20));
    }
    // Not cut short: the whole description is laid out.
    final para = tester.renderObject<RenderParagraph>(find.descendant(
      of: find.descendant(of: band, matching: find.text(longText)),
      matching: find.byType(RichText),
    ));
    expect(para.didExceedMaxLines, isFalse);
    expect(find.byType(ClassroomTile), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the workspace, role, tasks and members load together',
      (tester) async {
    final backend = SlowBackend();
    await pumpOverview(tester, backend);
    // One delay in: all four were asked before any answered.
    await tester.pump(const Duration(milliseconds: 10));
    expect(
      backend.requests,
      containsAll(['workspace', 'role', 'tasks', 'members']),
    );
    await settle(tester);
    await close(tester);
  });

  testWidgets('submission checks run at most 4 at a time', (tester) async {
    final backend = SlowBackend(taskCount: 12);
    await pumpOverview(tester, backend);
    await settle(tester);

    expect(backend.requests.where((r) => r == 'submission'), hasLength(12));
    expect(backend.maxRunning['submission'], lessThanOrEqualTo(4));
    await close(tester);
  });

  testWidgets('refreshes asked during a load run one after another, never '
      'two at once', (tester) async {
    final backend = SlowBackend(delay: const Duration(milliseconds: 200));
    await pumpOverview(tester, backend);
    await tester.pump(const Duration(milliseconds: 20));

    // Two more asks while the first load is still running.
    final indicator =
        tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator).first);
    unawaited(indicator.show());
    await tester.pump(const Duration(milliseconds: 20));
    unawaited(indicator.show());
    await settle(tester);
    await settle(tester);

    expect(backend.maxRunning['workspace'], 1);
    // The first load plus ONE follow-up for both asks.
    expect(backend.requests.where((r) => r == 'workspace'), hasLength(2));
    await close(tester);
  });
}
