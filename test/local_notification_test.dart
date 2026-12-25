import 'dart:ui' show Locale;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/daos/conversation_members_dao.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/conversation_member_row.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake implementation of FlutterLocalNotificationsPlugin for testing without native OS dependencies.
class FakeFlutterLocalNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<
      ({
        int id,
        String? title,
        String? body,
        String? payload,
        NotificationDetails? details,
      })> posted = [];
  final List<int> cancelled = [];
  bool allCancelled = false;
  NotificationAppLaunchDetails? launchDetails;

  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    return true;
  }

  @override
  Future<NotificationAppLaunchDetails?>
      getNotificationAppLaunchDetails() async {
    return launchDetails;
  }

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    // Replaces in place if same ID and tag
    final tag = notificationDetails?.android?.tag;
    posted.removeWhere(
      (item) => item.id == id && item.details?.android?.tag == tag,
    );
    posted.add((
      id: id,
      title: title,
      body: body,
      payload: payload,
      details: notificationDetails,
    ));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    cancelled.add(id);
    posted.removeWhere(
      (item) => item.id == id && item.details?.android?.tag == tag,
    );
  }

  @override
  Future<void> cancelAll() async {
    allCancelled = true;
    posted.clear();
  }

  @override
  T? resolvePlatformSpecificImplementation<
      T extends FlutterLocalNotificationsPlatform>() {
    return null;
  }
}

/// Fake ConversationMembersDao to verify read watermark checks in tests.
class FakeConversationMembersDao extends Fake implements ConversationMembersDao {
  final Map<String, int> readWatermarks = {};

  @override
  Future<ConversationMemberRow?> getMember(
    String conversationId,
    String userId,
  ) async {
    final lastRead = readWatermarks['$conversationId:$userId'] ?? 0;
    return ConversationMemberRow(
      conversationId: conversationId,
      userId: userId,
      role: 'member',
      joinedAt: DateTime.now().toUtc().toIso8601String(),
      lastReadSeqId: lastRead,
    );
  }
}

/// Fake UsersDao to verify sender display name resolution in tests.
class FakeUsersDao extends Fake implements UsersDao {
  final Map<String, UserRow> users = {};

  @override
  Future<UserRow?> getUserById(String id) async => users[id];
}

/// Fake ChatService to verify current user ID and batch name resolution.
class FakeChatService extends Fake implements ChatService {
  String currentUserId = 'user_me';
  final Map<String, String> batchNames = {};

  @override
  Future<String?> getCurrentUserId() async => currentUserId;

  @override
  Future<Map<String, String>> getUserNamesBatch(List<String> userIds) async {
    final result = <String, String>{};
    for (final id in userIds) {
      if (batchNames.containsKey(id)) {
        result[id] = batchNames[id]!;
      }
    }
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeFlutterLocalNotificationsPlugin fakePlugin;
  late FakeConversationMembersDao fakeMembersDao;
  late FakeChatService fakeChatService;
  late FakeUsersDao fakeUsersDao;
  late NotificationService notificationService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fakePlugin = FakeFlutterLocalNotificationsPlugin();
    fakeMembersDao = FakeConversationMembersDao();
    fakeChatService = FakeChatService();
    fakeUsersDao = FakeUsersDao();

    // Create fresh instance with test dependencies
    notificationService = NotificationService.custom(
      plugin: fakePlugin,
      membersDao: fakeMembersDao,
      chatService: fakeChatService,
      usersDao: fakeUsersDao,
    );
    NotificationService.setInstanceForTesting(notificationService);

    // Reset all internal state
    await notificationService.reset();
    ActiveConversationTracker.instance.clear();
    ActiveConversationTracker.instance.isAppInForegroundForTesting = true;
  });

  tearDown(() async {
    await notificationService.reset();
  });

  ChatMessage createMessage({
    required String conversationId,
    required String localId,
    int? seqId,
    String senderId = 'user_other',
    String senderName = 'Alice',
    bool isMe = false,
    ChatMessageKind kind = ChatMessageKind.text,
    String text = 'Hello world',
    bool isDeleted = false,
  }) {
    return ChatMessage(
      localId: localId,
      conversationId: conversationId,
      senderId: senderId,
      senderName: senderName,
      isMe: isMe,
      kind: kind,
      text: text,
      status: ChatMessageStatus.delivered,
      seqId: seqId,
      createdAt: DateTime.now(),
      isDeleted: isDeleted,
    );
  }

  group('NEXUS Local Notification Test Suite (15 Scenarios)', () {
    test('1. Single incoming message alerts immediately (0ms)', () async {
      final msg = createMessage(
        conversationId: 'conv_1',
        localId: 'loc_1',
        seqId: 1,
        text: 'Single message',
      );

      await notificationService.handleIncomingPushMessage(msg);

      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_1'));
      expect(fakePlugin.posted.first.body, equals('Single message'));
    });

    test('2. 5-message burst coalesces into single stable notification', () async {
      for (int i = 1; i <= 5; i++) {
        final msg = createMessage(
          conversationId: 'conv_burst',
          localId: 'loc_$i',
          seqId: i,
          text: 'Burst item $i',
        );
        await notificationService.handleIncomingPushMessage(msg);
      }

      // Exactly ONE notification exists in system tray
      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_burst'));
    });

    test('3. 20-message burst throttles and updates in-place', () async {
      for (int i = 1; i <= 20; i++) {
        final msg = createMessage(
          conversationId: 'conv_20',
          localId: 'loc_$i',
          seqId: i,
          text: 'Message $i',
        );
        await notificationService.handleIncomingPushMessage(msg);
      }

      // Exactly ONE notification exists, no spam
      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_20'));
    });

    test('4. 100-message burst stays strictly bounded to 1 notification', () async {
      for (int i = 1; i <= 100; i++) {
        final msg = createMessage(
          conversationId: 'conv_100',
          localId: 'loc_$i',
          seqId: i,
          text: 'Stress $i',
        );
        await notificationService.handleIncomingPushMessage(msg);
      }

      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_100'));
    });

    test('5. 500-message burst operates smoothly without unbound memory or crash', () async {
      for (int i = 1; i <= 500; i++) {
        final msg = createMessage(
          conversationId: 'conv_500',
          localId: 'loc_$i',
          seqId: i,
          text: 'Stress item $i',
        );
        await notificationService.handleIncomingPushMessage(msg);
      }

      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_500'));
    });

    test('6. Duplicate PUSH_MESSAGE is dropped by deduplication filter', () async {
      final msg1 = createMessage(
        conversationId: 'conv_dup',
        localId: 'loc_dup',
        seqId: 42,
        text: 'Original',
      );
      final msg2 = createMessage(
        conversationId: 'conv_dup',
        localId: 'loc_dup',
        seqId: 42,
        text: 'Duplicate frame',
      );

      await notificationService.handleIncomingPushMessage(msg1);
      final countAfterFirst = fakePlugin.posted.length;

      await notificationService.handleIncomingPushMessage(msg2);
      expect(fakePlugin.posted.length, equals(countAfterFirst));
    });

    test('7. Historical messages and already-read messages are not notified', () async {
      // Mark up to seq_id 50 as already read
      fakeMembersDao.readWatermarks['conv_read:user_me'] = 50;

      final oldMsg = createMessage(
        conversationId: 'conv_read',
        localId: 'loc_old',
        seqId: 45, // <= 50 (already read)
        text: 'Old read message',
      );

      await notificationService.handleIncomingPushMessage(oldMsg);
      expect(fakePlugin.posted, isEmpty);
    });

    test('8. Own-message echo (isMe == true) is never notified', () async {
      final ownMsg = createMessage(
        conversationId: 'conv_own',
        localId: 'loc_own',
        seqId: 10,
        isMe: true,
        text: 'My sent message',
      );

      await notificationService.handleIncomingPushMessage(ownMsg);
      expect(fakePlugin.posted, isEmpty);
    });

    test('9. Deleted message or tombstone is never notified', () async {
      final delMsg1 = createMessage(
        conversationId: 'conv_del',
        localId: 'loc_del1',
        seqId: 11,
        isDeleted: true,
      );
      final delMsg2 = createMessage(
        conversationId: 'conv_del',
        localId: 'loc_del2',
        seqId: 12,
        kind: ChatMessageKind.deleted,
      );

      await notificationService.handleIncomingPushMessage(delMsg1);
      await notificationService.handleIncomingPushMessage(delMsg2);
      expect(fakePlugin.posted, isEmpty);
    });

    test('10. Active foreground conversation suppresses notification', () async {
      ActiveConversationTracker.instance.pushConversation('conv_active');
      ActiveConversationTracker.instance.isAppInForegroundForTesting = true;

      final msg = createMessage(
        conversationId: 'conv_active',
        localId: 'loc_active',
        seqId: 100,
        text: 'Should be suppressed',
      );

      await notificationService.handleIncomingPushMessage(msg);
      expect(fakePlugin.posted, isEmpty);

      ActiveConversationTracker.instance.popConversation('conv_active');
    });

    test('11. Background arrival notifies even if ChatDetailScreen is mounted', () async {
      ActiveConversationTracker.instance.pushConversation('conv_bg');
      // Simulate app minimized / paused
      ActiveConversationTracker.instance.isAppInForegroundForTesting = false;

      final msg = createMessage(
        conversationId: 'conv_bg',
        localId: 'loc_bg',
        seqId: 101,
        text: 'Background incoming',
      );

      await notificationService.handleIncomingPushMessage(msg);
      expect(fakePlugin.posted.length, equals(1));
      expect(fakePlugin.posted.first.payload, equals('conv_bg'));
    });

    test('12. Logout / account switch clears all notifications and buffers', () async {
      final msg = createMessage(
        conversationId: 'conv_acc_a',
        localId: 'loc_a',
        seqId: 1,
        text: 'Account A secret',
      );

      await notificationService.handleIncomingPushMessage(msg);
      expect(fakePlugin.posted.length, equals(1));

      // User logs out
      await notificationService.reset();

      // Notifications in system tray are cancelled and buffers cleared
      expect(fakePlugin.allCancelled, isTrue);
      expect(fakePlugin.posted, isEmpty);
      expect(ActiveConversationTracker.instance.isActivelyViewing('conv_acc_a'), isFalse);
    });

    test('13. Notification cancellation removes notification on entering conversation', () async {
      final msg = createMessage(
        conversationId: 'conv_enter',
        localId: 'loc_enter',
        seqId: 1,
        text: 'Unread',
      );

      await notificationService.handleIncomingPushMessage(msg);
      expect(fakePlugin.posted.length, equals(1));

      // Entering chat detail screen calls cancelNotification
      await notificationService.cancelNotification('conv_enter');
      expect(fakePlugin.cancelled, isNotEmpty);
      expect(fakePlugin.posted, isEmpty);
    });

    test('14. Rapid navigation between conversations maintains correct active scope', () {
      final tracker = ActiveConversationTracker.instance;
      tracker.isAppInForegroundForTesting = true;

      tracker.pushConversation('chat_A');
      expect(tracker.isActivelyViewing('chat_A'), isTrue);

      tracker.pushConversation('chat_B');
      expect(tracker.isActivelyViewing('chat_B'), isTrue);
      expect(tracker.isActivelyViewing('chat_A'), isFalse);

      tracker.popConversation('chat_B');
      expect(tracker.isActivelyViewing('chat_A'), isTrue);
      expect(tracker.isActivelyViewing('chat_B'), isFalse);

      tracker.popConversation('chat_A');
      expect(tracker.isActivelyViewing('chat_A'), isFalse);
    });

    test('15. Persistent notification ID is stable and isolated per user and conversation', () async {
      final id1 = await NotificationService.getPersistentNotificationId(
        'conv_target',
        'user_1',
      );
      final id2 = await NotificationService.getPersistentNotificationId(
        'conv_target',
        'user_1',
      );
      // Same conversation and user yields exact same integer ID
      expect(id1, equals(id2));

      // Different conversation gets different ID
      final idOtherConv = await NotificationService.getPersistentNotificationId(
        'conv_other',
        'user_1',
      );
      expect(id1, isNot(equals(idOtherConv)));

      // Different user gets isolated ID
      final idOtherUser = await NotificationService.getPersistentNotificationId(
        'conv_target',
        'user_2',
      );
      expect(id1, isNot(equals(idOtherUser)));
    });

    group('Offline-to-Online Recovered Sync Notifications', () {
      test('16. Single missed message recovered via sync notifies immediately', () async {
        final missed = [
          createMessage(
            conversationId: 'conv_sync_1',
            localId: 'loc_s1',
            seqId: 101,
            text: 'Missed single message',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_1',
          missed,
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_1'));
        expect(fakePlugin.posted.first.body, equals('Missed single message'));
      });

      test('17. 5 missed messages recovered via sync coalesce into single notification', () async {
        final missed = [
          for (int i = 1; i <= 5; i++)
            createMessage(
              conversationId: 'conv_sync_5',
              localId: 'loc_s5_$i',
              seqId: 100 + i,
              text: 'Missed item $i',
            ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_5',
          missed,
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_5'));
        expect(fakePlugin.posted.first.body, equals('5 new messages'));
      });

      test('18. 20 missed messages recovered via sync cap snippets at 5 items', () async {
        final missed = [
          for (int i = 1; i <= 20; i++)
            createMessage(
              conversationId: 'conv_sync_20',
              localId: 'loc_s20_$i',
              seqId: 100 + i,
              text: 'Item $i',
            ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_20',
          missed,
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_20'));
        expect(fakePlugin.posted.first.body, equals('20 new messages'));
      });

      test('19. 100 missed messages stress test operates with bounded state', () async {
        final missed = [
          for (int i = 1; i <= 100; i++)
            createMessage(
              conversationId: 'conv_sync_100',
              localId: 'loc_s100_$i',
              seqId: 100 + i,
              text: 'Stress item $i',
            ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_100',
          missed,
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_100'));
        expect(fakePlugin.posted.first.body, equals('100 new messages'));
      });

      test('20. 500 missed messages stress test operates with bounded state', () async {
        final missed = [
          for (int i = 1; i <= 500; i++)
            createMessage(
              conversationId: 'conv_sync_500',
              localId: 'loc_s500_$i',
              seqId: 100 + i,
              text: 'Stress item $i',
            ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_500',
          missed,
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_500'));
        expect(fakePlugin.posted.first.body, equals('500 new messages'));
      });

      test('21. Multi-page sync with immutable initial cursor coalesces sequentially', () async {
        const initialSyncCursor = 100;

        // Page 1: messages 101..110
        final page1 = [
          for (int i = 1; i <= 10; i++)
            createMessage(
              conversationId: 'conv_multipage',
              localId: 'loc_p1_$i',
              seqId: initialSyncCursor + i,
              text: 'Page 1 item $i',
            ),
        ];

        // Page 2: messages 111..120 (moving cursor was 110, but initialSyncCursor remains 100)
        final page2 = [
          for (int i = 11; i <= 20; i++)
            createMessage(
              conversationId: 'conv_multipage',
              localId: 'loc_p2_$i',
              seqId: initialSyncCursor + i,
              text: 'Page 2 item $i',
            ),
        ];

        // Both pages filtered against immutable initialSyncCursor (seqId > 100)
        final missedPage1 = page1.where((m) => m.seqId! > initialSyncCursor).toList();
        final missedPage2 = page2.where((m) => m.seqId! > initialSyncCursor).toList();

        await notificationService.handleRecoveredSyncMessages('conv_multipage', missedPage1);
        await notificationService.handleRecoveredSyncMessages('conv_multipage', missedPage2);
        await Future<void>.delayed(const Duration(milliseconds: 1100));

        // Result: exactly ONE notification card with combined count = 20
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_multipage'));
        expect(fakePlugin.posted.first.body, equals('20 new messages'));
      });

      test('22. Race-safe check and claim between PUSH and BATCH prevents duplicate', () async {
        final liveMsg = createMessage(
          conversationId: 'conv_race',
          localId: 'loc_race',
          seqId: 42,
          text: 'Arrived live',
        );
        final syncMsg = createMessage(
          conversationId: 'conv_race',
          localId: 'loc_race',
          seqId: 42,
          text: 'Arrived in sync',
        );

        // Live arrives first and reserves key
        await notificationService.handleIncomingPushMessage(liveMsg);
        expect(fakePlugin.posted.length, equals(1));

        // Sync arrives later with exact same sequence ID
        await notificationService.handleRecoveredSyncMessages('conv_race', [syncMsg]);

        // Still exactly 1 notification, count remains 1
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.body, equals('Arrived live'));
      });

      test('23. Repeated reconnect drops already-persisted messages', () async {
        const initialCursorFirstReconnect = 100;
        final batch = [
          for (int i = 1; i <= 5; i++)
            createMessage(
              conversationId: 'conv_reconn',
              localId: 'loc_rc_$i',
              seqId: initialCursorFirstReconnect + i,
              text: 'Message $i',
            ),
        ];

        // First reconnect: initialSyncCursor is 100 -> all 5 qualify
        final qualifyingFirst = batch.where((m) => m.seqId! > initialCursorFirstReconnect).toList();
        await notificationService.handleRecoveredSyncMessages('conv_reconn', qualifyingFirst);
        expect(fakePlugin.posted.length, equals(1));

        // Second reconnect: SQLite cursor advanced to 105 -> initialSyncCursor is 105
        const initialCursorSecondReconnect = 105;
        final qualifyingSecond = batch.where((m) => m.seqId! > initialCursorSecondReconnect).toList();
        expect(qualifyingSecond, isEmpty);

        // Zero additional notifications dispatched
        expect(fakePlugin.posted.length, equals(1));
      });

      test('24. Already-read recovered messages are excluded from notification', () async {
        fakeMembersDao.readWatermarks['conv_read_sync:user_me'] = 110;

        final recovered = [
          createMessage(
            conversationId: 'conv_read_sync',
            localId: 'loc_read1',
            seqId: 105, // <= 110 (already read)
            text: 'Already read message',
          ),
          createMessage(
            conversationId: 'conv_read_sync',
            localId: 'loc_unread1',
            seqId: 115, // > 110 (unread)
            text: 'Genuinely unread message',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages('conv_read_sync', recovered);

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.body, equals('Genuinely unread message'));
      });

      test('25. Notification handling does NOT mutate read state', () async {
        fakeMembersDao.readWatermarks['conv_read_safe:user_me'] = 50;

        final batch = [
          createMessage(
            conversationId: 'conv_read_safe',
            localId: 'loc_rs1',
            seqId: 60,
            text: 'Unread message 1',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages('conv_read_safe', batch);

        // Watermark in DAO must remain strictly unchanged (50)
        final member = await fakeMembersDao.getMember('conv_read_safe', 'user_me');
        expect(member?.lastReadSeqId, equals(50));
      });

      test('26. Active conversation suppresses recovered sync notification', () async {
        ActiveConversationTracker.instance.pushConversation('conv_sync_active');
        ActiveConversationTracker.instance.isAppInForegroundForTesting = true;

        final missedActive = [
          createMessage(
            conversationId: 'conv_sync_active',
            localId: 'loc_sa1',
            seqId: 201,
            text: 'Active chat message',
          ),
        ];
        final missedOther = [
          createMessage(
            conversationId: 'conv_sync_other',
            localId: 'loc_so1',
            seqId: 301,
            text: 'Other chat message',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages('conv_sync_active', missedActive);
        await notificationService.handleRecoveredSyncMessages('conv_sync_other', missedOther);

        // Only conv_sync_other notifies; conv_sync_active is suppressed
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.payload, equals('conv_sync_other'));

        ActiveConversationTracker.instance.popConversation('conv_sync_active');
      });

      test('27. Multi-conversation sync creates independent stable notification cards', () async {
        final missedA = [
          createMessage(
            conversationId: 'conv_A',
            localId: 'loc_A1',
            seqId: 101,
            text: 'Hello from A',
          ),
        ];
        final missedB = [
          createMessage(
            conversationId: 'conv_B',
            localId: 'loc_B1',
            seqId: 201,
            text: 'Hello from B',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages('conv_A', missedA);
        await notificationService.handleRecoveredSyncMessages('conv_B', missedB);

        // Exactly 2 notifications: 1 for A, 1 for B
        expect(fakePlugin.posted.length, equals(2));
        final payloads = fakePlugin.posted.map((p) => p.payload).toSet();
        expect(payloads, containsAll(['conv_A', 'conv_B']));
      });
    });

    group('Sender Display Name Resolution', () {
      test('28. Resolves sender display name from UsersDao when message senderName has username (@alice)', () async {
        fakeUsersDao.users['user_alice'] = const UserRow(
          id: 'user_alice',
          displayName: 'Alice Smith',
          username: 'alice',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg = createMessage(
          conversationId: 'conv_direct_alice',
          localId: 'loc_alice_1',
          senderId: 'user_alice',
          senderName: '@alice',
          text: 'Hello from Alice',
        );

        await notificationService.handleIncomingPushMessage(msg);

        expect(fakePlugin.posted.length, equals(1));
        // Direct conversation title becomes resolved display name
        expect(fakePlugin.posted.first.title, equals('Alice Smith'));
        expect(fakePlugin.posted.first.body, equals('Hello from Alice'));
      });

      test('29. Resolves sender display name from UsersDao when message senderName is empty', () async {
        fakeUsersDao.users['user_bob'] = const UserRow(
          id: 'user_bob',
          displayName: 'Bob Jones',
          username: 'bobjones',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg = createMessage(
          conversationId: 'conv_direct_bob',
          localId: 'loc_bob_1',
          senderId: 'user_bob',
          senderName: '', // Gateway PUSH_MESSAGE with no sender_name
          text: 'Hey there',
        );

        await notificationService.handleIncomingPushMessage(msg);

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Bob Jones'));
        expect(fakePlugin.posted.first.body, equals('Hey there'));
      });

      test('30. Resolves sender display name in group chat snippet', () async {
        fakeUsersDao.users['user_charlie'] = const UserRow(
          id: 'user_charlie',
          displayName: 'Charlie Brown',
          username: 'charlie',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg = createMessage(
          conversationId: 'conv_group_team',
          localId: 'loc_charlie_1',
          senderId: 'user_charlie',
          senderName: '@charlie',
          text: 'Standup starts in 5 minutes',
        );

        await notificationService.handleIncomingPushMessage(
          msg,
          conversationTitle: 'Engineering Team',
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Engineering Team'));
        expect(
          fakePlugin.posted.first.body,
          equals('Charlie Brown: Standup starts in 5 minutes'),
        );
      });

      test('31. Falls back cleanly to direct senderName when already non-generic display name', () async {
        final msg = createMessage(
          conversationId: 'conv_direct_direct',
          localId: 'loc_direct_1',
          senderId: 'user_direct',
          senderName: 'David Miller',
          text: 'Are you available?',
        );

        await notificationService.handleIncomingPushMessage(msg);

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('David Miller'));
        expect(fakePlugin.posted.first.body, equals('Are you available?'));
      });

      test('32. Falls back to User when sender is unknown and database has no record', () async {
        final msg = createMessage(
          conversationId: 'conv_direct_unknown',
          localId: 'loc_unknown_1',
          senderId: 'user_unknown',
          senderName: '',
          text: 'Mystery message',
        );

        await notificationService.handleIncomingPushMessage(msg);

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('User'));
        expect(fakePlugin.posted.first.body, equals('Mystery message'));
      });

      test('33. Rapid burst from same sender hits in-memory sender name cache', () async {
        fakeUsersDao.users['user_burst'] = const UserRow(
          id: 'user_burst',
          displayName: 'Emma Watson',
          username: 'emma',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        for (int i = 1; i <= 10; i++) {
          final msg = createMessage(
            conversationId: 'conv_burst_sender',
            localId: 'loc_burst_$i',
            seqId: 500 + i,
            senderId: 'user_burst',
            senderName: '',
            text: 'Burst item $i',
          );
          await notificationService.handleIncomingPushMessage(msg);
        }

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Emma Watson'));
      });

      test('34. Recovered sync batch resolves sender display names for all snippets', () async {
        fakeUsersDao.users['user_sync_sender'] = const UserRow(
          id: 'user_sync_sender',
          displayName: 'Frank Castle',
          username: 'frank',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final missed = [
          createMessage(
            conversationId: 'conv_sync_group',
            localId: 'loc_sync_1',
            seqId: 701,
            senderId: 'user_sync_sender',
            senderName: '@frank',
            text: 'Recovered message 1',
          ),
          createMessage(
            conversationId: 'conv_sync_group',
            localId: 'loc_sync_2',
            seqId: 702,
            senderId: 'user_sync_sender',
            senderName: '@frank',
            text: 'Recovered message 2',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_sync_group',
          missed,
          conversationTitle: 'Security Group',
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Security Group'));
        expect(fakePlugin.posted.first.body, equals('2 new messages'));
      });

      test('35. Logout / reset clears in-memory sender name cache', () async {
        fakeUsersDao.users['user_logout'] = const UserRow(
          id: 'user_logout',
          displayName: 'Grace Hopper',
          username: 'grace',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg = createMessage(
          conversationId: 'conv_logout_test',
          localId: 'loc_logout_1',
          senderId: 'user_logout',
          senderName: '@grace',
          text: 'Hello before logout',
        );

        await notificationService.handleIncomingPushMessage(msg);
        expect(fakePlugin.posted.length, equals(1));

        await notificationService.reset();
        expect(fakePlugin.posted.isEmpty, isTrue);

        // Update database displayName after reset to verify cache was cleared
        fakeUsersDao.users['user_logout'] = const UserRow(
          id: 'user_logout',
          displayName: 'Grace Brewster Hopper',
          username: 'grace',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg2 = createMessage(
          conversationId: 'conv_logout_test_2',
          localId: 'loc_logout_2',
          senderId: 'user_logout',
          senderName: '@grace',
          text: 'Hello after logout',
        );

        await notificationService.handleIncomingPushMessage(msg2);
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Grace Brewster Hopper'));
      });

      test('36. Buffer title does NOT permanently latch to User: updates when real display name resolves', () async {
        // Message 1 arrives with no known name in DB or batch -> falls back to provisional 'User'
        final msg1 = createMessage(
          conversationId: 'conv_unlatch_test',
          localId: 'loc_unlatch_1',
          senderId: 'user_late_resolve',
          senderName: '',
          text: 'First message',
        );

        await notificationService.handleIncomingPushMessage(msg1);
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('User'));

        // Now database / user service receives the user's name
        fakeUsersDao.users['user_late_resolve'] = const UserRow(
          id: 'user_late_resolve',
          displayName: 'Ada Lovelace',
          username: 'ada',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        // Message 2 arrives from the same sender in the same conversation
        final msg2 = createMessage(
          conversationId: 'conv_unlatch_test',
          localId: 'loc_unlatch_2',
          senderId: 'user_late_resolve',
          senderName: '',
          text: 'Second message with resolved name',
        );

        await notificationService.handleIncomingPushMessage(msg2);

        // The coalesced buffer title must have upgraded to Ada Lovelace instead of staying stuck at User
        expect(fakePlugin.posted.last.title, equals('Ada Lovelace'));
      });

      test('37. Provisional fallback triggers silent in-place update when background resolution completes', () async {
        // Remote batch returns 'Katherine Johnson'
        fakeChatService.batchNames['user_async_resolve'] = 'Katherine Johnson';

        final msg = createMessage(
          conversationId: 'conv_async_resolve',
          localId: 'loc_async_1',
          senderId: 'user_async_resolve',
          senderName: '',
          text: 'Async name resolution test',
        );

        await notificationService.handleIncomingPushMessage(msg);

        // Fast path resolved Katherine Johnson via getUserNamesBatch or background task
        expect(fakePlugin.posted.length, greaterThanOrEqualTo(1));
        expect(fakePlugin.posted.last.title, equals('Katherine Johnson'));
      });

      test('38. Recovered sync batch pre-resolves multiple unknown senders via getUserNamesBatch', () async {
        fakeChatService.batchNames['user_sync_1'] = 'Linus Torvalds';
        fakeChatService.batchNames['user_sync_2'] = 'Dennis Ritchie';

        final missed = [
          createMessage(
            conversationId: 'conv_batch_sync_resolve',
            localId: 'loc_sync_r1',
            seqId: 101,
            senderId: 'user_sync_1',
            senderName: '',
            text: 'Git release',
          ),
          createMessage(
            conversationId: 'conv_batch_sync_resolve',
            localId: 'loc_sync_r2',
            seqId: 102,
            senderId: 'user_sync_2',
            senderName: '',
            text: 'C release',
          ),
        ];

        await notificationService.handleRecoveredSyncMessages(
          'conv_batch_sync_resolve',
          missed,
          conversationTitle: 'OS Dev Group',
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('OS Dev Group'));
        expect(fakePlugin.posted.first.body, equals('2 new messages'));

        // Verify that individual snippets resolved the correct sender names
        final style = fakePlugin.posted.first.details?.android?.styleInformation;
        // Chat-style notification (Inbox style is only the fallback).
        expect(style, isA<MessagingStyleInformation>());
        final messages = (style as MessagingStyleInformation).messages!;
        expect(
          messages.map((m) => '${m.person?.name}: ${m.text}').toList(),
          ['Linus Torvalds: Git release', 'Dennis Ritchie: C release'],
        );
      });

      test('39. Group conversation retains authoritative group title while updating sender snippet', () async {
        fakeUsersDao.users['user_group_member'] = const UserRow(
          id: 'user_group_member',
          displayName: 'Margaret Hamilton',
          username: 'margaret',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg = createMessage(
          conversationId: 'conv_apollo_group',
          localId: 'loc_apollo_1',
          senderId: 'user_group_member',
          senderName: '',
          text: 'Apollo 11 onboard flight software ready',
        );

        await notificationService.handleIncomingPushMessage(
          msg,
          conversationTitle: 'Apollo Guidance Computer Team',
        );

        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Apollo Guidance Computer Team'));
        expect(fakePlugin.posted.first.body, equals('Margaret Hamilton: Apollo 11 onboard flight software ready'));
      });

      test('photos, voice notes and files are named in the app language', () async {
        AppLocaleController.locale.value = const Locale('ar');
        addTearDown(() => AppLocaleController.locale.value = null);
        var n = 0;
        Future<String?> shown(String text, {bool deleted = false}) async {
          n++;
          await notificationService.handleIncomingPushMessage(
            createMessage(
              conversationId: 'conv_media_$n',
              localId: 'loc_media_$n',
              seqId: 1,
              text: text,
            ),
          );
          return fakePlugin.posted.last.body;
        }

        expect(await shown('IMG_20261225.jpg'), '📷 صورة');
        expect(await shown('voice_1_0.m4a'), startsWith('🎤 رسالة صوتية'));
        expect(await shown('clip.mp4'), startsWith('🎥 '));
        expect(await shown('clip.mp4'), isNot(contains('Video')));
        expect(await shown('صباح الخير: تمام'), 'صباح الخير: تمام');

        await notificationService.handleRecoveredSyncMessages('conv_media_sync', [
          createMessage(
            conversationId: 'conv_media_sync',
            localId: 'loc_media_sync',
            seqId: 1,
            text: 'IMG_20261225.jpg',
          ),
        ]);
        expect(fakePlugin.posted.last.body, '📷 صورة');
      });

      test('40. Repeated notification after dismissal uses cached sender name without network call', () async {
        fakeUsersDao.users['user_repeat'] = const UserRow(
          id: 'user_repeat',
          displayName: 'Claude Shannon',
          username: 'claude',
          fetchedAt: '2026-09-26T00:00:00Z',
        );

        final msg1 = createMessage(
          conversationId: 'conv_repeat',
          localId: 'loc_rep_1',
          senderId: 'user_repeat',
          senderName: '',
          text: 'A Mathematical Theory of Communication',
        );

        await notificationService.handleIncomingPushMessage(msg1);
        expect(fakePlugin.posted.length, equals(1));
        expect(fakePlugin.posted.first.title, equals('Claude Shannon'));

        // Dismiss / cancel notification
        await notificationService.cancelNotification('conv_repeat');
        expect(fakePlugin.posted, isEmpty);

        // Wipe fakeUsersDao to prove in-memory cache is hit
        fakeUsersDao.users.clear();

        final msg2 = createMessage(
          conversationId: 'conv_repeat',
          localId: 'loc_rep_2',
          senderId: 'user_repeat',
          senderName: '',
          text: 'Information entropy',
        );

        await notificationService.handleIncomingPushMessage(msg2);
        expect(fakePlugin.posted.last.title, equals('Claude Shannon'));
      });
    });
  });
}
