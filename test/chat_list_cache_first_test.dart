import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/people_directory.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OfflineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

class HangingAvatarNetwork implements AvatarCacheNetwork {
  @override
  Future<String> fetchPhotoId(String userId) => Completer<String>().future;
  @override
  Future<Uint8List> downloadPhoto(String photoId) =>
      Completer<Uint8List>().future;
}

class NoStore implements AvatarCacheStore {
  @override
  Future<String?> readPhotoId(String userId) async => null;
  @override
  Future<void> writePhotoId(String userId, String photoId) async {}
  @override
  Future<Uint8List?> readPhoto(String photoId) async => null;
  @override
  Future<void> writePhoto(String photoId, Uint8List bytes) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late List<String> requests;

  Future<void> openDb() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        singleInstance: false,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'me');
    await db.insert('conversations', {
      'id': 'c1',
      'type': 'DIRECT',
      'title': 'Sara Cached',
      'created_at': '2026-10-16T09:00:00Z',
    });
    await db.insert('messages', {
      'local_id': 'm1',
      'conversation_id': 'c1',
      'sender_id': 'sara',
      'seq_id': 1,
      'text': 'see you tomorrow',
      'status': 'DELIVERED',
      'created_at': '2026-10-16T09:00:01Z',
      'updated_at': '2026-10-16T09:00:01Z',
    });
  }

  ChatService serviceWith(http.Client client) => ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    requests = [];
    UserAvatarCache.instance =
        UserAvatarCache(network: HangingAvatarNetwork(), store: NoStore());
  });

  group('ChatService.fetchChats', () {
    test('concurrent callers (list, tab dot, frame handlers) share ONE '
        'refresh', () async {
      await openDb();
      final gate = Completer<void>();
      final service = serviceWith(MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        await gate.future;
        if (request.url.path.endsWith('/conversations')) {
          return http.Response(
            jsonEncode({
              'conversations': [
                {'id': 'c1', 'type': 'DIRECT', 'title': 'Sara', 'members': []},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'users': []}), 200);
      }));

      final calls = [for (var i = 0; i < 4; i++) service.fetchChats()];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete();
      final results = await Future.wait(calls);

      expect(
        requests.where((r) => r == 'GET /api/v1/conversations'),
        hasLength(1),
      );
      expect(results.map((r) => r.conversations.single.id), everyElement('c1'));
      expect(service.lastChatsFetchAt, isNotNull);

      // A later call (not overlapping) asks again.
      await service.fetchChats();
      expect(
        requests.where((r) => r == 'GET /api/v1/conversations'),
        hasLength(2),
      );

      await service.dispose();
      await db.close();
    });

    test('a failed server refresh does not count as fresh', () async {
      await openDb();
      final service = serviceWith(MockClient((request) async {
        return http.Response('{}', 503);
      }));

      // The screen catches this and keeps the cached list.
      await expectLater(service.fetchChats(), throwsA(isA<ChatServiceException>()));
      expect(service.lastChatsFetchAt, isNull);

      await service.dispose();
      await db.close();
    });

    test('the tab-bar unread check is local: no network request', () async {
      await openDb();
      final service = serviceWith(MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        return http.Response('{}', 200);
      }));

      await service.refreshUnreadIndicator();
      expect(requests, isEmpty);

      await service.dispose();
      await db.close();
    });
  });

  testWidgets('the cached chat list shows while the server never answers', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800); // a phone: one pane
    addTearDown(tester.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    late ChatService service;

    await tester.runAsync(() async {
      await openDb();
      final hanging = MockClient((request) {
        requests.add('${request.method} ${request.url.path}');
        return Completer<http.Response>().future;
      });
      service = serviceWith(hanging);
    });

    await tester.runAsync(() async {
      for (var i = 0; i < 200; i++) {
        await db.insert('conversations', {
          'id': 'extra-$i', 'type': 'DIRECT', 'title': 'Extra $i',
          'created_at': '2020-01-01T00:00:00Z',
        });
      }
    });
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        extendBody: true,
        body: ChatScreen(service: service, useParentBackdrop: true),
        bottomNavigationBar: SafeArea(
          child: ChatTabBar(page: 2, selectedIndex: 2, onTap: (_) {}),
        ),
      ),
    ));

    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Sara Cached').evaluate().isNotEmpty) break;
    }

    expect(find.text('Extra 199'), findsNothing,
        reason: 'offscreen rows should not be built eagerly');
    final shownName = find.text('Sara Cached').evaluate().length;
    final shownPreview =
        find.textContaining('see you tomorrow').evaluate().length;
    final spinners = find.byType(CircularProgressIndicator).evaluate().length;
    final fetchPending = requests.contains('GET /api/v1/conversations');
    final newChatBottom = tester
        // The labelled "New chat" button (redesign N7) replaced the icon
        // button with the "New Conversation" tooltip.
        .getBottomRight(find.bySemanticsLabel('New Conversation'))
        .dy;
    final tabBarTop = tester.getTopLeft(find.byType(ChatTabBar)).dy;

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));

    expect(shownName, 1, reason: 'cached conversation painted');
    expect(shownPreview, 1, reason: 'cached last-message preview painted');
    expect(spinners, 0, reason: 'no full-screen spinner over cached chats');
    expect(fetchPending, isTrue, reason: 'the server refresh was still running');
    expect(newChatBottom, lessThan(tabBarTop),
        reason: 'the entire new-chat button is above the navigation bar');
  });

  // Round 4 (H7): Chats search also finds classmates you have never
  // messaged, under "People", one tap from a chat with them.
  testWidgets('search lists matching classmates under People', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    PeopleDirectory.instance.seed(const [
      ChatUserSummary(
          id: 'u-lina', displayName: 'Lina Saleh', roleHint: 'Linear Algebra'),
      ChatUserSummary(id: 'u-omar', displayName: 'Omar Haddad'),
    ]);
    addTearDown(PeopleDirectory.instance.clear);
    late ChatService service;
    await tester.runAsync(() async {
      await openDb();
      service = serviceWith(MockClient(
          (request) => Completer<http.Response>().future));
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(service: service)),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Sara Cached').evaluate().isNotEmpty) break;
    }

    await tester.enterText(find.byType(TextField).first, 'lin');
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    final section = find.byKey(const ValueKey('chat-search-people')).evaluate().length;
    final lina = find.byKey(const ValueKey('chat-search-person-u-lina')).evaluate().length;
    final omar = find.text('Omar Haddad').evaluate().length;
    final noMatchCard = find.text('No conversations found').evaluate().length;

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));

    expect(section, 1);
    expect(lina, 1);
    expect(omar, 0, reason: 'does not match "lin"');
    expect(noMatchCard, 0,
        reason: 'no "nothing found" card when a person matches');
  });

  // Round 5: on a wide window the conversation opens beside the list (two
  // panes); the list stays and marks the open chat as selected.
  testWidgets('desktop: a chat opens beside the list, which stays', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    // Opening a conversation creates the voice recorder and player.
    for (final name in const [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'com.llfbandit.record/messages',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    // Audio event streams and the documents folder have no test platform.
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final e = details.exception;
      if (e is MissingPluginException ||
          e.runtimeType.toString() == 'MissingPlatformDirectoryException') {
        return;
      }
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ChatService service;
    await tester.runAsync(() async {
      await openDb();
      service = serviceWith(
          MockClient((request) => Completer<http.Response>().future));
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(service: service)),
    ));
    Future<void> real() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await real();
    final placeholder = find.text('Pick a conversation').evaluate().length;
    await tester.tap(find.byType(ChatListItem).first);
    await real();

    final detail = find.byType(ChatDetailScreen).evaluate().length;
    final listStill = find.byType(ChatListItem).evaluate().isNotEmpty;
    final selected = tester
        .widgetList<ChatListItem>(find.byType(ChatListItem))
        .where((r) => r.selected)
        .map((r) => r.chat.id)
        .toList();
    final routes = find.byType(ChatScreen).evaluate().length;
    final noBack = find.byTooltip('Back').evaluate().isEmpty;

    await tester.pumpWidget(const SizedBox());
    await real(); // let the conversation's cache reads finish first
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));

    expect(placeholder, 1, reason: 'right pane invites a choice first');
    expect(detail, 1);
    expect(listStill, isTrue);
    expect(routes, 1);
    expect(selected, ['c1']);
    expect(noBack, isTrue, reason: 'no Back button inside the pane');
  });

  for (final (size, panes) in const [
    (Size(720, 1100), 2),
    (Size(1024, 768), 2),
    (Size(700, 1000), 1),
    (Size(900, 400), 1), // a phone on its side
  ]) {
    testWidgets('${size.width.round()}x${size.height.round()}: $panes pane(s)', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    // Opening a conversation creates the voice recorder and player.
    for (final name in const [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'com.llfbandit.record/messages',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    // Audio event streams and the documents folder have no test platform.
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final e = details.exception;
      if (e is MissingPluginException ||
          e.runtimeType.toString() == 'MissingPlatformDirectoryException') {
        return;
      }
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ChatService service;
    await tester.runAsync(() async {
      await openDb();
      service = serviceWith(
          MockClient((request) => Completer<http.Response>().future));
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        // As in the app: the page runs under the tab bar.
        extendBody: true,
        bottomNavigationBar: const SizedBox(height: 70),
        body: ChatScreen(service: service),
      ),
    ));
    Future<void> real() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await real();
    // The title is one word: large text must not break it into two lines.
    final title = find.text('Chats').first;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    final large = tester.getRect(title);
    final titleLines = tester
        .renderObject<RenderParagraph>(
          find.descendant(of: title, matching: find.byType(RichText)),
        )
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 5),
        )
        .length;
    final beside = tester.getRect(find.byTooltip('Notifications'));
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pump();

    final placeholder = find.text('Pick a conversation').evaluate().length;
    double? bubbleRoom;
    double? composerBottom;
    if (panes == 2) {
      await tester.tap(find.byType(ChatListItem).first);
      await real();
      final pane = find.byType(ChatDetailScreen);
      bubbleRoom =
          MediaQuery.sizeOf(tester.element(pane)).width -
          tester.getSize(pane).width;
      composerBottom = tester
          .getRect(
            find.descendant(of: pane, matching: find.byType(TextField)).last,
          )
          .bottom;
    }

    await tester.pumpWidget(const SizedBox());
    await real();
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));

    expect(titleLines, 1);
    expect(large.right, lessThanOrEqualTo(beside.left));
    expect(placeholder, panes - 1);
    if (panes == 2) {
      expect(bubbleRoom, 0, reason: 'bubbles are sized by the pane');
      expect(composerBottom, lessThanOrEqualTo(size.height - 70));
    }
  });
  }
}
