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
import 'package:nexus/services/offline_api_cache.dart';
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

class MemoryCache extends OfflineApiCache {
  MemoryCache(Map<String, Object> answers)
      : _answers = answers.map((key, value) => MapEntry(key, jsonEncode(value)));

  final Map<String, String> _answers;

  @override
  Future<({String body, DateTime savedAt})?> read(String key) async {
    final body = _answers[key];
    return body == null ? null : (body: body, savedAt: DateTime(2026));
  }

  @override
  Future<void> write(String key, String body) async {
    _answers[key] = body;
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('me')});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpOverview(WidgetTester tester, WorkspaceService service) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkspaceOverviewScreen(
        workspace: WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'}),
        service: service,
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
    await pumpOverview(tester, backend.service);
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

  testWidgets('shows a limited saved preview before the live overview',
      (tester) async {
    const path = '/api/v1/workspaces/w1';
    final cache = MemoryCache({
      path: {
        'workspace': {
          'id': 'w1',
          'name': 'Saved Networks',
          'invite_code': '12345678',
        },
      },
      '$path/role': {'role': 'ADMIN'},
      '$path/tasks?page=1&page_size=50': {
        'tasks': [
          {'id': 'published', 'title': 'Saved task', 'is_delivered': true},
          {'id': 'draft', 'title': 'Staff draft'},
          {
            'id': 'private',
            'title': 'Private task',
            'is_delivered': true,
            'visibility': 'PRIVATE',
          },
        ],
      },
      '$path/members?page=1&page_size=100': {'members': []},
      '$path/announcements?page=1&page_size=5': {
        'announcements': [
          {'id': 'saved', 'title': 'Saved announcement'},
        ],
      },
    });
    final live = Completer<void>();
    final liveAnnouncements = Completer<void>();
    final sent = <String>[];
    final service = WorkspaceService(
      client: OfflineFallbackClient(
        MockClient((request) async {
          final path = request.url.path;
          sent.add(path);
          await live.future;
          if (path.endsWith('/announcements')) await liveAnnouncements.future;
          final body = switch (path) {
            '/api/v1/workspaces/w1' => {
                'workspace': {
                  'id': 'w1',
                  'name': 'Live Networks',
                  'invite_code': '87654321',
                },
              },
            '/api/v1/workspaces/w1/role' => {'role': 'ADMIN'},
            '/api/v1/workspaces/w1/announcements' => {'announcements': []},
            '/api/v1/workspaces/w1/members' => {'members': []},
            '/api/v1/workspaces/w1/tasks' => {'tasks': []},
            _ => throw StateError('Unexpected request to $path'),
          };
          return http.Response(jsonEncode(body), 200);
        }),
        cache: cache,
      ),
    );

    await pumpOverview(tester, service);
    await tester.pump();

    expect(find.text('Saved Networks'), findsWidgets);
    expect(find.text('Saved task'), findsOneWidget);
    expect(find.text('Saved announcement'), findsOneWidget);
    expect(find.text('Staff draft'), findsNothing);
    expect(find.text('Private task'), findsNothing);
    expect(find.byKey(const ValueKey('ws-copy-code')), findsNothing);
    expect(find.byKey(const ValueKey('offline-badge')), findsNothing);
    expect(sent.where((request) => request == path), hasLength(1));

    live.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('Live Networks'), findsWidgets);
    expect(find.byKey(const ValueKey('ws-copy-code')), findsOneWidget);

    liveAnnouncements.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('Saved Networks'), findsNothing);
    expect(find.text('Saved announcement'), findsNothing);
    expect(find.byKey(const ValueKey('offline-badge')), findsNothing);
    await close(tester);
  });

  testWidgets('a role downgrade removes staff controls even when details fail',
      (tester) async {
    var demoted = false;
    final service = WorkspaceService(client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/role')) {
        return http.Response(jsonEncode({'role': demoted ? 'MEMBER' : 'ADMIN'}), 200);
      }
      if (path.endsWith('/w1')) {
        if (demoted) return http.Response('{}', 500);
        return http.Response(
          '{"workspace":{"id":"w1","name":"Networks","invite_code":"12345678"}}',
          200,
        );
      }
      return http.Response('{}', 200);
    }));
    await pumpOverview(tester, service);
    await settle(tester);
    expect(find.byKey(const ValueKey('ws-copy-code')), findsOneWidget);
    demoted = true;
    final indicator =
        tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator).first);
    unawaited(indicator.show());
    await settle(tester);
    expect(find.byKey(const ValueKey('ws-copy-code')), findsNothing);
    await close(tester);
  });

  testWidgets('the workspace, role, tasks and members load together',
      (tester) async {
    final backend = SlowBackend();
    await pumpOverview(tester, backend.service);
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
    await pumpOverview(tester, backend.service);
    await settle(tester);

    expect(backend.requests.where((r) => r == 'submission'), hasLength(12));
    expect(backend.maxRunning['submission'], lessThanOrEqualTo(4));
    await close(tester);
  });

  testWidgets('refreshes asked during a load run one after another, never '
      'two at once', (tester) async {
    final backend = SlowBackend(delay: const Duration(milliseconds: 200));
    await pumpOverview(tester, backend.service);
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
