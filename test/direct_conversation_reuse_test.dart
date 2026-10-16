import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';

ChatMember member(String id, {bool isMe = false}) => ChatMember(
      userId: id,
      username: id,
      displayName: id,
      avatarUrl: '',
      role: ConversationRole.member,
      isMe: isMe,
    );

ChatConversation conversation(
  String id,
  ChatType type,
  List<ChatMember> members,
) =>
    ChatConversation(
      id: id,
      name: id,
      avatarUrl: '',
      lastMessage: '',
      timestamp: DateTime(2026),
      unreadCount: 0,
      isOnline: false,
      type: type,
      members: members,
    );

void main() {
  group('Reuse an existing one-to-one conversation (F-10)', () {
    final me = member('me', isMe: true);

    test('finds the direct chat with the selected person', () {
      final cached = [
        conversation('g1', ChatType.group, [me, member('ali'), member('sara')]),
        conversation('d1', ChatType.direct, [me, member('sara')]),
        conversation('d2', ChatType.direct, [me, member('ali')]),
      ];

      expect(ChatService.findDirectConversationWith(cached, 'ali')?.id, 'd2');
    });

    test('a group that contains the person is not reused', () {
      final cached = [
        conversation('g1', ChatType.group, [me, member('ali')]),
      ];

      expect(ChatService.findDirectConversationWith(cached, 'ali'), isNull);
    });

    test('returns null when no direct chat exists with that person', () {
      final cached = [
        conversation('d1', ChatType.direct, [me, member('sara')]),
      ];

      expect(ChatService.findDirectConversationWith(cached, 'ali'), isNull);
      expect(ChatService.findDirectConversationWith(const [], 'ali'), isNull);
    });

    test('ignores surrounding whitespace and blank ids', () {
      final cached = [
        conversation('d1', ChatType.direct, [me, member('ali')]),
      ];

      expect(ChatService.findDirectConversationWith(cached, ' ali ')?.id, 'd1');
      expect(ChatService.findDirectConversationWith(cached, '  '), isNull);
    });

    test('a malformed "direct" chat with extra members is not reused', () {
      final cached = [
        conversation(
          'odd',
          ChatType.direct,
          [me, member('ali'), member('sara')],
        ),
      ];

      expect(ChatService.findDirectConversationWith(cached, 'ali'), isNull);
    });
  });
}
