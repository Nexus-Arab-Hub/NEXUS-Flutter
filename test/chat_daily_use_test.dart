import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/text_match.dart';
import 'package:nexus/screens/new_conversation_screen.dart';
import 'package:nexus/services/chat_draft_store.dart';
import 'package:nexus/services/chat_list_marks.dart';
import 'package:nexus/services/notification_service.dart';
import 'package:nexus/services/people_directory.dart';
import 'package:nexus/services/user_search_ranking.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_everyday_fixes_test.dart' show contrast;
import 'local_notification_test.dart'
    show
        FakeChatService,
        FakeConversationMembersDao,
        FakeFlutterLocalNotificationsPlugin,
        FakeUsersDao;

/// The plugin, with its callback so a test can answer a notification.
class AnswerablePlugin extends FakeFlutterLocalNotificationsPlugin {
  DidReceiveNotificationResponseCallback? answer;
  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    answer = onDidReceiveNotificationResponse;
    return true;
  }
}

class SendingChatService extends FakeChatService {
  final sent = <(String, String)>[];
  final read = <String>[];
  @override
  Future<void> markAllRead(String conversationId) async =>
      read.add(conversationId);
  @override
  Future<void> sendTextMessage({
    required String localId,
    required String conversationId,
    required String text,
    String? assetId,
    int? repliedToSeqId,
    int? durationMs,
    bool isForwarded = false,
    Uint8List? voiceWaveform,
  }) async => sent.add((conversationId, text));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  group('Arabic search', () {
    List<String> found(String text, String query) => [
      for (final m in findSearchMatches(text, query))
        text.substring(m.start, m.end),
    ];

    test('finds a word however it is spelled', () {
      expect(found('أهلا أحمد', 'احمد'), ['أحمد']);
      expect(found('احمد', 'أحمد'), ['احمد']);
      expect(found('المدرسة', 'مدرسه'), ['مدرسة']);
      expect(found('مصطفى', 'مصطفي'), ['مصطفى']);
      expect(found('مسؤول', 'مسوول'), ['مسؤول']);
      expect(found('الساعة ١٢', '12'), ['١٢']);
      expect(found('الساعة 12', '١٢'), ['12']);
    });

    test('marks the whole word in the original text, with its vowels', () {
      expect(found('قال مُحَمَّدٌ نعم', 'محمد'), ['مُحَمَّدٌ']);
      expect(found('جمـــيل', 'جميل'), ['جمـــيل']);
      expect(found('😀 أحمد 😀 احمد', 'احمد'), ['أحمد', 'احمد']);
      expect(found('Ahmed أحمد', 'ahmed احمد'), ['Ahmed أحمد']);
    });

    test('only marks, or another word: nothing', () {
      expect(found('مُحمد', 'ُ'), isEmpty);
      expect(found('أحمد', 'محمود'), isEmpty);
      expect(found('Hello', 'HELL'), ['Hell']);
    });

    test('people: name first, then username, workspace last', () {
      ChatUserSummary person(String id, String name, String user, String ws) =>
          ChatUserSummary(
            id: id,
            displayName: name,
            username: user,
            roleHint: ws,
          );
      final result = PeopleDirectory.filter([
        person('ws', 'Sara', 'sara', 'شعبة أحمد'),
        person('last', 'علي أحمد', 'ali', ''),
        person('first', 'أحمد علي', 'a1', ''),
        person('none', 'منى', 'mona', ''),
      ], 'احمد');
      expect([for (final p in result) p.id], ['first', 'last', 'ws']);
      expect(
        rankUserMatches('احمد', [person('x', 'أحمد', 'x', '')]).single.id,
        'x',
      );
    });
  });

  group('pinned and marked chats', () {
    test('belong to one account and survive a restart', () async {
      SharedPreferences.setMockInitialValues({});
      ChatListMarks.clearMemory();
      await ChatListMarks.ensureLoaded('me');
      await ChatListMarks.setPinned('c1', true);
      await ChatListMarks.setUnread('c2', true);
      ChatListMarks.clearMemory();
      expect(ChatListMarks.isPinned('c1'), isFalse);
      await ChatListMarks.ensureLoaded('other');
      expect(ChatListMarks.isPinned('c1'), isFalse);
      await ChatListMarks.ensureLoaded('me');
      expect(ChatListMarks.isPinned('c1'), isTrue);
      expect(ChatListMarks.isMarkedUnread('c2'), isTrue);
      await ChatListMarks.setPinned('c1', false);
      expect(ChatListMarks.isPinned('c1'), isFalse);
    });
  });

  testWidgets('a group row says who wrote last', (tester) async {
    ChatMember member(String id, String name) => ChatMember(
      userId: id,
      username: '',
      displayName: name,
      avatarUrl: '',
      role: ConversationRole.member,
    );
    Future<void> row(
      String sender, {
      ChatType type = ChatType.group,
      bool marked = false,
    }) => tester.pumpWidget(
      app(
        locale: const Locale('ar'),
        Scaffold(
          body: ChatListItem(
            chat: ChatConversation(
              id: 'g',
              name: 'Class',
              avatarUrl: '',
              lastMessage: 'تمام',
              timestamp: DateTime(2026, 12, 1),
              unreadCount: 0,
              isOnline: false,
              type: type,
              members: [member('a', 'أحمد سمير علي'), member('b', 'عبد الله سيد')],
              lastMessageSenderId: sender,
            ),
            currentUserId: 'me',
            pinned: marked,
            markedUnread: marked,
            onTap: () {},
          ),
        ),
      ),
    );
    final label = find.byKey(const ValueKey('chat-list-sender'));
    // The name is the start of the preview's own line.
    String text() =>
        '${tester.widget<Text>(label).textSpan!.toPlainText().split(':').first}:';
    final ar = lookupAppLocalizations(const Locale('ar'));

    await row('a');
    expect(text(), 'أحمد:');
    await row('b');
    expect(text(), 'عبد الله:');
    await row('me');
    expect(text(), '${ar.you}:');
    await row('unknown');
    expect(label, findsNothing);
    await row('a', type: ChatType.direct);
    expect(label, findsNothing);
    expect(find.byKey(const ValueKey('chat-list-pinned')), findsNothing);
    await row('a', marked: true);
    expect(find.byKey(const ValueKey('chat-list-pinned')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-list-marked-unread')),
      findsOneWidget,
    );
  });

  test('every name colour can be read on the chat background', () {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      for (final tone in nexusPersonTones) {
        expect(
          contrast(nexusToneColors(tone, p).fg, p.ground),
          greaterThanOrEqualTo(4.5),
          reason: '$tone dark=${p.isDark}',
        );
      }
    }
  });

  testWidgets('nothing shows through the message box', (tester) async {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      await tester.pumpWidget(
        app(
          NexusScope(
            palette: p,
            child: Scaffold(
              body: ConversationComposer(
                controller: TextEditingController(),
                isRecording: false,
                pendingOfflineCount: 0,
                replyingTo: null,
                onRetryAll: () {},
                onSendText: () {},
                onCancelReply: () {},
                onAttachmentPressed: () {},
              ),
            ),
          ),
        ),
      );
      final surface = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(NexusFloatingSurface),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(surface.color!.a, 1);
    }
  });

  testWidgets('New chat shows recent people at once, each person once', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    ChatConversation direct(String id, String name, int day) =>
        ChatConversation(
          id: 'chat-$id',
          name: name,
          avatarUrl: '',
          lastMessage: '',
          timestamp: DateTime(2026, 12, day),
          unreadCount: 0,
          isOnline: false,
          type: ChatType.direct,
          members: [
            ChatMember(
              userId: id,
              username: '',
              displayName: name,
              avatarUrl: '',
              role: ConversationRole.member,
            ),
          ],
        );
    await tester.pumpWidget(
      app(
        NewConversationScreen(
          searchUsers: (_) async => const [],
          loadUserPhoto: (_) async => null,
          loadRecents: () async => [
            direct('u1', 'Old Friend', 1),
            direct('u2', 'Sara Ali', 9),
          ],
          loadSuggestions: () => Future.delayed(
            const Duration(seconds: 2),
            () => const [
              ChatUserSummary(id: 'u2', displayName: 'Sara Ali'),
              ChatUserSummary(id: 'u3', displayName: 'Omar Haddad'),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sara Ali'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Sara Ali')).dy,
      lessThan(tester.getTopLeft(find.text('Old Friend')).dy),
    );
    expect(find.text('Omar Haddad'), findsNothing);
    expect(find.text('Loading…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Omar Haddad'), findsOneWidget);
    expect(find.text('Sara Ali'), findsOneWidget);
    expect(find.text('Loading…'), findsNothing);
  });

  group('reply from a notification', () {
    late AnswerablePlugin plugin;
    late SendingChatService chat;
    late NotificationService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      ChatDraftStore.clearMemory();
      plugin = AnswerablePlugin();
      chat = SendingChatService();
      service = NotificationService.custom(
        plugin: plugin,
        membersDao: FakeConversationMembersDao(),
        chatService: chat,
        usersDao: FakeUsersDao(),
      );
      NotificationService.setInstanceForTesting(service);
      await service.reset();
      ActiveConversationTracker.instance.clear();
      ActiveConversationTracker.instance.isAppInForegroundForTesting = true;
    });
    tearDown(() => service.reset());

    NotificationResponse typed(String? text) => NotificationResponse(
      notificationResponseType:
          NotificationResponseType.selectedNotificationAction,
      actionId: NotificationService.replyActionId,
      input: text,
      payload: 'c1',
    );

    test('has an answer box; the answer is sent and the chat read', () async {
      await service.init();
      await service.handleIncomingPushMessage(
        ChatMessage(
          localId: 'm1',
          conversationId: 'c1',
          senderId: 'sara',
          senderName: 'Sara',
          isMe: false,
          kind: ChatMessageKind.text,
          text: 'hi',
          status: ChatMessageStatus.delivered,
          seqId: 1,
          createdAt: DateTime.now(),
        ),
      );
      final action = plugin.posted.single.details!.android!.actions!.single;
      expect(action.id, NotificationService.replyActionId);
      expect(action.inputs, hasLength(1));

      plugin.answer!(typed('  on my way '));
      await pumpEventQueue();
      expect(chat.sent, [('c1', 'on my way')]);
      expect(chat.read, ['c1']);
      expect(plugin.posted, isEmpty);
    });

    test('an empty answer sends nothing', () async {
      await service.init();
      plugin.answer!(typed('  '));
      await pumpEventQueue();
      expect(chat.sent, isEmpty);
    });

    test('typed while the app was closed: kept as a draft', () async {
      plugin.launchDetails = NotificationAppLaunchDetails(
        true,
        notificationResponse: typed('later'),
      );
      await service.init();
      await pumpEventQueue();
      expect(chat.sent, isEmpty);
      expect(ChatDraftStore.of('c1'), 'later');
    });
  });
}
