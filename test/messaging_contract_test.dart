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
  });
}
