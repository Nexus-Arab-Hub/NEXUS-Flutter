import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/screens/workspace_screen.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/offline_api_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHome implements HomeService {
  FakeHome(this.next);
  HomeData Function() next;
  int calls = 0;

  @override
  Future<HomeData> fetchHomeData() async {
    calls++;
    return next();
  }
}

/// Keeps saved answers in memory (no database in widget tests).
class MemoryCache extends OfflineApiCache {
  MemoryCache() : super(database: () async => null);
  final saved = <String, ({String body, DateTime savedAt})>{};

  @override
  Future<({String body, DateTime savedAt})?> read(String key) async =>
      saved[key];

  @override
  Future<void> write(String key, String body) async =>
      saved[key] = (body: body, savedAt: DateTime(2026, 12, 12, 9, 55));
}

class DelayedCache extends MemoryCache {
  final ready = Completer<void>();

  @override
  Future<({String body, DateTime savedAt})?> read(String key) async {
    await ready.future;
    return super.read(key);
  }
}

void main() {
  final now = DateTime(2026, 12, 12, 10);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  HomeData home({DateTime? savedAt}) => HomeData(
        userName: 'Sara',
        avatarUrl: '',
        hasUnreadNotifications: false,
        upcomingDeadlines: const [],
        announcements: const [],
        savedAt: savedAt,
      );

  testWidgets('Home shows "offline" with the save time, and Retry tries the '
      'server again; live data hides it', (tester) async {
    var saved = true;
    final service = FakeHome(
      () => home(savedAt: saved ? now.subtract(const Duration(minutes: 5)) : null),
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(service: service, clock: () => now),
    ));
    await settle(tester);

    expect(find.byKey(const Key('offline-badge')), findsOneWidget);
    expect(find.text('Offline · showing what was saved 5 min ago'), findsOneWidget);
    expect(service.calls, 1);

    saved = false;
    await tester.tap(find.byKey(const Key('offline-retry')));
    await settle(tester);
    expect(service.calls, 2);
    expect(find.byKey(const Key('offline-badge')), findsNothing);
    await close(tester);
  });

  testWidgets('saved Home data is not counted as fresh: showing Home again '
      'retries at once', (tester) async {
    final shown = ValueNotifier(0);
    final service = FakeHome(() => home(savedAt: now));
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(service: service, clock: () => now, shownSignal: shown),
    ));
    await settle(tester);
    expect(service.calls, 1);
    shown.value++;
    await settle(tester);
    expect(service.calls, 2);
    await close(tester);
  });

  for (final status in [200, 403, 500]) {
    testWidgets('slow cache respects a faster $status response', (tester) async {
      final cache = DelayedCache();
      await cache.write('/api/v1/workspaces?page=1&page_size=50',
          '{"workspaces":[{"id":"w1","name":"Saved course"}]}');
      final client = OfflineFallbackClient(MockClient((_) async =>
          http.Response('{"workspaces":[]}', status)), cache: cache);
      await tester.pumpWidget(MaterialApp(
        home: WorkspaceScreen(service: WorkspaceService(client: client)),
      ));
      await settle(tester);
      cache.ready.complete();
      await settle(tester);
      expect(find.text('Saved course'), status == 500 ? findsOneWidget : findsNothing);
      await close(tester);
    });
  }

  for (final status in [200, 403, 500]) {
    testWidgets('workspace preview before refresh returns $status', (tester) async {
      final cache = MemoryCache();
      await cache.write('/api/v1/workspaces?page=1&page_size=50',
          '{"workspaces":[{"id":"w1","name":"Saved course"}]}');
      final live = Completer<http.Response>();
      var requests = 0;
      final client = OfflineFallbackClient(MockClient((request) async {
        if (request.url.path != '/api/v1/workspaces') {
          return http.Response('{}', 200);
        }
        requests++;
        return live.future;
      }), cache: cache);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(390, 1400) * 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: WorkspaceScreen(service: WorkspaceService(client: client)),
      ));
      await settle(tester);
      expect(find.text('Saved course'), findsOneWidget);
      expect(find.byKey(const Key('offline-badge')), findsNothing);
      expect(requests, 1);
      live.complete(http.Response(
        '{"workspaces":[{"id":"w2","name":"Live course"}]}', status));
      await settle(tester);
      expect(find.text('Saved course'), status == 500 ? findsOneWidget : findsNothing);
      expect(find.text('Live course'), status == 200 ? findsOneWidget : findsNothing);
      await close(tester);
    });
  }

  testWidgets('the Workspaces tab shows "offline" while listing saved '
      'workspaces', (tester) async {
    var online = true;
    final client = OfflineFallbackClient(
      MockClient((request) async {
        if (!online) throw http.ClientException('offline');
        if (request.url.path == '/api/v1/workspaces') {
          return http.Response(
            jsonEncode({'workspaces': [{'id': 'w1', 'name': 'Networks'}]}),
            200,
          );
        }
        if (request.url.path.endsWith('/members')) {
          return http.Response('{"members":[]}', 200);
        }
        return http.Response('{}', 404);
      }),
      cache: MemoryCache(),
    );
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1400) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkspaceScreen(
        service: WorkspaceService(client: client),
        clock: () => now,
      ),
    ));
    await settle(tester);
    expect(find.byKey(const Key('offline-badge')), findsNothing);

    online = false;
    final indicator =
        tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator).first);
    // ignore: unawaited_futures
    indicator.show();
    await settle(tester);
    await settle(tester);

    expect(find.text('Networks'), findsOneWidget);
    expect(find.byKey(const Key('offline-badge')), findsOneWidget);
    expect(find.text('Offline · showing what was saved 5 min ago'), findsOneWidget);

    online = true;
    await tester.tap(find.byKey(const Key('offline-retry')));
    await settle(tester);
    expect(find.byKey(const Key('offline-badge')), findsNothing);
    await close(tester);
  });
}
