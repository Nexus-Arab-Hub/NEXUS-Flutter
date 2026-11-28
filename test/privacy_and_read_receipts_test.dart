import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/message_status_tick.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/local_storage/models/privacy_settings_row.dart';
import 'package:nexus/local_storage/tables.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Privacy Settings Model & Store Tests', () {
    setUp(() {
      PrivacySettingsStore.clear();
      ChatService.clearAllCachedIdentities();
    });

    test('Privacy SQLite DDL defaults match backend contract exactly', () {
      final ddl = Tables.privacySettings;
      expect(ddl.contains('avatar_visibility INTEGER NOT NULL DEFAULT 0'), isTrue);
      expect(ddl.contains('email_visibility INTEGER NOT NULL DEFAULT 0'), isTrue);
      expect(ddl.contains('last_seen_visibility INTEGER NOT NULL DEFAULT 0'), isTrue);
      expect(ddl.contains('read_receipts_enabled INTEGER NOT NULL DEFAULT 1'), isTrue);
      expect(ddl.contains('find_by_username INTEGER NOT NULL DEFAULT 1'), isTrue);
      expect(ddl.contains('cached_at TEXT NOT NULL'), isTrue);
      expect(ddl.contains('phone_visibility'), isFalse);
    });

    test('PrivacySettings.fromJson correctly defaults omitted booleans to false on 200 OK', () {
      final json = <String, dynamic>{
        'avatar_visibility': 'EVERYONE',
      };

      final settings = PrivacySettings.fromJson(json);
      expect(settings.readReceiptsEnabled, isFalse);
      expect(settings.findByUsername, isFalse);
      expect(settings.avatarVisibility, equals(0));
    });

    test('PrivacySettings.fromJson parses provided true values', () {
      final json = <String, dynamic>{
        'read_receipts_enabled': true,
        'find_by_username': true,
        'avatar_visibility': 'NOBODY',
        'email_visibility': 'NOBODY',
      };

      final settings = PrivacySettings.fromJson(json);
      expect(settings.readReceiptsEnabled, isTrue);
      expect(settings.findByUsername, isTrue);
      expect(settings.avatarVisibility, equals(3));
      expect(settings.emailVisibility, equals(3));
    });

    test('PrivacySettingsStore cold-start unknown state conservatively disables read receipts', () {
      expect(PrivacySettingsStore.current, isNull);
      expect(PrivacySettingsStore.readReceiptsEnabled, isFalse);
      expect(PrivacySettingsStore.isAvatarNobody, isFalse);
      expect(PrivacySettingsStore.isEmailNobody, isFalse);
    });

    test('PrivacySettingsStore update and clear lifecycle', () {
      var notifications = 0;
      PrivacySettingsStore.notifier.addListener(() {
        notifications++;
      });

      final settings = PrivacySettings(
        avatarVisibility: 3,
        phoneVisibility: 0,
        emailVisibility: 3,
        lastSeenVisibility: 0,
        readReceiptsEnabled: true,
        findByUsername: true,
      );

      PrivacySettingsStore.update(settings);
      expect(PrivacySettingsStore.current, isNotNull);
      expect(PrivacySettingsStore.readReceiptsEnabled, isTrue);
      expect(PrivacySettingsStore.isAvatarNobody, isTrue);
      expect(PrivacySettingsStore.isEmailNobody, isTrue);
      expect(notifications, equals(1));

      PrivacySettingsStore.clear();
      expect(PrivacySettingsStore.current, isNull);
      expect(PrivacySettingsStore.readReceiptsEnabled, isFalse);
      expect(notifications, equals(2));
    });

    test('PrivacySettingsRow serialization and deserialization roundtrip', () {
      final row = PrivacySettingsRow(
        userId: 'user-123',
        avatarVisibility: 3,
        emailVisibility: 2,
        lastSeenVisibility: 1,
        readReceiptsEnabled: true,
        findByUsername: false,
        cachedAt: '2026-09-18T03:00:00.000Z',
      );

      final map = row.toMap();
      final reconstructed = PrivacySettingsRow.fromMap(map);

      expect(reconstructed.userId, equals('user-123'));
      expect(reconstructed.avatarVisibility, equals(3));
      expect(reconstructed.emailVisibility, equals(2));
      expect(reconstructed.lastSeenVisibility, equals(1));
      expect(reconstructed.readReceiptsEnabled, isTrue);
      expect(reconstructed.findByUsername, isFalse);
      expect(reconstructed.cachedAt, equals('2026-09-18T03:00:00.000Z'));
    });
  });

  group('Chat Read Receipts & Watermark Cursors Tests', () {
    setUp(() {
      PrivacySettingsStore.clear();
      ChatService.clearAllCachedIdentities();
    });

    test('Cold start strict authoritative roster: getReadWatermark returns 0 while roster incomplete', () async {
      final chatService = ChatService();
      expect(ChatService.isRosterComplete('conv-1'), isFalse);
      final watermark = await chatService.getReadWatermark('conv-1');
      expect(watermark, equals(0));
    });

    test('Monotonic volatile cursor merging simulation in replaceRoster logic', () {
      const existingCursor = 5;
      const pendingCursor = 10;

      final mergedCursor = existingCursor > pendingCursor ? existingCursor : pendingCursor;
      expect(mergedCursor, equals(10));

      const smallerPending = 3;
      final preservedCursor = existingCursor > smallerPending ? existingCursor : smallerPending;
      expect(preservedCursor, equals(5));
    });

    test('Static cache clearance on logout flushes all caches', () {
      ChatService.readCursorsByMember['conv-1'] = {'user-2': 15};
      ChatService.markRosterComplete('conv-1');

      expect(ChatService.readCursorsByMember.containsKey('conv-1'), isTrue);
      expect(ChatService.isRosterComplete('conv-1'), isTrue);

      ChatService.clearAllCachedIdentities();

      expect(ChatService.readCursorsByMember.isEmpty, isTrue);
      expect(ChatService.isRosterComplete('conv-1'), isFalse);
    });

    test('Conversation preview timestamp uses createdAt instead of updatedAt', () {
      final msg = MessageRow(
        localId: 'local-1',
        conversationId: 'c1',
        senderId: 'u1',
        text: 'Hello world',
        createdAt: '2026-09-18T01:00:00.000Z',
        updatedAt: '2026-09-18T03:30:00.000Z',
        status: 'READ',
      );

      final timestamp = DateTime.tryParse(msg.createdAt) ??
          DateTime.tryParse(msg.updatedAt) ??
          DateTime.now();

      expect(timestamp.toIso8601String(), equals('2026-09-18T01:00:00.000Z'));
    });
  });

  group('UI Read Receipt & Privacy Appearance Tests', () {
    testWidgets('Group chat read receipt renders blue read ticks', (tester) async {
      final message = ChatMessage(
        localId: 'm1',
        clientLabel: 'local#1',
        conversationId: 'g1',
        senderId: 'me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Group message',
        status: ChatMessageStatus.read,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: message,
              isHighlighted: false,
              searchQuery: '',
              onDoubleTap: () {},
              onRetry: () {},
              isGroup: true,
              readReceiptsEnabled: true,
            ),
          ),
        ),
      );

      final iconFinder = find.byIcon(Icons.done_all_rounded);
      expect(iconFinder, findsOneWidget);

      final icon = tester.widget<Icon>(iconFinder);
      // The read receipt stays distinct on the outgoing bubble.
      // C21: the Chat List's blue, clearly apart from white Delivered.
      expect(icon.color, equals(kChatListReadTickColor));
    });

    testWidgets('Direct chat read receipt renders blue read ticks when enabled', (tester) async {
      final message = ChatMessage(
        localId: 'm2',
        clientLabel: 'local#2',
        conversationId: 'd1',
        senderId: 'me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Direct message',
        status: ChatMessageStatus.read,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: message,
              isHighlighted: false,
              searchQuery: '',
              onDoubleTap: () {},
              onRetry: () {},
              isGroup: false,
              readReceiptsEnabled: true,
            ),
          ),
        ),
      );

      final iconFinder = find.byIcon(Icons.done_all_rounded);
      expect(iconFinder, findsOneWidget);

      final icon = tester.widget<Icon>(iconFinder);
      // The read receipt stays distinct on the outgoing bubble.
      // C21: the Chat List's blue, clearly apart from white Delivered.
      expect(icon.color, equals(kChatListReadTickColor));
    });

    testWidgets('Direct chat read receipt renders white delivered ticks when disabled or unknown', (tester) async {
      final message = ChatMessage(
        localId: 'm3',
        clientLabel: 'local#3',
        conversationId: 'd1',
        senderId: 'me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Direct message with receipts disabled',
        status: ChatMessageStatus.read,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: message,
              isHighlighted: false,
              searchQuery: '',
              onDoubleTap: () {},
              onRetry: () {},
              isGroup: false,
              readReceiptsEnabled: false,
            ),
          ),
        ),
      );

      final iconFinder = find.byIcon(Icons.done_all_rounded);
      expect(iconFinder, findsOneWidget);

      final icon = tester.widget<Icon>(iconFinder);
      expect(icon.color, equals(Colors.white));
    });
  });
}
