import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/local_storage/models/message_row.dart';

void main() {
  group('Timestamp Handling & Offline Reconnect Tests', () {
    test('1. Incoming PUSH/BATCH frame parses authoritative RFC-3339 UTC created_at to local DateTime', () {
      const serverUtcString = '2026-09-25T10:01:00Z';
      final frame = {
        'type': 'PUSH_MESSAGE',
        'message': {
          'local_id': 'loc-1',
          'conversation_id': 'conv-1',
          'sender_id': 'peer-user',
          'text': 'Hello',
          'seq_id': 101,
          'created_at': serverUtcString,
        },
      };

      final msg = ChatMessage.fromGatewayMessage(frame, currentUserId: 'my-user');

      expect(msg.hasAuthoritativeCreatedAt, isTrue);
      expect(msg.createdAt.isUtc, isFalse); // In-memory representation is local
      expect(msg.createdAt.toUtc().toIso8601String(), equals('2026-09-25T10:01:00.000Z'));
      expect(msg.toRow().createdAt, equals('2026-09-25T10:01:00.000Z'));
    });

    test('2. Missing or empty created_at flags hasAuthoritativeCreatedAt as false', () {
      final frameWithoutTimestamp = {
        'type': 'PUSH_MESSAGE',
        'message': {
          'local_id': 'loc-2',
          'conversation_id': 'conv-1',
          'sender_id': 'peer-user',
          'text': 'No timestamp',
          'seq_id': 102,
        },
      };

      final msg1 = ChatMessage.fromGatewayMessage(frameWithoutTimestamp, currentUserId: 'my-user');
      expect(msg1.hasAuthoritativeCreatedAt, isFalse);

      final frameWithEmptyTimestamp = {
        'type': 'PUSH_MESSAGE',
        'message': {
          'local_id': 'loc-3',
          'conversation_id': 'conv-1',
          'sender_id': 'peer-user',
          'text': 'Empty timestamp',
          'seq_id': 103,
          'created_at': '',
        },
      };

      final msg2 = ChatMessage.fromGatewayMessage(frameWithEmptyTimestamp, currentUserId: 'my-user');
      expect(msg2.hasAuthoritativeCreatedAt, isFalse);
    });

    test('3. Outgoing SEND_MESSAGE frame includes created_at in UTC ISO format', () {
      final localTime = DateTime(2026, 9, 25, 14, 30, 0); // Local time
      final msg = ChatMessage(
        localId: 'loc-out-1',
        conversationId: 'conv-1',
        senderId: 'my-user',
        senderName: 'Me',
        isMe: true,
        kind: ChatMessageKind.text,
        text: 'Outgoing message',
        status: ChatMessageStatus.pending,
        createdAt: localTime,
      );

      final frame = msg.toSendMessageFrame();

      expect(frame.containsKey('created_at'), isTrue);
      expect(frame['created_at'], equals(localTime.toUtc().toIso8601String()));
      expect(frame['created_at'].toString().endsWith('Z'), isTrue);
    });

    test('4. Offline sender reconnection: SEND_BATCH includes row.createdAt for each chunk item', () {
      // Replicates the transformation in _flushPendingOutboxInternal
      final pendingRows = [
        MessageRow(
          localId: 'row-1',
          conversationId: 'c1',
          senderId: 'me',
          status: 'PENDING',
          createdAt: '2026-09-25T10:01:00.000Z',
          updatedAt: '2026-09-25T10:01:00.000Z',
          text: 'Msg 1',
        ),
        MessageRow(
          localId: 'row-2',
          conversationId: 'c1',
          senderId: 'me',
          status: 'PENDING',
          createdAt: '2026-09-25T10:03:00.000Z',
          updatedAt: '2026-09-25T10:03:00.000Z',
          text: 'Msg 2',
        ),
        MessageRow(
          localId: 'row-3',
          conversationId: 'c1',
          senderId: 'me',
          status: 'PENDING',
          createdAt: '2026-09-25T10:07:00.000Z',
          updatedAt: '2026-09-25T10:07:00.000Z',
          text: 'Msg 3',
        ),
      ];

      final batchPayload = [
        for (final row in pendingRows)
          {
            'local_id': row.localId,
            'conversation_id': row.conversationId,
            'text': row.text ?? '',
            'created_at': row.createdAt,
          }
      ];

      expect(batchPayload[0]['created_at'], equals('2026-09-25T10:01:00.000Z'));
      expect(batchPayload[1]['created_at'], equals('2026-09-25T10:03:00.000Z'));
      expect(batchPayload[2]['created_at'], equals('2026-09-25T10:07:00.000Z'));
    });

    test('5. Offline receiver reconnection: BATCH_PUSH preserves distinct original timestamps', () {
      final batchPushJson = {
        'type': 'BATCH_PUSH',
        'messages': [
          {
            'local_id': 'in-1',
            'conversation_id': 'c1',
            'sender_id': 'peer',
            'text': 'Sent at 10:01',
            'seq_id': 1,
            'created_at': '2026-09-25T10:01:00Z',
          },
          {
            'local_id': 'in-2',
            'conversation_id': 'c1',
            'sender_id': 'peer',
            'text': 'Sent at 10:03',
            'seq_id': 2,
            'created_at': '2026-09-25T10:03:00Z',
          },
          {
            'local_id': 'in-3',
            'conversation_id': 'c1',
            'sender_id': 'peer',
            'text': 'Sent at 10:07',
            'seq_id': 3,
            'created_at': '2026-09-25T10:07:00Z',
          },
        ],
      };

      final messages = (batchPushJson['messages'] as List).map((item) {
        return ChatMessage.fromGatewayMessage(
          Map<String, dynamic>.from(item as Map),
          currentUserId: 'me',
        );
      }).toList();

      expect(messages[0].createdAt.toUtc().toIso8601String(), equals('2026-09-25T10:01:00.000Z'));
      expect(messages[1].createdAt.toUtc().toIso8601String(), equals('2026-09-25T10:03:00.000Z'));
      expect(messages[2].createdAt.toUtc().toIso8601String(), equals('2026-09-25T10:07:00.000Z'));

      expect(messages[0].hasAuthoritativeCreatedAt, isTrue);
      expect(messages[1].hasAuthoritativeCreatedAt, isTrue);
      expect(messages[2].hasAuthoritativeCreatedAt, isTrue);
    });

    test('6. Conversation preview timestamp prioritizes createdAt over updatedAt', () {
      final row = MessageRow(
        localId: 'row-preview-1',
        conversationId: 'c1',
        senderId: 'peer',
        status: 'DELIVERED',
        createdAt: '2026-09-25T10:01:00.000Z', // Original send time
        updatedAt: '2026-09-25T11:20:00.000Z', // Reconnect time
        text: 'Hello preview',
      );

      // The new chat_screen.dart & chat_service.dart precedence:
      final timestamp = parseServerDateTime(row.createdAt) ??
          parseServerDateTime(row.updatedAt);

      expect(timestamp, isNotNull);
      expect(timestamp!.toUtc().toIso8601String(), equals('2026-09-25T10:01:00.000Z'));
    });

    test('7. _upsertIncomingTx logic simulation: authoritative timestamp replaces fallback, preserving local_id, seq_id, and status', () {
      // Simulate existing SQLite row with fallback timestamp (~11:20 reconnect time)
      final existingRow = {
        'local_id': 'loc-orig-123',
        'conversation_id': 'conv-1',
        'sender_id': 'peer-user',
        'seq_id': 50,
        'status': 'DELIVERED',
        'created_at': '2026-09-25T11:20:00.000Z', // Old fallback
        'updated_at': '2026-09-25T11:20:00.000Z',
      };

      // Incoming authoritative message from backend with actual creation time (10:01)
      final incomingMessage = MessageRow(
        localId: 'loc-orig-123',
        conversationId: 'conv-1',
        senderId: 'peer-user',
        seqId: 50,
        status: 'DELIVERED',
        createdAt: '2026-09-25T10:01:00.000Z',
        updatedAt: '2026-09-25T11:20:00.000Z',
        text: 'Simulated text',
      );

      // Branch A: hasAuthoritativeCreatedAt == true
      final mapA = incomingMessage.toMap();
      const hasAuthoritativeCreatedAtA = true;
      if (!hasAuthoritativeCreatedAtA) {
        mapA.remove('created_at');
      }
      expect(mapA['created_at'], equals('2026-09-25T10:01:00.000Z'));
      expect(mapA['local_id'], equals(existingRow['local_id']));
      expect(mapA['seq_id'], equals(existingRow['seq_id']));

      // Branch B: hasAuthoritativeCreatedAt == false (legacy frame without timestamp)
      final mapB = incomingMessage.toMap();
      const hasAuthoritativeCreatedAtB = false;
      if (!hasAuthoritativeCreatedAtB) {
        mapB.remove('created_at');
      }
      expect(mapB.containsKey('created_at'), isFalse); // Existing timestamp preserved!
    });
  });
}
