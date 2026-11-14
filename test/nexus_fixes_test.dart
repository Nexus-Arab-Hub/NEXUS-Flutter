import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Issue 1: Task Deadline Persistence & Deserialization', () {
    setUp(() {
      WorkspaceTask.clearDeadlineCache();
    });

    test('parses deadline from standard "deadline" field (ISO 8601)', () {
      final json = {
        'id': 'task-1',
        'title': 'Math Homework',
        'deadline': '2026-11-01T12:00:00.000Z',
      };
      final task = WorkspaceTask.fromJson(json);
      expect(task.deadline, isNotNull);
      expect(task.deadline!.toUtc(), DateTime.utc(2026, 11, 1, 12, 0, 0));
    });

    test('parses deadline from known legacy aliases: due_date, dueDate, due', () {
      final json1 = {
        'id': 'task-2',
        'title': 'History Essay',
        'due_date': '2026-11-05T15:30:00.000Z',
      };
      expect(
        WorkspaceTask.fromJson(json1).deadline?.toUtc(),
        DateTime.utc(2026, 11, 5, 15, 30, 0),
      );

      final json2 = {
        'id': 'task-3',
        'title': 'Science Project',
        'dueDate': '2026-11-10T09:00:00.000Z',
      };
      expect(
        WorkspaceTask.fromJson(json2).deadline?.toUtc(),
        DateTime.utc(2026, 11, 10, 9, 0, 0),
      );

      final json3 = {
        'id': 'task-4',
        'title': 'Art Assignment',
        'due': '2026-11-15T18:00:00.000Z',
      };
      expect(
        WorkspaceTask.fromJson(json3).deadline?.toUtc(),
        DateTime.utc(2026, 11, 15, 18, 0, 0),
      );
    });

    test('parses deadline from epoch numbers (seconds & milliseconds) and protobuf maps', () {
      // Milliseconds
      final jsonMillis = {
        'id': 'task-5',
        'deadline': 1793534400000, // 2026-11-01T12:00:00Z
      };
      expect(
        WorkspaceTask.fromJson(jsonMillis).deadline?.toUtc(),
        DateTime.utc(2026, 11, 1, 12, 0, 0),
      );

      // Seconds
      final jsonSec = {
        'id': 'task-6',
        'deadline': 1793534400,
      };
      expect(
        WorkspaceTask.fromJson(jsonSec).deadline?.toUtc(),
        DateTime.utc(2026, 11, 1, 12, 0, 0),
      );

      // Protobuf timestamp map: {seconds, nanos}
      final jsonProto = {
        'id': 'task-7',
        'deadline': {'seconds': 1793534400, 'nanos': 0},
      };
      expect(
        WorkspaceTask.fromJson(jsonProto).deadline?.toUtc(),
        DateTime.utc(2026, 11, 1, 12, 0, 0),
      );
    });

    test('caches deadline in session and backfills when server omits it', () {
      const taskId = 'task-cached-1';
      final deadline = DateTime.utc(2026, 12, 25, 23, 59, 0);

      // First response contains deadline (model normalizes to local time internally)
      final taskWithDeadline = WorkspaceTask.fromJson({
        'id': taskId,
        'title': 'Final Project',
        'deadline': deadline.toIso8601String(),
      });
      // Compare in UTC to be timezone-agnostic
      expect(taskWithDeadline.deadline?.toUtc(), equals(deadline));
      expect(WorkspaceTask.getCachedDeadline(taskId)?.toUtc(), equals(deadline));

      // Subsequent response (e.g. from ListTasks or submit) omits deadline
      final taskWithoutDeadline = WorkspaceTask.fromJson({
        'id': taskId,
        'title': 'Final Project',
        // 'deadline' is omitted / null
      });

      // The cached deadline is automatically backfilled — still the same instant
      expect(taskWithoutDeadline.deadline?.toUtc(), equals(deadline));
    });

    test('handles missing or null deadline safely without inventing defaults', () {
      final json = {
        'id': 'task-no-deadline',
        'title': 'Optional Task',
        'deadline': null,
      };
      final task = WorkspaceTask.fromJson(json);
      expect(task.deadline, isNull);
    });
  });

  group('Issue 2: Chat Message Retry Timing (30-second delay)', () {
    test('message created less than 30s ago is not eligible for retry', () {
      final now = DateTime.utc(2026, 10, 15, 12, 0, 30);
      final message = ChatMessage(
        localId: 'msg-recent',
        clientLabel: 'l-1',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Hello',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.utc(2026, 10, 15, 12, 0, 15), // 15 seconds ago
      );

      expect(message.isEligibleForRetry(now: now), isFalse);
      expect(message.remainingRetryDelay(now: now).inSeconds, equals(15));
    });

    test('message created 30s or more ago is eligible for retry', () {
      final now = DateTime.utc(2026, 10, 15, 12, 1, 0);
      final message = ChatMessage(
        localId: 'msg-old',
        clientLabel: 'l-2',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Hello again',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.utc(2026, 10, 15, 12, 0, 0), // 60 seconds ago
      );

      expect(message.isEligibleForRetry(now: now), isTrue);
      expect(message.remainingRetryDelay(now: now), equals(Duration.zero));
    });

    test('retrying sets lastAttemptAt and does NOT overwrite original createdAt', () {
      final originalCreated = DateTime.utc(2026, 10, 15, 12, 0, 0);
      final retryAttempt = DateTime.utc(2026, 10, 15, 12, 1, 0);

      final originalMessage = ChatMessage(
        localId: 'msg-retry',
        clientLabel: 'l-3',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Retrying message',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: originalCreated,
      );

      final retriedMessage = originalMessage.copyWith(
        status: ChatMessageStatus.pending,
        lastAttemptAt: retryAttempt,
      );

      // createdAt remains stable
      expect(retriedMessage.createdAt, equals(originalCreated));
      expect(retriedMessage.lastAttemptAt, equals(retryAttempt));
      expect(retriedMessage.effectiveLastAttemptAt, equals(retryAttempt));

      // At 15 seconds after retry attempt, it should NOT be eligible
      final checkAt15s = DateTime.utc(2026, 10, 15, 12, 1, 15);
      expect(retriedMessage.isEligibleForRetry(now: checkAt15s), isFalse);
      expect(retriedMessage.remainingRetryDelay(now: checkAt15s).inSeconds, equals(15));

      // At 30 seconds after retry attempt, it becomes eligible
      final checkAt30s = DateTime.utc(2026, 10, 15, 12, 1, 30);
      expect(retriedMessage.isEligibleForRetry(now: checkAt30s), isTrue);
    });

    test('acknowledged messages and other users messages are never eligible for retry', () {
      final now = DateTime.utc(2026, 10, 15, 12, 5, 0);

      // Acknowledged with seqId
      final ackedMessage = ChatMessage(
        localId: 'msg-acked',
        clientLabel: 'l-4',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Sent message',
        status: ChatMessageStatus.sent,
        seqId: 42,
        createdAt: DateTime.utc(2026, 10, 15, 12, 0, 0),
      );
      expect(ackedMessage.isEligibleForRetry(now: now), isFalse);

      // From another user
      final otherUserMessage = ChatMessage(
        localId: 'msg-other',
        clientLabel: 'l-5',
        conversationId: 'conv-1',
        senderId: 'user-other',
        senderName: 'Other',
        senderUsername: 'other',
        senderAvatar: '',
        isMe: false,
        kind: ChatMessageKind.text,
        text: 'Incoming message',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.utc(2026, 10, 15, 12, 0, 0),
      );
      expect(otherUserMessage.isEligibleForRetry(now: now), isFalse);
    });
  });

  group('Issue 3: Delete Option for Failed or Unsent Messages', () {
    test('canDeleteUnsentMessage returns true only for current users unsent messages', () {
      final myFailedMessage = ChatMessage(
        localId: 'msg-fail-del',
        clientLabel: 'l-6',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Failed message to delete',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.now(),
      );
      expect(myFailedMessage.canDeleteUnsentMessage, isTrue);

      final otherFailedMessage = myFailedMessage.copyWith(isMe: false);
      expect(otherFailedMessage.canDeleteUnsentMessage, isFalse);

      final sentMessage = myFailedMessage.copyWith(
        status: ChatMessageStatus.sent,
        seqId: 10,
      );
      expect(sentMessage.canDeleteUnsentMessage, isFalse);
      expect(sentMessage.canRequestDeletionFromClient, isTrue);
    });

    testWidgets('failure action line shows Delete beside Retry when eligible', (tester) async {
      final oldMessage = ChatMessage(
        localId: 'msg-ui-1',
        clientLabel: 'l-7',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Old failed message',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.now().subtract(const Duration(seconds: 40)), // > 30s
      );

      var retryCalled = false;
      var deleteCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: oldMessage,
              isHighlighted: false,
              searchQuery: '',
              onDoubleTap: () {},
              onRetry: () => retryCalled = true,
              onDeleteUnsent: () => deleteCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Not sent'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      expect(retryCalled, isTrue);

      await tester.tap(find.text('Delete'));
      expect(deleteCalled, isTrue);
    });

    testWidgets('failure action line shows Delete even when Retry is not yet available (< 30s)', (tester) async {
      final recentMessage = ChatMessage(
        localId: 'msg-ui-2',
        clientLabel: 'l-8',
        conversationId: 'conv-1',
        senderId: 'user-me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Recent failed message',
        status: ChatMessageStatus.failed,
        seqId: null,
        createdAt: DateTime.now().subtract(const Duration(seconds: 5)), // < 30s
      );

      var deleteCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: recentMessage,
              isHighlighted: false,
              searchQuery: '',
              onDoubleTap: () {},
              onRetry: () {},
              onDeleteUnsent: () => deleteCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Not sent'), findsOneWidget);
      expect(find.text('Retry'), findsNothing); // Hidden before 30 seconds
      expect(find.text('Delete'), findsOneWidget); // Available immediately

      await tester.tap(find.text('Delete'));
      expect(deleteCalled, isTrue);
    });

    test('ChatService.isUnsentMessageDeleted tracks deleted local IDs', () async {
      // In-memory storage stand-ins: unmocked platform calls never answer
      // once widget tests have run in this file. No session is stored, so
      // the local row delete fails fast (and is caught) by design.
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      expect(ChatService.isUnsentMessageDeleted('test-del-123'), isFalse);
      await ChatService.shared.deleteUnsentMessage('test-del-123');
      expect(ChatService.isUnsentMessageDeleted('test-del-123'), isTrue);
    });
  });

  group('Issue 4: Chat Header Navigation to Conversation Information', () {
    test('ChatConversation model distinguishes direct and group chats', () {
      final directChat = ChatConversation(
        id: 'conv-direct-1',
        name: 'Alice',
        avatarUrl: '',
        lastMessage: 'Hello',
        timestamp: DateTime.now(),
        unreadCount: 0,
        isOnline: false,
        type: ChatType.direct,
      );
      expect(directChat.isGroup, isFalse);

      final groupChat = ChatConversation(
        id: 'conv-group-1',
        name: 'Project Team',
        avatarUrl: '',
        lastMessage: 'Team meeting',
        timestamp: DateTime.now(),
        unreadCount: 0,
        isOnline: false,
        type: ChatType.group,
      );
      expect(groupChat.isGroup, isTrue);
    });
  });
}
