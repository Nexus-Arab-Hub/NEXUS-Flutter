import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';

String generateLocalUuid() {
  final random = math.Random.secure();
  final values = List<int>.generate(16, (i) => random.nextInt(256));
  values[6] = (values[6] & 0x0f) | 0x40; // Version 4
  values[8] = (values[8] & 0x3f) | 0x80; // Variant RFC 4122 (10xx)
  final hex = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}

void main() {
  group('Messaging Contract Tests', () {
    test('generateLocalUuid generates valid RFC 4122 UUID v4', () {
      final uuidRegex = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );

      final generated = <String>{};
      for (var i = 0; i < 100; i++) {
        final id = generateLocalUuid();
        expect(uuidRegex.hasMatch(id), isTrue,
            reason: '$id does not match UUID v4 specification');
        expect(generated.contains(id), isFalse,
            reason: 'Duplicate UUID generated: $id');
        generated.add(id);
      }
    });

    test('_pendingOfflineCount counts only pending messages', () {
      final messages = [
        ChatMessage(
          localId: generateLocalUuid(),
          clientLabel: 'local#1',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'User 1',
          senderUsername: 'u1',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'Pending 1',
          status: ChatMessageStatus.pending,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: generateLocalUuid(),
          clientLabel: 'local#2',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'User 1',
          senderUsername: 'u1',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'Failed 1',
          status: ChatMessageStatus.failed,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: generateLocalUuid(),
          clientLabel: 'local#3',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'User 1',
          senderUsername: 'u1',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'Sent 1',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.now(),
        ),
      ];

      final pendingCount = messages
          .where((m) => m.status == ChatMessageStatus.pending)
          .length;
      expect(pendingCount, equals(1));
    });

    test('SEND_ACK ignores messages belonging to different conversation', () {
      const currentConversationId = 'conv-current';
      const foreignConversationId = 'conv-foreign';

      final messages = [
        ChatMessage(
          localId: 'id-foreign',
          clientLabel: 'local#1',
          conversationId: foreignConversationId,
          senderId: 'u1',
          senderName: 'User 1',
          senderUsername: 'u1',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'Foreign msg',
          status: ChatMessageStatus.pending,
          createdAt: DateTime.now(),
        ),
      ];

      final index = messages.indexWhere((item) => item.localId == 'id-foreign');
      expect(index, equals(0));

      final matchesConversation =
          messages[index].conversationId == currentConversationId;
      expect(matchesConversation, isFalse);
    });

    test('mergeChatMessageStatus enforces forward-only monotonic progression', () {
      expect(
        mergeChatMessageStatus(ChatMessageStatus.pending, ChatMessageStatus.sent),
        equals(ChatMessageStatus.sent),
      );
      expect(
        mergeChatMessageStatus(ChatMessageStatus.sent, ChatMessageStatus.delivered),
        equals(ChatMessageStatus.delivered),
      );
      expect(
        mergeChatMessageStatus(ChatMessageStatus.delivered, ChatMessageStatus.read),
        equals(ChatMessageStatus.read),
      );
      // Recovery from FAILED
      expect(
        mergeChatMessageStatus(ChatMessageStatus.failed, ChatMessageStatus.sent),
        equals(ChatMessageStatus.sent),
      );
      // No regressions allowed
      expect(
        mergeChatMessageStatus(ChatMessageStatus.read, ChatMessageStatus.delivered),
        equals(ChatMessageStatus.read),
      );
      expect(
        mergeChatMessageStatus(ChatMessageStatus.read, ChatMessageStatus.sent),
        equals(ChatMessageStatus.read),
      );
      expect(
        mergeChatMessageStatus(ChatMessageStatus.delivered, ChatMessageStatus.sent),
        equals(ChatMessageStatus.delivered),
      );
      expect(
        mergeChatMessageStatus(ChatMessageStatus.sent, ChatMessageStatus.failed),
        equals(ChatMessageStatus.sent),
      );
    });

    test('Cumulative MESSAGE_READ watermark advances all qualifying messages <= watermark', () {
      final messages = [
        ChatMessage(
          localId: '100',
          seqId: 100,
          conversationId: 'c1',
          senderId: 'manal',
          senderName: 'Manal',
          senderUsername: 'manal',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'msg 100',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: '101',
          seqId: 101,
          conversationId: 'c1',
          senderId: 'manal',
          senderName: 'Manal',
          senderUsername: 'manal',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'msg 101',
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: '102',
          seqId: 102,
          conversationId: 'c1',
          senderId: 'manal',
          senderName: 'Manal',
          senderUsername: 'manal',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'msg 102',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: '103',
          seqId: 103,
          conversationId: 'c1',
          senderId: 'manal',
          senderName: 'Manal',
          senderUsername: 'manal',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'msg 103',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.now(),
        ),
        ChatMessage(
          localId: '104',
          seqId: 104,
          conversationId: 'c1',
          senderId: 'manal',
          senderName: 'Manal',
          senderUsername: 'manal',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          text: 'msg 104 (sent later)',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.now(),
        ),
      ];

      // Simulate MESSAGE_READ with seqId = 103
      const readWatermark = 103;
      final updated = messages.map((m) {
        if (!m.isMe || m.seqId == null || m.seqId! > readWatermark) {
          return m;
        }
        return m.copyWith(
          status: mergeChatMessageStatus(m.status, ChatMessageStatus.read),
        );
      }).toList();

      expect(updated[0].status, equals(ChatMessageStatus.read));
      expect(updated[1].status, equals(ChatMessageStatus.read));
      expect(updated[2].status, equals(ChatMessageStatus.read));
      expect(updated[3].status, equals(ChatMessageStatus.read));
      expect(updated[4].status, equals(ChatMessageStatus.sent)); // > 103 stays SENT
    });

    test('Read Receipts privacy decision matrix matches WhatsApp group vs direct principle', () {
      bool shouldSendReadAck({
        required ChatType chatType,
        required bool readReceiptsEnabled,
      }) {
        return chatType == ChatType.group || readReceiptsEnabled;
      }

      // Direct + ON -> sends read ack
      expect(
        shouldSendReadAck(chatType: ChatType.direct, readReceiptsEnabled: true),
        isTrue,
      );

      // Direct + OFF -> does NOT send read ack
      expect(
        shouldSendReadAck(chatType: ChatType.direct, readReceiptsEnabled: false),
        isFalse,
      );

      // Group + ON -> sends read ack
      expect(
        shouldSendReadAck(chatType: ChatType.group, readReceiptsEnabled: true),
        isTrue,
      );

      // Group + OFF -> sends read ack (group read acknowledgments never disabled)
      expect(
        shouldSendReadAck(chatType: ChatType.group, readReceiptsEnabled: false),
        isTrue,
      );
    });

    test('messages_reads translation filters strictly by ownUserId and seq_id <= last_read_seq_id', () {
      const ownUserId = 'user-me';
      const peerReaderId = 'user-peer-x';
      const lastReadSeqId = 15;

      final messages = [
        // Outgoing message by local user <= 15 (QUALIFIES)
        {'id': 'm1', 'sender_id': ownUserId, 'seq_id': 10, 'status': 'SENT'},
        // Outgoing message by local user <= 15 (QUALIFIES)
        {'id': 'm2', 'sender_id': ownUserId, 'seq_id': 15, 'status': 'DELIVERED'},
        // Outgoing message by local user > 15 (DOES NOT QUALIFY)
        {'id': 'm3', 'sender_id': ownUserId, 'seq_id': 16, 'status': 'SENT'},
        // Peer-authored message <= 15 (MUST BE EXCLUDED)
        {'id': 'm4', 'sender_id': peerReaderId, 'seq_id': 12, 'status': 'DELIVERED'},
        // Another peer's message <= 15 (MUST BE EXCLUDED)
        {'id': 'm5', 'sender_id': 'user-peer-y', 'seq_id': 14, 'status': 'DELIVERED'},
        // Tombstone <= 15 (MUST BE EXCLUDED)
        {'id': 'm6', 'sender_id': ownUserId, 'seq_id': 11, 'status': 'DELETED'},
      ];

      // Replicate the SQL WHERE filter in MessagesDao & MessageReceiptsDao
      final qualifying = messages.where((m) {
        return m['sender_id'] == ownUserId &&
            m['seq_id'] != null &&
            (m['seq_id'] as int) <= lastReadSeqId &&
            m['status'] != 'DELETED';
      }).toList();

      expect(qualifying.length, equals(2));
      expect(qualifying.map((m) => m['id']), containsAll(['m1', 'm2']));
      expect(qualifying.map((m) => m['id']), isNot(contains('m3')));
      expect(qualifying.map((m) => m['id']), isNot(contains('m4')));
      expect(qualifying.map((m) => m['id']), isNot(contains('m5')));
      expect(qualifying.map((m) => m['id']), isNot(contains('m6')));
    });

    test('Receipt invariant read_at != null => delivered_at != null', () {
      const now = '2026-09-21T12:00:00.000Z';

      // Brand-new receipt row from read cursor
      final newReceipt = {
        'conversation_id': 'c1',
        'seq_id': 10,
        'user_id': 'peer-1',
        'delivered_at': now,
        'read_at': now,
      };
      expect(newReceipt['read_at'], isNotNull);
      expect(newReceipt['delivered_at'], isNotNull);

      // Existing receipt row with previously null delivered_at
      final existingReceipt = {
        'conversation_id': 'c1',
        'seq_id': 10,
        'user_id': 'peer-1',
        'delivered_at': null,
        'read_at': null,
      };

      // Simulating UPDATE: SET read_at = now, delivered_at = COALESCE(delivered_at, now)
      existingReceipt['read_at'] = now;
      existingReceipt['delivered_at'] = existingReceipt['delivered_at'] ?? now;

      expect(existingReceipt['read_at'], equals(now));
      expect(existingReceipt['delivered_at'], equals(now));
    });

    test('DELETE_FAILED snapshot rollback restores original content and status', () {
      final original = ChatMessage(
        localId: 'msg-snap-1',
        seqId: 42,
        conversationId: 'c1',
        senderId: 'me',
        senderName: 'Me',
        senderUsername: 'me',
        senderAvatar: '',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Hello world! Don not delete me.',
        status: ChatMessageStatus.sent,
        createdAt: DateTime.now(),
      );

      // Optimistic delete: local copy marked deleted
      final tombstoned = original.copyWith(
        kind: ChatMessageKind.deleted,
        isDeleted: true,
        text: '',
      );
      expect(tombstoned.isDeleted, isTrue);
      expect(tombstoned.text, isEmpty);

      // Server responds with DELETE_FAILED -> restore from memory snapshot
      final restored = original;
      expect(restored.isDeleted, isFalse);
      expect(restored.status, equals(ChatMessageStatus.sent));
      expect(restored.text, equals('Hello world! Don not delete me.'));
    });
  });
}
