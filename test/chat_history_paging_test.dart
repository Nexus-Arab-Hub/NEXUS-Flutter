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
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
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

const total = 200;

Future<Database> openSeededDb({
  int replySeq = 190,
  bool isGroup = false,
}) async {
  final db = await databaseFactoryFfi.openDatabase(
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
    'type': isGroup ? 'GROUP' : 'DIRECT',
    'title': 'Sara',
    'created_at': '2026-10-16T09:00:00Z',
  });
  final batch = db.batch();
  for (var seq = 1; seq <= total; seq++) {
    final at = DateTime.utc(2026, 10, 16, 9).add(Duration(minutes: seq));
    batch.insert('messages', {
      'local_id': 'm$seq',
      'conversation_id': 'c1',
      'sender_id': isGroup && seq >= 149 && seq <= 152
          ? 'sara'
          : seq.isEven
          ? 'me'
          : 'sara',
      'seq_id': seq,
      'text': 'message number $seq',
      // The seeded reply points far outside the newest page.
      if (seq == replySeq) 'reply_to_seq_id': 3,
      'status': 'DELIVERED',
      'created_at': at.toIso8601String(),
      'updated_at': at.toIso8601String(),
    });
  }
  batch.insert('messages', {
    'local_id': 'pending-1',
    'conversation_id': 'c1',
    'sender_id': 'me',
    'text': 'not sent yet',
    'status': 'PENDING',
    'created_at': '2026-10-17T09:00:00Z',
    'updated_at': '2026-10-17T09:00:00Z',
  });
  await batch.commit(noResult: true);
  return db;
}

ChatService offlineService(http.Client client) => ChatService(
  client: client,
  workspace: WorkspaceService(client: client),
  authSession: AuthSession(() async {}),
  connectivityFactory: () => OfflineConnectivity(),
  webSocketConnector: (url, headers) =>
      Future<WebSocket>.error(const SocketException('offline')),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() {
    ChatService.clearAllCachedIdentities(); // as when the app starts
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    UserAvatarCache.instance = UserAvatarCache(
      network: HangingAvatarNetwork(),
      store: NoStore(),
    );
  });

  group('MessagesDao.getMessagesPage', () {
    late Database db;
    setUp(() async => db = await openSeededDb());
    tearDown(() async => db.close());

    test(
      'newest page, then older pages, cover the history exactly once',
      () async {
        const dao = MessagesDao();
        final first = await dao.getMessagesPage(
          'c1',
          limit: 50,
          includeUnsequenced: true,
        );
        expect(first.rows.map((r) => r.seqId).take(50), [
          for (var s = 151; s <= 200; s++) s,
        ]);
        expect(first.rows.last.localId, 'pending-1', reason: 'pending last');
        expect(first.hasOlder, isTrue);

        final seen = <int>{
          for (final r in first.rows)
            if (r.seqId != null) r.seqId!,
        };
        var before = 151;
        var hasOlder = first.hasOlder;
        while (hasOlder) {
          final page = await dao.getMessagesPage(
            'c1',
            limit: 50,
            beforeSeqId: before,
          );
          expect(page.rows.every((r) => r.seqId != null), isTrue);
          for (final r in page.rows) {
            expect(
              seen.add(r.seqId!),
              isTrue,
              reason: 'no duplicate ${r.seqId}',
            );
          }
          before = page.rows.first.seqId!;
          hasOlder = page.hasOlder;
        }
        expect(seen, {for (var s = 1; s <= total; s++) s});
      },
    );

    test('fromSeqId loads everything down to a reply target', () async {
      const dao = MessagesDao();
      final page = await dao.getMessagesPage(
        'c1',
        beforeSeqId: 151,
        fromSeqId: 3,
      );
      expect(page.rows.first.seqId, 3);
      expect(page.rows.last.seqId, 150);
      expect(page.hasOlder, isTrue, reason: 'seq 1 and 2 remain');
    });
  });

  test('a page keeps reply quotes whose original is not on it', () async {
    final db = await openSeededDb();
    final service = offlineService(
      MockClient((_) async => http.Response('{}', 503)),
    );

    final page = await service.loadCachedMessagesPage('c1', limit: 50);
    final reply = page.messages.firstWhere((m) => m.seqId == 190);
    expect(reply.replyTo?.seqId, 3);
    expect(reply.replyTo?.text, 'message number 3');
    expect(page.floorSeqId, 151);
    expect(page.hasOlder, isTrue);
    expect(page.messages, hasLength(51), reason: '50 + the pending send');

    await service.dispose();
    await db.close();
  });

  for (final isGroup in [false, true]) {
    testWidgets('${isGroup ? 'group' : 'direct'} chat loads older pages without '
        'moving the visible messages', (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException) return;
        originalOnError?.call(details);
      };

      late Database db;
      late ChatService service;
      await tester.runAsync(() async {
        db = await openSeededDb(isGroup: isGroup);
        final hanging = MockClient((_) => Completer<http.Response>().future);
        service = offlineService(hanging);
      });

      final chat = ChatConversation(
        id: 'c1',
        name: 'Sara',
        avatarUrl: '',
        lastMessage: '',
        timestamp: DateTime(2026, 10, 16),
        unreadCount: 0,
        isOnline: false,
        type: isGroup ? ChatType.group : ChatType.direct,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ChatDetailScreen(chat: chat, service: service),
        ),
      );

      Future<void> settle(bool Function() done) async {
        for (var i = 0; i < 200 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      Finder textOf(String text, {bool skipOffstage = true}) =>
          find.text(text, findRichText: true, skipOffstage: skipOffstage);
      bool shows(String text) =>
          textOf(text, skipOffstage: false).evaluate().isNotEmpty;

      final scrollable = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      );
      final sliverList = find.descendant(
        of: scrollable,
        matching: find.byType(SliverList),
      );
      int? loadedRows() =>
          tester.widget<SliverList>(sliverList).delegate.estimatedChildCount;

      await settle(() => shows('not sent yet'));
      final state = tester.state<ScrollableState>(scrollable);
      final position = state.position;
      final firstPopulatedOffset = position.pixels;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final openedWithNewest = shows('not sent yet');
      final rowsAtOpen = loadedRows();

      tester.view.viewInsets = FakeViewPadding(
        bottom: 200.0 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      final offsetWithKeyboard = position.pixels;
      final newestWithKeyboard = shows('not sent yet');
      tester.view.resetViewInsets();
      await tester.pump();

      // Scroll to the top of the first page: the next page loads above it.
      // A message that is on screen must stay where it is when it arrives.
      var probe = '';
      double? probeTop;
      for (var step = 0; step < 5; step++) {
        // Enter the prefetch zone without jumping to the lazily estimated edge.
        position.jumpTo(
          position.maxScrollExtent - position.viewportDimension / 2,
        );
        await tester.pump();
        if (probe.isEmpty) {
          final viewport = tester.getRect(scrollable);
          for (var s = 151; s <= 200; s++) {
            final f = textOf('message number $s');
            if (f.evaluate().isNotEmpty &&
                viewport.contains(tester.getCenter(f))) {
              probe = 'message number $s';
              probeTop = tester.getTopLeft(f).dy;
              break;
            }
          }
        }
        await settle(() => loadedRows() != rowsAtOpen);
        if (loadedRows() != rowsAtOpen) break;
      }
      final probeTopAfter = probe.isEmpty || textOf(probe).evaluate().isEmpty
          ? null
          : tester.getTopLeft(textOf(probe)).dy;
      final loadedOlder = (loadedRows() ?? 0) > (rowsAtOpen ?? 0);
      final seam = find.byWidgetPredicate(
        (widget) =>
            widget is ConversationMessageBubble &&
            widget.message.localId == 'm151',
      );
      if (isGroup) {
        for (var i = 0; i < 10 && seam.evaluate().isEmpty; i++) {
          position.jumpTo(
            (position.pixels + 120).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
          await tester.pump();
        }
      }
      final seamRow = seam.evaluate().isEmpty
          ? null
          : tester.widget<ConversationMessageBubble>(seam);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await service.dispose();
        await db.close();
      });
      await tester.pump(const Duration(minutes: 2));
      FlutterError.onError = originalOnError;

      expect(openedWithNewest, isTrue, reason: 'newest messages on screen');
      expect(
        firstPopulatedOffset,
        0,
        reason: 'first populated frame is newest',
      );
      expect(
        offsetWithKeyboard,
        0,
        reason: 'opening the keyboard keeps the anchor',
      );
      expect(newestWithKeyboard, isTrue);
      expect(rowsAtOpen, 51, reason: 'only the newest page is loaded at open');
      expect(loadedOlder, isTrue, reason: 'scrolling up loads older history');
      expect(probe, isNotEmpty);
      if (isGroup) {
        expect(seamRow?.groupedWithPrevious, isTrue);
        expect(seamRow?.groupedWithNext, isTrue);
        expect(seamRow?.showSenderHeader, isFalse);
        expect(seamRow?.showSenderAvatar, isFalse);
      }
      expect(
        probeTopAfter,
        probeTop,
        reason: '"$probe" did not move when older messages were inserted',
      );
    });
  }

  testWidgets('tapping a quote whose original is outside the loaded page '
      'loads history down to it and shows it', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'com.llfbandit.record/messages',
      'dexterous.com/flutter/local_notifications',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };

    late Database db;
    late ChatService service;
    await tester.runAsync(() async {
      db = await openSeededDb(replySeq: 199);
      service = offlineService(
        MockClient((_) => Completer<http.Response>().future),
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ChatDetailScreen(
          chat: ChatConversation(
            id: 'c1',
            name: 'Sara',
            avatarUrl: '',
            lastMessage: '',
            timestamp: DateTime(2026, 10, 16),
            unreadCount: 0,
            isOnline: false,
            type: ChatType.direct,
          ),
          service: service,
        ),
      ),
    );

    Finder textOf(String text, {bool skipOffstage = true}) =>
        find.text(text, findRichText: true, skipOffstage: skipOffstage);
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    // The quote of m199 shows the text of m3, though m3 is not loaded.
    await settle(() => textOf('message number 199').evaluate().isNotEmpty);
    final quote = textOf('message number 3');
    await settle(() => quote.evaluate().isNotEmpty);
    final quoteShown = quote.evaluate().isNotEmpty;
    final m4LoadedBefore = textOf(
      'message number 4',
      skipOffstage: false,
    ).evaluate().isNotEmpty;

    if (quoteShown) {
      await Scrollable.ensureVisible(
        tester.element(quote.first),
        alignment: .5,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(quote.first, warnIfMissed: false);
    }
    // m4 is built only once history down to m3 is loaded and revealed.
    await settle(
      () =>
          textOf('message number 4', skipOffstage: false).evaluate().isNotEmpty,
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The quote in m199 plus the original m3 itself.
    final builtWithText3 = textOf(
      'message number 3',
      skipOffstage: false,
    ).evaluate().length;
    final quoteStillBuilt = textOf(
      'message number 199',
      skipOffstage: false,
    ).evaluate().isNotEmpty;
    final m4LoadedAfter = textOf(
      'message number 4',
      skipOffstage: false,
    ).evaluate().isNotEmpty;

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;

    expect(quoteShown, isTrue, reason: 'quote resolved from SQLite');
    expect(m4LoadedBefore, isFalse);
    expect(m4LoadedAfter, isTrue, reason: 'history loaded down to the reply');
    expect(
      builtWithText3,
      greaterThanOrEqualTo(quoteStillBuilt ? 2 : 1),
      reason: 'the original message itself is built',
    );
  });

  for (final readUpTo in [140, 196, 200]) {
    testWidgets('opening with my cursor at $readUpTo: '
        '${readUpTo == 200 ? 'all read, opens at the newest' : 'opens at the first unread under a divider'}', (
      tester,
    ) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException) return;
        originalOnError?.call(details);
      };

      late Database db;
      late ChatService service;
      await tester.runAsync(() async {
        db = await openSeededDb();
        await db.insert('conversation_members', {
          'conversation_id': 'c1',
          'user_id': 'me',
          'role': 'MEMBER',
          'joined_at': '2026-10-16T09:00:00Z',
          'last_read_seq_id': readUpTo,
        });
        service = offlineService(
          MockClient((_) => Completer<http.Response>().future),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ChatDetailScreen(
            chat: ChatConversation(
              id: 'c1',
              name: 'Sara',
              avatarUrl: '',
              lastMessage: '',
              timestamp: DateTime(2026, 10, 16),
              unreadCount: 0,
              isOnline: false,
              type: ChatType.direct,
            ),
            service: service,
          ),
        ),
      );

      Finder textOf(String text) => find.text(text, findRichText: true);
      final divider = find.byKey(const ValueKey('chat-unread-divider'));
      final firstUnread = 'message number ${readUpTo + 1}';
      for (var i = 0; i < 150; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (readUpTo == 200
            ? textOf('message number 199').evaluate().isNotEmpty
            : divider.evaluate().isNotEmpty &&
                  textOf(firstUnread).evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 300));

      final dividerShown = divider.evaluate().isNotEmpty;
      final dividerText = dividerShown
          ? (tester.widget<Text>(
              find.descendant(of: divider, matching: find.byType(Text)),
            )).data
          : null;
      final firstUnreadOnScreen = textOf(firstUnread).evaluate().isNotEmpty;
      final newestOnScreen = textOf('message number 199').evaluate().isNotEmpty;

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await service.dispose();
        await db.close();
      });
      await tester.pump(const Duration(minutes: 2));
      FlutterError.onError = originalOnError;

      if (readUpTo == 200) {
        expect(dividerShown, isFalse);
        expect(newestOnScreen, isTrue);
      } else {
        // Unread = Sara's (odd) messages after the cursor.
        final unread = [
          for (var s = readUpTo + 1; s <= total; s++)
            if (s.isOdd) s,
        ].length;
        expect(dividerShown, isTrue);
        expect(dividerText, '$unread unread messages');
        expect(firstUnreadOnScreen, isTrue, reason: firstUnread);
        if (readUpTo == 140) {
          // 60 messages later: the newest is not what opens.
          expect(newestOnScreen, isFalse);
        }
      }
    });
  }
}
