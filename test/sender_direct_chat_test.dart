import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/direct_chat.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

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

/// Tapping a sender's photo in a group: "Message" opens the existing direct
/// chat with them, or creates one, never a duplicate.
void main() {
  final me = member('me', isMe: true);

  group('resolveDirectConversation', () {
    late List<String> calls;

    Future<({ChatConversation conversation, bool created})> resolve({
      List<ChatConversation> cached = const [],
      List<ChatConversation> remote = const [],
      bool remoteFails = false,
      bool loadFails = false,
      bool createFails = false,
    }) {
      return resolveDirectConversation(
        peerId: 'ali',
        cached: () async {
          calls.add('cached');
          return cached;
        },
        remote: () async {
          calls.add('remote');
          if (remoteFails) throw Exception('offline');
          return remote;
        },
        create: () async {
          calls.add('create');
          if (createFails) throw Exception('server error');
          return 'new-dm';
        },
        load: (id) async {
          calls.add('load $id');
          if (loadFails) throw Exception('not yet');
          return conversation(id, ChatType.direct, [me, member('ali')]);
        },
        fallback: (id) {
          calls.add('fallback $id');
          return conversation(id, ChatType.direct, [member('ali')]);
        },
      );
    }

    setUp(() => calls = []);

    test('an existing chat on this phone is opened, nothing else asked',
        () async {
      final result = await resolve(cached: [
        conversation('g1', ChatType.group, [me, member('ali'), member('sara')]),
        conversation('d1', ChatType.direct, [me, member('ali')]),
      ]);

      expect(result.conversation.id, 'd1');
      expect(result.created, isFalse);
      expect(calls, ['cached']);
    });

    test('a chat only the server knows (other device) is reused', () async {
      final result = await resolve(remote: [
        conversation('d9', ChatType.direct, [me, member('ali')]),
      ]);

      expect(result.conversation.id, 'd9');
      expect(result.created, isFalse);
      expect(calls, ['cached', 'remote']);
    });

    test('no chat yet: one is created and loaded', () async {
      final result = await resolve(cached: [
        // Being in a group together is not a direct chat.
        conversation('g1', ChatType.group, [me, member('ali')]),
      ]);

      expect(result.conversation.id, 'new-dm');
      expect(result.created, isTrue);
      expect(calls, ['cached', 'remote', 'create', 'load new-dm']);
    });

    test('offline server list: still creates the chat', () async {
      final result = await resolve(remoteFails: true);

      expect(result.created, isTrue);
      expect(calls, contains('create'));
    });

    test('created but not loadable yet: the stand-in is used', () async {
      final result = await resolve(loadFails: true);

      expect(result.conversation.id, 'new-dm');
      expect(calls.last, 'fallback new-dm');
    });

    test('a failed create is reported to the caller', () async {
      await expectLater(resolve(createFails: true), throwsException);
    });
  });

  group('sender photo in a group message', () {
    ChatMessage incoming() => ChatMessage(
          localId: 'm1',
          conversationId: 'g1',
          senderId: 'ali',
          senderName: 'Ali',
          isMe: false,
          kind: ChatMessageKind.text,
          text: 'hello',
          status: ChatMessageStatus.sent,
          createdAt: DateTime.utc(2026, 11, 29, 12),
        );

    Widget bubble({
      required ValueChanged<ChatMessage>? onSenderTap,
      bool selectionMode = false,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: incoming(),
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              isGroup: true,
              onSenderTap: onSenderTap,
              selectionMode: selectionMode,
            ),
          ),
        );

    final avatar = find.byKey(const ValueKey('message-sender-avatar'));

    testWidgets('tapping it reports the message', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(bubble(onSenderTap: (m) => tapped.add(m.senderId)));

      await tester.tap(avatar);
      expect(tapped, ['ali']);
    });

    testWidgets('selecting messages keeps tap-to-select', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(bubble(
        onSenderTap: (m) => tapped.add(m.senderId),
        selectionMode: true,
      ));

      await tester.tap(avatar, warnIfMissed: false);
      expect(tapped, isEmpty);
    });
  });
}
