// Work the Chats list does while scrolling: avatars arriving mid-scroll
// update only their own rows, and the unread ring repaints only itself.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// 1x1 PNG.
final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class Offline implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Photos arrive a little after they are asked for (as from the network).
class SlowNetwork implements AvatarCacheNetwork {
  @override
  Future<String> fetchPhotoId(String userId) async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    return 'p-$userId';
  }

  @override
  Future<Uint8List> downloadPhoto(String photoId) async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    return Uint8List.fromList(png);
  }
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

  testWidgets('avatars arriving during a first scroll update only their '
      'rows: the list is never rebuilt, and every photo reaches its row',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    UserAvatarCache.instance =
        UserAvatarCache(network: SlowNetwork(), store: NoStore());
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
    late ChatService service;
    late Database db;
    await tester.runAsync(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: AppDatabase.schemaVersion,
            singleInstance: false,
            onConfigure: AppDatabase.configureConnection,
            onCreate: (db, v) => AppDatabase.createSchema(db),
          ));
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
      for (var c = 0; c < 40; c++) {
        final at = DateTime.utc(2026, 11, 22, 9).subtract(Duration(minutes: c));
        await db.insert('conversations', {
          'id': 'c$c', 'type': 'DIRECT', 'title': 'Classmate $c',
          'created_at': at.toIso8601String(),
        });
        for (final u in ['me', 'u$c']) {
          await db.insert('conversation_members', {
            'conversation_id': 'c$c', 'user_id': u, 'role': 'MEMBER',
            'joined_at': at.toIso8601String(),
          });
        }
        await db.insert('messages', {
          'local_id': 'c$c-m1', 'conversation_id': 'c$c', 'sender_id':
              c.isEven ? 'me' : 'u$c', 'seq_id': 1,
          'text': 'About the assignment $c', 'status': 'DELIVERED',
          'created_at': at.toIso8601String(), 'updated_at': at.toIso8601String(),
        });
      }
      final client = MockClient((r) => Completer<http.Response>().future);
      service = ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => Offline(),
        webSocketConnector: (u, h) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );
    });

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2280);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(service: service)),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    final counts = <String, int>{};
    var screenBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      final name = element.widget.runtimeType.toString();
      counts[name] = (counts[name] ?? 0) + 1;
      if (name.startsWith('FutureBuilder')) screenBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    // First pass down the list: rows (and their photo requests) come in.
    final gesture = await tester.startGesture(const Offset(200, 600));
    const frames = 40;
    for (var i = 0; i < frames; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    debugOnRebuildDirtyWidget = null;

    expect(screenBuilds, 0,
        reason: 'a photo arriving used to rebuild (and re-sort) the list');
    // Rows rebuild only as their own photo lands: well under one a frame
    // (all visible rows were rebuilt per photo before: ~4.4 a frame).
    expect((counts['ChatListItem'] ?? 0) / frames, lessThan(1));
    // The touched row's glass highlight stops following a scrolling finger
    // (it rebuilt that card on every move event).
    expect((counts['GlassSurface'] ?? 0) / frames, lessThan(1));

    // Every direct chat now on screen shows its photo.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final rows = tester.widgetList<ChatListItem>(find.byType(ChatListItem));
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(row.photo, isNotNull, reason: 'photo for ${row.chat.id}');
    }

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 5));
  });

  testWidgets('the spinning unread ring is its own layer and rebuilds '
      'nothing per frame', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: NexusAvatarRing(size: 52, child: const SizedBox()),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    final ring = find.byType(NexusAvatarRing);
    final spin = find.descendant(
      of: ring,
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter != null,
      ),
    );
    expect(spin, findsOneWidget);
    // The closest repaint boundary above the spin is inside the ring, so a
    // frame of the spin repaints only the ring, not the row around it.
    final boundary =
        find.ancestor(of: spin, matching: find.byType(RepaintBoundary)).first;
    expect(find.descendant(of: ring, matching: boundary), findsOneWidget);

    // Spinning: frames keep coming, but nothing in the ring is rebuilt.
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      var inRing = false;
      element.visitAncestorElements((a) {
        if (a.widget is NexusAvatarRing) inRing = true;
        return !inRing;
      });
      if (inRing || element.widget is NexusAvatarRing) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (var i = 0; i < 30; i++) {
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect(rebuilds, 0);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with reduced motion the ring stands still and asks for no '
      'frames', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: Center(
            child: NexusAvatarRing(size: 52, child: const SizedBox()),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
