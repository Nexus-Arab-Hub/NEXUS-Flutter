import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/utils/open_file.dart';
import 'package:open_filex/open_filex.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_draft_store.dart';
import 'package:nexus/services/chat_list_marks.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/utils/date_formatting.dart';
import 'package:nexus/widgets/message_entrance.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:nexus/widgets/sticker_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'attachment_outbox_test.dart' show FakeBackend, FakeSocket, jwtFor;

class Network implements ConnectivitySource {
  Network(this.online);
  final bool online;
  @override
  Future<bool> isOnline() async => online;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Answers each sync with "nothing new".
class ServerSocket extends FakeSocket {
  ServerSocket(super.sent);
  @override
  void add(dynamic data) {
    super.add(data);
    if (sent.last['type'] == 'SYNC_CONVERSATION') {
      receive({'type': 'BATCH_PUSH', 'messages': [], 'has_more': false});
    }
  }
}

double contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + .05) / (l[0] + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shared media: the last week stays "Recent" over a new month', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final now = DateTime(2027, 1, 1, 9);
    String section(DateTime date) => mediaDateSection(date, l10n, now: now);
    expect(section(DateTime(2027, 1, 1, 8)), l10n.recent);
    expect(section(DateTime(2026, 12, 31, 23)), l10n.recent);
    expect(section(DateTime(2026, 12, 25)), l10n.recent);
    expect(section(DateTime(2026, 12, 24, 23)), 'December 2026');
    final late = DateTime(2026, 12, 23);
    expect(
      mediaDateSection(DateTime(2026, 12, 2), l10n, now: late),
      l10n.thisMonth,
    );
    expect(
      mediaDateSection(DateTime(2025, 12, 2), l10n, now: late),
      'December 2025',
    );
  });
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final ar = lookupAppLocalizations(const Locale('ar'));
  final en = lookupAppLocalizations(const Locale('en'));

  Widget app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  group('dates inside a chat', () {
    setUpAll(() async {
      await initializeDateFormatting('ar');
      await initializeDateFormatting('en');
    });
    final now = DateTime(2026, 12, 22, 9);

    test('Arabic', () {
      expect(formatChatDay(DateTime(2026, 12, 22), ar, now: now), ar.today);
      expect(
        formatChatDay(DateTime(2026, 12, 21, 23), ar, now: now),
        ar.timeYesterday,
      );
      expect(formatChatDay(DateTime(2026, 12, 18), ar, now: now), 'الجمعة');
      expect(formatChatDay(DateTime(2026, 11, 3), ar, now: now), '3 نوفمبر');
      expect(formatMonthYear(DateTime(2026, 11), 'ar'), 'نوفمبر 2026');
    });

    test('English', () {
      expect(formatChatDay(DateTime(2026, 12, 18), en, now: now), 'Friday');
      expect(formatChatDay(DateTime(2026, 11, 3), en, now: now), 'Nov 3');
      expect(formatChatDay(DateTime(2025, 11, 3), en, now: now), 'Nov 3, 2025');
      expect(formatMediaDate(DateTime(2026, 11, 3), en, now: now), 'Nov 3, 2026');
    });
  });

  test('chat errors follow the app language', () async {
    AppLocaleController.locale.value = const Locale('ar');
    addTearDown(() => AppLocaleController.locale.value = null);
    final backend = FakeBackend();
    final chat = ChatService(
      client: backend.client,
      workspace: WorkspaceService(client: backend.client),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => Network(false),
      webSocketConnector: (_, _) async => throw const SocketException('x'),
    );
    addTearDown(chat.dispose);
    await expectLater(
      chat.uploadConversationAsset(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: 'a.png',
        mimeType: 'image/png',
        bytes: const [],
      ),
      throwsA(
        isA<ChatServiceException>().having(
          (e) => e.message,
          'message',
          ar.chatFileEmpty,
        ),
      ),
    );
  });

  for (final dark in [true, false]) {
    testWidgets('"Not sent" can be read, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      final palette = dark ? NexusPalette.night : NexusPalette.light;
      await tester.pumpWidget(
        app(
          NexusScope(
            palette: palette,
            child: Scaffold(
              body: ConversationMessageBubble(
                message: ChatMessage(
                  localId: 'm',
                  conversationId: 'c1',
                  senderId: 'me',
                  senderName: 'Me',
                  isMe: true,
                  kind: ChatMessageKind.text,
                  text: 'hello',
                  status: ChatMessageStatus.failed,
                  createdAt: DateTime(2026, 12, 1),
                ),
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                onPlayVoice: (_) {},
              ),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(find.text(en.notSent));
      expect(
        contrast(text.style!.color!, palette.ground),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  group('the streak over a clock change', () {
    // Egypt: 24 April 2026 has 23 hours, 29 October 25. Elsewhere these are
    // plain days, and the counts are the same.
    setUp(() => SharedPreferences.setMockInitialValues({}));

    for (final (name, month, day) in [
      ('April', 4, 27),
      ('October', 10, 31),
    ]) {
      final today = DateTime(2026, month, day, 9);
      List<DateTime> last(int days, {int skip = 0}) => [
        for (var i = skip; i < days; i++) DateTime(2026, month, day - i, 23, 30),
      ];

      test('$name: every day counts once', () {
        ChatStreakStore.update('dst-$name', last(10), now: today);
        expect(ChatStreakStore.streakFor('dst-$name', now: today), 10);
        // Only the newest days are loaded: the remembered ones still count.
        final next = DateTime(2026, month, day + 1, 9);
        ChatStreakStore.update('dst-$name', [
          next,
          ...last(6),
        ], now: next);
        expect(ChatStreakStore.streakFor('dst-$name', now: next), 11);
      });

      test('$name: a missed day ends it', () {
        final id = 'missed-$name';
        for (var d = day - 5; d <= day; d++) {
          final now = DateTime(2026, month, d, 0, 30);
          ChatStreakStore.update(id, [
            for (var i = 0; i < 3; i++) DateTime(2026, month, d - i, 12),
          ], now: now);
          int on(int days) => ChatStreakStore.streakFor(
            id,
            now: DateTime(2026, month, d + days, 1, 30),
          );
          expect(on(1), greaterThan(0), reason: 'day $d, the day after');
          expect(on(2), 0, reason: 'day $d, two days after');
        }
      });
    }
  });

  testWidgets('the list shows a draft instead of the last message', (
    tester,
  ) async {
    Widget row({String? draft}) => app(
      Scaffold(
        body: ChatListItem(
          chat: ChatConversation(
            id: 'c1',
            name: 'Sara',
            avatarUrl: '',
            lastMessage: 'see you',
            timestamp: DateTime(2026, 12, 1),
            unreadCount: 0,
            isOnline: false,
            type: ChatType.direct,
          ),
          onTap: () {},
          draft: draft,
        ),
      ),
    );
    await tester.pumpWidget(row(draft: 'half a thought'));
    expect(find.text('Draft:'), findsOneWidget);
    expect(
      find.textContaining('half a thought', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('see you', findRichText: true), findsNothing);
    await tester.pumpWidget(row());
    expect(find.text('Draft:'), findsNothing);
    expect(find.textContaining('see you', findRichText: true), findsOneWidget);
  });

  test('drafts belong to one account and survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    ChatDraftStore.clearMemory();
    await ChatDraftStore.save('me', 'c1', 'for Sara');
    await ChatDraftStore.ensureLoaded('someone-else');
    expect(ChatDraftStore.of('c1'), '');
    ChatDraftStore.clearMemory();
    await ChatDraftStore.ensureLoaded('me');
    expect(ChatDraftStore.of('c1'), 'for Sara');
    await ChatDraftStore.save('me', 'c1', '  ');
    ChatDraftStore.clearMemory();
    await ChatDraftStore.ensureLoaded('me');
    expect(ChatDraftStore.of('c1'), '');
  });

  group('the open chat', () {
    late Database db;
    late ChatService chat;
    late List<Map<String, dynamic>> frames;
    late ServerSocket socket;

    Future<void> start({
      int messages = 3,
      int readUpTo = 0,
      bool online = true,
      bool mine = false,
      bool daily = false,
      http.Client? server,
    }) async {
      SharedPreferences.setMockInitialValues({});
      ChatDraftStore.clearMemory();
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      final today = DateTime.now();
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
      // A group: read marks are sent whatever the privacy setting.
      await db.insert('conversations', {
        'id': 'c1',
        'type': 'GROUP',
        'title': 'Class',
        'created_at': '2026-10-16T09:00:00Z',
      });
      for (final id in ['me', 'sara']) {
        await db.insert('conversation_members', {
          'conversation_id': 'c1',
          'user_id': id,
          'role': 'MEMBER',
          'last_read_seq_id': id == 'me' ? readUpTo : 0,
          'last_synced_seq_id': 0,
          'joined_at': '2026-10-16T09:00:00Z',
        });
      }
      for (var seq = 1; seq <= messages; seq++) {
        final at =
            (daily
                    // Calendar days: 24-hour steps put two messages on one
                    // day when the clocks changed in between.
                    ? DateTime(
                        today.year,
                        today.month,
                        today.day - (messages - seq),
                        0,
                        1,
                      ).toUtc()
                    : DateTime.utc(2026, 10, 16, 9, 0, seq))
                .toIso8601String();
        await db.insert('messages', {
          'local_id': 'm$seq',
          'conversation_id': 'c1',
          'sender_id': mine ? 'me' : 'sara',
          'seq_id': seq,
          'text': 'message $seq',
          'status': mine ? 'SENT' : 'DELIVERED',
          'created_at': at,
          'updated_at': at,
        });
      }
      frames = [];
      final client = server ?? FakeBackend().client;
      chat = ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => Network(online),
        webSocketConnector: (_, _) async => online
            ? socket = ServerSocket(frames)
            : throw const SocketException('offline'),
      );
    }

    Future<void> stop() async {
      await chat.dispose();
      await db.close();
    }

    Future<void> settle(WidgetTester tester, [int steps = 25]) async {
      for (var i = 0; i < steps; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> open(WidgetTester tester, {int unread = 0}) async {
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
      await tester.pumpWidget(
        app(
          ChatDetailScreen(
            service: chat,
            chat: ChatConversation(
              id: 'c1',
              name: 'Class',
              avatarUrl: '',
              lastMessage: '',
              timestamp: DateTime(2026, 10, 16),
              unreadCount: unread,
              isOnline: false,
              type: ChatType.group,
            ),
          ),
        ),
      );
      await settle(tester);
    }

    /// Runs [body] with the noise of missing audio plugins filtered out.
    void screenTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        final original = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details.exception is MissingPluginException) return;
          original?.call(details);
        };
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(stop);
          await settle(tester, 4);
          FlutterError.onError = original;
        }
      });
    }

    int read() => [
      0,
      for (final f in frames)
        if (f['type'] == 'ACK_READ') f['last_read_seq_id'] as int,
    ].reduce(math.max);

    void arrives(int seq) => socket.receive({
      'type': 'PUSH_MESSAGE',
      'message': {
        'local_id': 'm$seq',
        'conversation_id': 'c1',
        'sender_id': 'sara',
        'seq_id': seq,
        'text': 'message $seq',
      },
    });

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    screenTest('ticks follow a read receipt', (tester) async {
      await tester.runAsync(() => start(messages: 4, readUpTo: 4, mine: true));
      await open(tester);
      Map<int?, ChatMessageStatus> ticks() => {
        for (final bubble in tester.widgetList<ConversationMessageBubble>(
          find.byType(ConversationMessageBubble),
        ))
          bubble.message.seqId: bubble.message.status,
      };
      expect(ticks().values.toSet(), {ChatMessageStatus.sent});

      socket.receive({
        'type': 'MESSAGE_READ',
        'conversation_id': 'c1',
        'sender_id': 'sara',
        'seq_id': 3,
      });
      await settle(tester);
      expect(ticks(), {
        1: ChatMessageStatus.read,
        2: ChatMessageStatus.read,
        3: ChatMessageStatus.read,
        4: ChatMessageStatus.sent,
      });
    });

    /// How many messages were drawn again while [body] ran.
    Future<int> redrawn(Future<void> Function() body) async {
      var count = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (builtOnce && element.widget is ConversationMessageBubble) count++;
      };
      try {
        await body();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      return count;
    }

    screenTest('a taller message box and scrolling redraw no message', (
      tester,
    ) async {
      await tester.runAsync(
        () => start(messages: 40, readUpTo: 40),
      );
      await open(tester);
      final before = tester.getBottomLeft(
        find.byWidgetPredicate(
          (w) => w is ConversationMessageBubble && w.message.seqId == 40,
        ),
      );
      expect(
        await redrawn(() async {
          await tester.enterText(find.byType(TextField), 'one\ntwo\nthree');
          await settle(tester, 6);
        }),
        0,
      );
      // The newest message still moved up, clear of the box.
      final after = tester.getBottomLeft(
        find.byWidgetPredicate(
          (w) => w is ConversationMessageBubble && w.message.seqId == 40,
        ),
      );
      expect(after.dy, lessThan(before.dy - 20));

      double jump() => tester
          .widget<AnimatedScale>(
            find.ancestor(
              of: find.byKey(const ValueKey('jump-to-latest')),
              matching: find.byType(AnimatedScale),
            ).last,
          )
          .scale;
      double day() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byKey(const ValueKey('floating-day')),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      expect((jump(), day()), (0, 0));
      var dayShown = false;
      expect(
        await redrawn(() async {
          for (var i = 0; i < 40; i++) {
            position(tester).jumpTo(position(tester).pixels + 12);
            await tester.pump(const Duration(milliseconds: 16));
            dayShown |= day() == 1;
          }
        }),
        0,
      );
      expect(jump(), 1);
      expect(dayShown, isTrue);
      await settle(tester, 40);
      expect(day(), 0, reason: 'the day goes once scrolling stops');
    });

    screenTest('a received message grows into place at the end of the chat', (
      tester,
    ) async {
      await tester.runAsync(() => start(messages: 40, readUpTo: 40));
      await open(tester);
      Finder entrance(int seq) => find.ancestor(
        of: find.byWidgetPredicate(
          (w) => w is ConversationMessageBubble && w.message.seqId == seq,
        ),
        matching: find.byType(MessageEntrance),
      );
      Future<void> shown(int seq) async {
        for (var i = 0; i < 60 && entrance(seq).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 5));
        }
        await tester.pump(const Duration(milliseconds: 20));
      }

      arrives(41);
      await shown(41);
      final early = tester.getSize(entrance(41)).height;
      await settle(tester);
      final whole = tester.getSize(entrance(41)).height;
      expect(early, lessThan(whole));
      expect(read(), 41);

      // Someone reading older messages stays where they are.
      position(tester).jumpTo(400);
      await settle(tester);
      final place = position(tester).pixels;
      arrives(42);
      await settle(tester);
      position(tester).jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(place, greaterThan(300));
      expect(
        tester.getSize(entrance(42)).height,
        moreOrLessEquals(whole, epsilon: 30),
        reason: 'it was already there: nothing to play',
      );
    });

    screenTest('a new message has its sender\'s name at once', (tester) async {
      final server = MockClient((request) async {
        if (request.url.path.contains('users')) {
          return http.Response(
            jsonEncode({
              'users': [
                {'id': 'sara', 'username': 'sara', 'display_name': 'Sara'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 503);
      });
      await tester.runAsync(() async {
        await start(messages: 3, readUpTo: 3, server: server);
        await db.insert('users', {
          'id': 'sara',
          'display_name': 'Sara',
          'fetched_at': DateTime.now().toUtc().toIso8601String(),
        });
      });
      await open(tester);
      ChatMessage? of(int seq) => tester
          .widgetList<ConversationMessageBubble>(
            find.byType(ConversationMessageBubble),
          )
          .map((b) => b.message)
          .where((m) => m.seqId == seq)
          .firstOrNull;
      expect(of(3)?.senderName, 'Sara');
      arrives(4);
      for (var i = 0; i < 40 && of(4) == null; i++) {
        await settle(tester, 1);
      }
      expect(of(4)?.senderName, 'Sara', reason: 'on its very first frame');
      await settle(tester, 30); // its notification timer
    });

    Future<void> openList(WidgetTester tester) async {
      ChatListMarks.clearMemory();
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(400, 900) * 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(Scaffold(body: ChatScreen(service: chat))));
      await settle(tester, 60);
    }

    ChatListItem row(WidgetTester tester, String id) =>
        tester.widget<ChatListItem>(
          find.descendant(
            of: find.byKey(ValueKey(id)),
            matching: find.byType(ChatListItem),
            matchRoot: true,
          ),
        );

    screenTest('list: a message that arrives twice counts once, and reading '
        'clears it', (tester) async {
      await tester.runAsync(() => start(messages: 3, readUpTo: 3));
      await openList(tester);
      expect(row(tester, 'c1').chat.unreadCount, 0);
      arrives(4);
      await settle(tester);
      arrives(4);
      await settle(tester);
      expect(row(tester, 'c1').chat.unreadCount, 1);
      expect(row(tester, 'c1').chat.lastMessageSenderId, 'sara');

      await tester.runAsync(() => chat.markAllRead('c1'));
      await settle(tester);
      expect(row(tester, 'c1').chat.unreadCount, 0);
      expect(read(), 4);
    });

    screenTest('list: offline is a small line above the saved chats', (
      tester,
    ) async {
      final server = MockClient((_) async => http.Response('{}', 503));
      await tester.runAsync(() => start(messages: 3, server: server));
      await openList(tester);
      final line = find.byKey(const ValueKey('chats-offline'));
      final words = find.descendant(
        of: line,
        matching: find.text('You’re offline. Showing saved chats.'),
      );
      expect(words, findsOneWidget);
      // Only the words: no box around them. (The test font is wider than the
      // app's, so they may wrap here.)
      expect(tester.getSize(line).height, tester.getSize(words).height);
      expect(tester.widget<Text>(words).style!.fontSize, 12);
      expect(row(tester, 'c1').chat.name, 'Class');
    });

    screenTest('list: a server failure is told in words, not a code', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start();
        for (final table in ['messages', 'conversation_members', 'conversations']) {
          await db.delete(table);
        }
      });
      await openList(tester);
      expect(find.text(en.couldNotLoadChats), findsOneWidget);
      expect(find.text(en.errorServer), findsOneWidget);
      expect(find.textContaining('503'), findsNothing);
    });

    screenTest('chat: a photo has its shape, and a video its length, before '
        'they download', (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(400, 1400) * 2;
      addTearDown(tester.view.reset);
      final never = Completer<http.Response>();
      Map<String, Object> asset(String id) => switch (id) {
        'upright' => {
          'original_filename': 'a.jpg',
          'mime_type': 'image/jpeg',
          'metadata': {
            'image': {'width': 300, 'height': 400},
          },
        },
        'old' => {'original_filename': 'b.jpg', 'mime_type': 'image/jpeg'},
        _ => {
          'original_filename': 'c.mp4',
          'mime_type': 'video/mp4',
          'metadata': {
            'video': {'width': 1080, 'height': 1920, 'duration_ms': '75000'},
          },
        },
      };
      final server = MockClient((request) async {
        if (request.url.path.endsWith('/conversations/download')) {
          final id = (jsonDecode(request.body) as Map)['asset_id'] as String;
          return http.Response(
            jsonEncode({
              'asset': {'id': id, 'size_bytes': '900', ...asset(id)},
              'download_url': 'https://files.example.test/$id',
            }),
            200,
          );
        }
        if (request.url.host == 'files.example.test') return never.future;
        return http.Response('{}', 503);
      });
      await tester.runAsync(
        () => start(messages: 2, readUpTo: 2, server: server),
      );
      await open(tester);
      for (final (seq, id) in [(3, 'old'), (4, 'upright'), (5, 'video')]) {
        socket.receive({
          'type': 'PUSH_MESSAGE',
          'message': {
            'local_id': 'm$seq',
            'conversation_id': 'c1',
            'sender_id': 'sara',
            'seq_id': seq,
            'text': '',
            'asset_id': id,
          },
        });
        await settle(tester);
      }
      double height(int seq) => tester
          .getSize(
            find.byWidgetPredicate(
              (w) => w is ConversationMessageBubble && w.message.seqId == seq,
            ),
          )
          .height;
      expect(height(4), greaterThan(height(3) + 100));
      expect(find.textContaining('1:15'), findsOneWidget);
      expect(
        (await tester.runAsync(
          () => db.query('messages', where: 'seq_id = 5'),
        ))!.single['duration_ms'],
        75000,
      );
      never.complete(http.Response('', 404));
      await settle(tester, 6);
    });

    screenTest('chat: tapping a file no app can open says so', (tester) async {
      final file = File('${Directory.systemTemp.path}/nexus_open_test.docx');
      addTearDown(() {
        fileOpener = OpenFilex.open;
        if (file.existsSync()) file.deleteSync();
      });
      final opened = <String>[];
      fileOpener = (path) async {
        opened.add(path);
        return OpenResult(type: ResultType.noAppToOpen, message: 'raw');
      };
      await tester.runAsync(() async {
        file.writeAsStringSync('x');
        await start(messages: 3, readUpTo: 3);
        await db.insert('asset_cache', {
          'asset_id': 'doc1',
          'file_name': 'plan.docx',
          'mime_type':
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'size_bytes': 1,
          'download_state': 'DOWNLOADED',
          'local_path': file.path,
        });
        await db.update(
          'messages',
          {'asset_id': 'doc1', 'text': ''},
          where: 'seq_id = 3',
        );
      });
      await open(tester);
      await tester.tap(find.textContaining('plan', findRichText: true).last);
      await settle(tester);
      expect(opened, [file.path]);
      expect(find.text(en.noAppToOpenFile), findsOneWidget);
    });

    screenTest('list: the Groups number counts groups with something new', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start(messages: 3, readUpTo: 1);
        await db.insert('conversations', {
          'id': 'c2',
          'type': 'GROUP',
          'title': 'Quiet',
          'created_at': '2026-10-01T09:00:00Z',
        });
        await db.insert('conversation_members', {
          'conversation_id': 'c2',
          'user_id': 'me',
          'role': 'MEMBER',
          'joined_at': '2026-10-01T09:00:00Z',
        });
      });
      await openList(tester);
      expect(
        tester
            .widget<NexusSegmentedTabs>(
              find.byKey(const ValueKey('chat-filters')),
            )
            .counts,
        [0, 1, 1],
      );
    });

    screenTest('list: the loading rows are as tall as the chats', (
      tester,
    ) async {
      await tester.runAsync(() => start(messages: 1));
      await openList(tester);
      final rowHeight = tester.getSize(find.byKey(const ValueKey('c1'))).height;
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: SingleChildScrollView(child: NexusListSkeleton.chats()),
          ),
        ),
      );
      final rows = tester
          .widgetList(
            find.descendant(
              of: find.byType(NexusListSkeleton),
              matching: find.byType(Row),
            ),
          )
          .length;
      final all = tester.getSize(
        find
            .descendant(
              of: find.byType(NexusListSkeleton),
              matching: find.byType(Column),
            )
            .first,
      );
      expect(rows, 7);
      expect(all.height / rows, closeTo(rowHeight, 3));
    });

    screenTest('group info: one way to the media, above the members', (
      tester,
    ) async {
      await tester.runAsync(() => start(messages: 2, readUpTo: 2));
      await open(tester);
      final info = find.byKey(const ValueKey('chat-info-button'));
      await tester.tap(info);
      await settle(tester);
      // Nothing shared yet: the button is there, the section is not.
      expect(find.byKey(const ValueKey('group-media')), findsOneWidget);
      expect(find.text(en.mediaLinksAndDocs), findsNothing);

      await tester.tap(find.byType(NexusBackButton).last);
      await settle(tester);
      await tester.runAsync(
        () => db.update('messages', {
          'text': 'https://example.test/notes',
        }, where: 'seq_id = 2'),
      );
      await tester.tap(info);
      await settle(tester);
      expect(find.byKey(const ValueKey('group-media')), findsNothing);
      expect(
        tester.getTopLeft(find.text(en.mediaLinksAndDocs)).dy,
        lessThan(tester.getTopLeft(find.textContaining('${en.members} ·')).dy),
      );
    });

    test('the forward arrow points away from the reply arrow', () {
      expect(Icons.reply_rounded.matchTextDirection, isTrue);
      expect(
        Icons.shortcut_rounded.matchTextDirection,
        isFalse,
        reason: 'mirrored by Material now: ForwardIcon must stop doing it',
      );
    });

    for (final (direction, mirrored) in [
      (TextDirection.ltr, false),
      (TextDirection.rtl, true),
    ]) {
      testWidgets('the forward arrow in ${direction.name}', (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: const Center(child: ForwardIcon(color: Colors.black)),
          ),
        );
        final flip = tester.widget<Transform>(
          find.descendant(
            of: find.byType(ForwardIcon),
            matching: find.byType(Transform),
          ),
        );
        expect(flip.transform.storage[0], mirrored ? -1 : 1);
      });
    }

    screenTest('list: long press pins, and marks unread and read', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start(messages: 3, readUpTo: 1);
        await db.insert('conversations', {
          'id': 'c2',
          'type': 'GROUP',
          'title': 'Older',
          'created_at': '2026-10-01T09:00:00Z',
        });
        await db.insert('conversation_members', {
          'conversation_id': 'c2',
          'user_id': 'me',
          'role': 'MEMBER',
          'joined_at': '2026-10-01T09:00:00Z',
        });
      });
      await openList(tester);
      double top(String id) => tester.getTopLeft(find.byKey(ValueKey(id))).dy;
      Future<void> choose(String id, String action) async {
        await tester.longPress(find.byKey(ValueKey(id)));
        await settle(tester);
        await tester.tap(find.text(action));
        await settle(tester);
      }

      expect(top('c1'), lessThan(top('c2')));
      await choose('c2', en.chatPin);
      expect(top('c2'), lessThan(top('c1')));
      await choose('c2', en.chatMarkUnread);
      expect(row(tester, 'c2').markedUnread, isTrue);
      await choose('c2', en.chatMarkRead);
      expect(row(tester, 'c2').markedUnread, isFalse);
      await choose('c2', en.chatUnpin);
      expect(top('c1'), lessThan(top('c2')));

      // The same by swiping the row.
      Future<void> swipe(String id, String button) async {
        await tester.timedDrag(
          find.byKey(ValueKey(id)),
          const Offset(-130, 0),
          const Duration(milliseconds: 500),
        );
        await settle(tester, 10);
        await tester.tap(
          find.descendant(
            of: find.byKey(ValueKey(id)),
            matching: find.text(button),
          ),
        );
        await settle(tester);
      }

      await swipe('c2', en.swipePin);
      expect(top('c2'), lessThan(top('c1')));
      await swipe('c2', en.swipeUnread);
      expect(row(tester, 'c2').markedUnread, isTrue);
      await swipe('c2', en.swipeUnpin);
      expect(top('c1'), lessThan(top('c2')));

      expect(row(tester, 'c1').chat.unreadCount, 2);
      await swipe('c1', en.swipeRead);
      expect(row(tester, 'c1').chat.unreadCount, 0);
      expect(read(), 3);
    });

    screenTest('several messages: copied together, then hidden together', (
      tester,
    ) async {
      await tester.runAsync(() => start(messages: 3, readUpTo: 3));
      await open(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      Finder message(int n) => find.text('message $n', findRichText: true);
      Future<void> select() async {
        await tester.longPress(message(1));
        await settle(tester, 12);
        await tester.tap(message(3), warnIfMissed: false);
        await settle(tester, 12);
      }

      await select();
      await tester.tap(find.byKey(const ValueKey('selection-copy')));
      await settle(tester, 8);
      expect(copied, 'message 1\nmessage 3');
      expect(find.text(en.chatTextCopied), findsOneWidget);
      // The note covers the newest message until it goes.
      await tester.pump(const Duration(seconds: 2));
      await settle(tester, 12);

      await select();
      await tester.tap(find.byKey(const ValueKey('selection-delete')));
      await settle(tester, 12);
      await tester.tap(find.text(en.deleteForMe).last);
      await settle(tester);
      expect(message(1), findsNothing);
      expect(message(3), findsNothing);
      expect(message(2), findsOneWidget);
    });

    screenTest('the streak counts days older than the loaded page', (
      tester,
    ) async {
      await tester.runAsync(
        () => start(messages: 60, readUpTo: 60, daily: true),
      );
      await open(tester);
      expect(ChatStreakStore.streakFor('c1'), 60);
    });

    screenTest('a new message is read at the bottom, not while reading '
        'older ones', (tester) async {
      await tester.runAsync(() => start(messages: 45, readUpTo: 45));
      await open(tester);
      expect(read(), 45);

      arrives(46);
      await settle(tester);
      expect(read(), 46);

      position(tester).jumpTo(900);
      await settle(tester, 12);
      arrives(47);
      await settle(tester);
      expect(read(), 46, reason: 'it is below what is on screen');

      position(tester).jumpTo(0);
      await settle(tester, 12);
      expect(read(), 47);
    });

    screenTest('opened at the first unread: only what was seen is read', (
      tester,
    ) async {
      await tester.runAsync(() => start(messages: 45, readUpTo: 5));
      await open(tester, unread: 40);
      final seen = read();
      expect(position(tester).pixels, greaterThan(0));
      expect(seen, greaterThan(5));
      expect(seen, lessThan(45));
      position(tester).jumpTo(0);
      await settle(tester, 12);
      expect(read(), 45);
    });

    screenTest('not read while another screen covers the chat, or the app '
        'is in the background', (tester) async {
      await tester.runAsync(() => start(messages: 3, readUpTo: 3));
      await open(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('p'))),
      );
      await settle(tester);
      arrives(4);
      await settle(tester);
      final covered = read();
      navigator.pop();
      await settle(tester);
      final back = read();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      arrives(5);
      await settle(tester);
      final away = read();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect([covered, back, away, read()], [3, 4, 4, 5]);
    });

    screenTest('a draft comes back, and goes once sent', (tester) async {
      await tester.runAsync(start);
      await open(tester);
      await tester.enterText(find.byType(TextField).last, 'half a thought');
      await tester.pumpWidget(const SizedBox()); // left at once
      await settle(tester, 4);
      expect(ChatDraftStore.of('c1'), 'half a thought');

      frames.clear();
      await open(tester);
      final box = tester.widget<TextField>(find.byType(TextField).last);
      expect(box.controller!.text, 'half a thought');
      expect(
        frames.where((f) => '${f['type']}'.contains('TYPING')),
        isEmpty,
        reason: 'restoring is not typing',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle(tester);
      expect(frames.where((f) => f['type'] == 'SEND_MESSAGE'), hasLength(1));
      expect(ChatDraftStore.of('c1'), '');
    });

    screenTest('a message deleted before it arrived stays in its day', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(() async {
        await start();
        await db.update('messages', {'seq_id': 5}, where: "local_id = 'm3'");
        await const MessagesDao().deleteMessagesBySeqIds('c1', [3]);
        // One stored by an older version, under the day it was noticed.
        final now = DateTime.now().toUtc().toIso8601String();
        await db.insert('messages', {
          'local_id': '${kUnseenDeletionPrefix}c1_4',
          'conversation_id': 'c1',
          'sender_id': '',
          'seq_id': 4,
          'text': '',
          'status': 'DELETED',
          'created_at': now,
          'updated_at': now,
        });
      });
      final stored = await tester.runAsync(
        () => db.query('messages', where: 'seq_id = 3'),
      );
      expect('${stored!.single['created_at']}', startsWith('2026-10-16'));

      await open(tester);
      expect(find.text(en.thisMessageWasDeleted), findsNWidgets(2));
      expect(find.text('Today'), findsNothing);
      expect(find.textContaining('Oct 16'), findsOneWidget);
      // The whole sentence is inside the screen, on two lines if need be.
      for (final e in find.text(en.thisMessageWasDeleted).evaluate()) {
        final box = e.renderObject! as RenderBox;
        final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
        expect(right, lessThan(320));
      }
    });

    screenTest('the emoji bar stays on a narrow screen, and works', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(start);
      for (final width in [360.0, 320.0, 280.0]) {
        tester.view.physicalSize = Size(width, 740);
        await open(tester);
        await tester.longPress(
          find.textContaining('message 3', findRichText: true).last,
        );
        await settle(tester, 10);
        final bar = tester.getRect(
          find.byKey(const ValueKey('reaction-picker')),
        );
        expect(bar.left, greaterThanOrEqualTo(7.9), reason: '$width');
        expect(bar.right, lessThanOrEqualTo(width - 7.9), reason: '$width');
        // Where there is room it still lines up with the message.
        if (width == 360) expect(bar.left, moreOrLessEquals(46, epsilon: 2));
        await tester.tap(find.byKey(const ValueKey('reaction-more')));
        await settle(tester, 10);
        expect(find.byType(BottomSheet), findsOneWidget, reason: '$width');
        await tester.pumpWidget(const SizedBox());
      }
    });

    screenTest('over my own message the emoji bar stays on screen too', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => start(mine: true));
      for (final width in [360.0, 340.0, 320.0, 280.0]) {
        tester.view.physicalSize = Size(width, 740);
        await open(tester);
        await tester.longPress(
          find.textContaining('message 3', findRichText: true).last,
        );
        await settle(tester, 10);
        final bar = tester.getRect(
          find.byKey(const ValueKey('reaction-picker')),
        );
        expect(bar.left, greaterThanOrEqualTo(7.9), reason: '$width');
        expect(bar.right, lessThanOrEqualTo(width - 7.9), reason: '$width');
        // Where there is room it lines up with the bubble's edge.
        if (width == 360) expect(bar.right, moreOrLessEquals(346, epsilon: 2));
        await tester.pumpWidget(const SizedBox());
      }
    });

    screenTest('right click: a menu by the message, whole on any screen', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => start(messages: 30, readUpTo: 30));
      final menu = find.byKey(const ValueKey('message-menu'));
      final bar = find.byKey(const ValueKey('reaction-picker'));
      Finder shown() =>
          find.textContaining('message ', findRichText: true).hitTestable();

      for (final size in const [Size(360, 740), Size(320, 560), Size(740, 360)]) {
        tester.view.physicalSize = size;
        await open(tester);
        // The first, a middle and the last message on the screen.
        for (final place in [0.0, .5, 1.0]) {
          final all = [
            for (var i = 0; i < shown().evaluate().length; i++) shown().at(i),
          ]..sort((a, b) => tester.getCenter(a).dy.compareTo(
              tester.getCenter(b).dy,
            ));
          final target = all[((all.length - 1) * place).round()];
          final text = tester.getRect(target);
          await tester.tap(target, buttons: kSecondaryButton);
          await settle(tester, 10);
          final reason = '$size $place';
          final actions = tester.getRect(menu);
          final emojis = tester.getRect(bar);
          for (final box in [actions, emojis]) {
            expect(box.left, greaterThanOrEqualTo(7.9), reason: reason);
            expect(box.top, greaterThanOrEqualTo(7.9), reason: reason);
            expect(box.right, lessThanOrEqualTo(size.width - 7.9));
            expect(box.bottom, lessThanOrEqualTo(size.height - 7.9));
          }
          expect(actions.overlaps(emojis), isFalse, reason: reason);
          if (size.height == 740) {
            expect(actions.overlaps(text), isFalse, reason: reason);
            expect(emojis.overlaps(text), isFalse, reason: reason);
          }
          // Back closes the menu, not the chat.
          await tester.binding.handlePopRoute();
          await settle(tester, 10);
          expect(menu, findsNothing);
          expect(find.byType(ChatDetailScreen), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      }
      expect(tester.takeException(), isNull);
    });

    screenTest('the message menu: names, outside tap, Select, and a message '
        'that goes', (tester) async {
      await tester.runAsync(() => start(messages: 3, readUpTo: 3));
      await open(tester);
      final menu = find.byKey(const ValueKey('message-menu'));
      Finder message(int n) => find.text('message $n', findRichText: true);
      Future<void> press(int n) async {
        await tester.tap(message(n), buttons: kSecondaryButton);
        await settle(tester, 10);
      }

      await press(3);
      for (final name in [
        en.reply,
        en.copyText,
        en.forwardAction,
        en.selectAction,
        en.delete,
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text(en.edit), findsNothing); // not mine
      expect(find.byTooltip(en.closeSelection), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester, 10);
      expect(menu, findsNothing);

      await press(3);
      await tester.tap(find.text(en.selectAction));
      await settle(tester, 10);
      expect(menu, findsNothing);
      expect(find.byTooltip(en.closeSelection), findsOneWidget);
      // The emoji bar lies over the message just above.
      await tester.tap(message(1), warnIfMissed: false);
      await settle(tester, 6);
      expect(find.text(en.selectedCount(2)), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester, 6);
      expect(find.byTooltip(en.closeSelection), findsNothing);

      // Hidden from under the menu: nothing is left to act on.
      await press(3);
      await tester.tap(find.text(en.delete));
      await settle(tester, 10);
      await tester.tap(find.text(en.deleteForMe).last);
      await settle(tester);
      expect(message(3), findsNothing);
      expect(menu, findsNothing);
    });

    screenTest('the chat goes on under the message menu, which leaves when '
        'another screen opens', (tester) async {
      await tester.runAsync(() => start(messages: 3, readUpTo: 3));
      await open(tester);
      final menu = find.byKey(const ValueKey('message-menu'));
      await tester.tap(
        find.text('message 3', findRichText: true),
        buttons: kSecondaryButton,
      );
      await settle(tester, 10);
      arrives(4);
      await settle(tester);
      expect(menu, findsOneWidget);
      expect(read(), 4, reason: 'the chat is still on screen');

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('p'))),
      );
      await settle(tester);
      arrives(5);
      await settle(tester);
      expect(read(), 4, reason: 'covered now');
      navigator.pop();
      await settle(tester);
      expect(menu, findsNothing);
      expect(find.byType(ChatDetailScreen), findsOneWidget);
      expect(read(), 5);
    });

    screenTest('the emoji panel takes the keyboard\'s place', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      await tester.runAsync(() => start(messages: 5, readUpTo: 5));
      await open(tester);
      final field = find.byType(TextField);
      final panel = find.byType(StickerEmojiPanel);
      final newest = find.text('message 5', findRichText: true);
      double bottom() => tester.getBottomLeft(field).dy;
      bool typing() => tester.widget<TextField>(field).focusNode!.hasFocus;
      final low = bottom();

      // Keyboard up, then the panel instead of it: nothing moves on the way.
      await tester.tap(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await settle(tester, 6);
      final high = bottom();
      final message = tester.getTopLeft(newest).dy;
      expect(high, closeTo(low - 310, 1));
      await tester.tap(find.byTooltip(en.stickersAndEmoji));
      for (final inset in [310.0, 200.0, 90.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 40));
        expect(bottom(), closeTo(high, 1), reason: '$inset');
        expect(tester.getTopLeft(newest).dy, closeTo(message, 1));
      }
      expect(typing(), isFalse);
      expect(newest.hitTestable(), findsOneWidget, reason: 'the chat shows');

      // Emojis go into the message, sent with its own button; it stays open.
      await tester.tap(find.text(en.emojiTab));
      await settle(tester, 6);
      await tester.tap(find.byKey(const ValueKey('emoji-group-smileys')));
      await settle(tester, 6);
      await tester.tap(find.byKey(const ValueKey('emoji-😀')));
      await settle(tester, 6);
      expect(find.descendant(of: field, matching: find.text('😀')), findsOneWidget);
      await tester.tap(find.byTooltip(en.sendMessage));
      await settle(tester, 8);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(panel, findsOneWidget);

      // And back to the keyboard, in the same place.
      await tester.tap(find.byTooltip(en.showKeyboard));
      for (final inset in [0.0, 120.0, 240.0, 310.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 40));
        expect(bottom(), closeTo(high, 1), reason: '$inset');
      }
      await settle(tester, 12);
      expect(typing(), isTrue);
      expect(panel, findsNothing);
      expect(bottom(), closeTo(high, 1));

      // Back closes the panel first, not the chat.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.tap(find.byTooltip(en.stickersAndEmoji));
      await settle(tester, 10);
      expect(panel, findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester, 10);
      expect(panel, findsNothing);
      expect(bottom(), closeTo(low, 1));
      expect(find.byType(ChatDetailScreen), findsOneWidget);

      // With no keyboard on the screen the panel still gives way.
      await tester.tap(find.byTooltip(en.stickersAndEmoji));
      await settle(tester, 10);
      await tester.tap(field);
      await settle(tester, 20);
      expect(panel, findsNothing);
      expect(bottom(), closeTo(low, 1));
    });

    screenTest('the emoji panel fits a phone on its side', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(740, 340);
      addTearDown(tester.view.reset);
      await tester.runAsync(() => start(messages: 5, readUpTo: 5));
      await open(tester);
      await tester.tap(find.byTooltip(en.stickersAndEmoji));
      await settle(tester, 12);
      await tester.tap(find.text(en.stickers));
      await settle(tester, 6);
      await tester.tap(find.text(en.emojiTab));
      await settle(tester, 6);
      expect(find.byKey(const ValueKey('emoji-backspace')), findsOneWidget);
      expect(tester.getBottomLeft(find.byType(TextField)).dy, greaterThan(60));
      expect(tester.takeException(), isNull);
    });

    screenTest('list: search and filters come back on the way up', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await start(messages: 1, online: false);
        for (var i = 10; i < 40; i++) {
          await db.insert('conversations', {
            'id': 'c$i',
            'type': 'GROUP',
            'title': 'Group $i',
            'created_at': '2026-10-01T09:00:00Z',
          });
          await db.insert('conversation_members', {
            'conversation_id': 'c$i',
            'user_id': 'me',
            'role': 'MEMBER',
            'joined_at': '2026-10-01T09:00:00Z',
          });
        }
      });
      await openList(tester);
      final filters = find.byKey(const ValueKey('chat-filters')).hitTestable();
      final list = find.byType(CustomScrollView);
      expect(filters, findsOneWidget);
      await tester.drag(list, const Offset(0, -900));
      await settle(tester, 12);
      expect(filters, findsNothing);
      await tester.drag(list, const Offset(0, 160));
      await settle(tester, 12);
      expect(filters, findsOneWidget);
      expect(find.text(en.tabChats).hitTestable(), findsNothing);
      // Usable where it is.
      await tester.tap(find.text(en.filterUnread));
      await settle(tester, 12);
      expect(
        tester
            .widget<NexusSegmentedTabs>(
              find.byKey(const ValueKey('chat-filters')),
            )
            .selected,
        1,
      );
    });

    screenTest('search in a chat stays on one line', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      await tester.runAsync(() => start(messages: 12, readUpTo: 12));
      await open(tester);
      final bar = find.byKey(const ValueKey('chat-header-bar'));
      final height = tester.getSize(bar).height;
      await tester.tap(find.byTooltip(en.searchConversation));
      await settle(tester, 8);
      final field = find.byType(TextField).first;
      final count = find.byKey(const ValueKey('search-match-count'));

      await tester.enterText(field, 'message 1');
      await settle(tester, 30);
      expect(tester.widget<Text>(count).data, endsWith('/4')); // 1, 10-12
      expect(
        tester.getSize(find.byTooltip(en.previousMatch)).shortestSide,
        greaterThanOrEqualTo(48),
      );
      expect(tester.getSize(bar).height, closeTo(height, 6));

      await tester.enterText(field, 'message 12');
      await settle(tester, 30);
      expect(tester.widget<Text>(count).data, '1/1');
      expect(find.byTooltip(en.previousMatch), findsNothing);

      await tester.enterText(field, 'zzz');
      await settle(tester, 30);
      expect(count, findsNothing);
      expect(find.text(en.searchLocalEmpty), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    screenTest('a search that finds nothing says so once, with the word', (
      tester,
    ) async {
      await tester.runAsync(start);
      await openList(tester);
      final card = find.byKey(const ValueKey('search-nothing-found'));
      final field = find.byType(TextField).first;

      expect(find.byType(NexusFab), findsOneWidget);
      await tester.enterText(field, 'zzqq');
      await tester.pump();
      expect(card, findsNothing); // still looking
      await settle(tester, 30);
      expect(card, findsOneWidget);
      expect(find.textContaining('zzqq\u2069”'), findsOneWidget);
      expect(find.text(en.searchMessages), findsNothing);
      expect(find.text(en.searchLocalEmpty), findsNothing);
      expect(find.byType(NexusFab), findsNothing); // clear of the results

      // Messages found: the results, not the card.
      await tester.enterText(field, 'message 3');
      await settle(tester, 30);
      expect(card, findsNothing);
      expect(find.text(en.searchMessages), findsOneWidget);

      await tester.enterText(field, '');
      await settle(tester, 10);
      expect(card, findsNothing);
      expect(find.byType(NexusFab), findsOneWidget);
    });

    screenTest('each sent message ticks in the hand and grows into place', (
      tester,
    ) async {
      final ticks = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.runAsync(start);
      await open(tester);
      // Not only the first of a day, whose row also holds the day pill.
      for (final text in ['one', 'two']) {
        await tester.enterText(find.byType(TextField).last, text);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        double height() => tester
            .getSize(
              find
                  .ancestor(
                    of: find.textContaining(text, findRichText: true).last,
                    matching: find.byType(MessageEntrance),
                  )
                  .first,
            )
            .height;
        await tester.pump(const Duration(milliseconds: 40));
        final early = height();
        await settle(tester);
        expect(early, lessThan(height()), reason: text);
      }
      expect(ticks, isNotEmpty);
      expect(ticks.toSet(), {'HapticFeedbackType.lightImpact'});
    });

    screenTest('says why messages wait, and nothing once connected', (
      tester,
    ) async {
      final line = find.byKey(const ValueKey('chat-connection'));
      await tester.runAsync(() async {
        await start(online: false);
        await chat.startConnectionManagement();
      });
      await open(tester);
      expect(tester.widget<Text>(line).data, en.chatWaitingForNetwork);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(stop);
      await tester.runAsync(() async {
        await start();
        await chat.startConnectionManagement();
      });
      await open(tester);
      expect(chat.connectionState.value, ChatConnectionState.connected);
      expect(line, findsNothing);
    });
  });
}
