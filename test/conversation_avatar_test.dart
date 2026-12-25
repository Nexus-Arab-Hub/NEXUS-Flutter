import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/conversation_avatar.dart';

// A valid 1x1 transparent PNG.
final Uint8List png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

ChatMember member(String id, {bool isMe = false}) => ChatMember(
      userId: id,
      username: id,
      displayName: id,
      avatarUrl: '',
      role: ConversationRole.values.last,
      isMe: isMe,
    );

ChatConversation conversation(String id, ChatType type) => ChatConversation(
      id: id,
      name: type == ChatType.group ? 'Study Group' : 'Peer Person',
      avatarUrl: '',
      lastMessage: 'hi',
      timestamp: DateTime(2026, 10, 29, 12),
      unreadCount: 0,
      isOnline: false,
      type: type,
      members: [member('me', isMe: true), member('peer'), member('third')],
    );

Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Center(child: child))),
    );

Color groupTone(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(GroupConversationAvatar),
          matching: find.byType(Container),
        )
        .first,
  );
  return box.color!;
}

void main() {
  final photos = {'me': png, 'peer': png, 'third': png};

  group('directChatPhoto', () {
    test('a group never takes a member photo, even when all are loaded', () {
      expect(directChatPhoto(conversation('g', ChatType.group), photos), isNull);
    });

    test("a direct chat takes the other person's photo", () {
      final peerOnly = {'peer': png};
      expect(
        directChatPhoto(conversation('d', ChatType.direct), peerOnly),
        same(png),
      );
    });

    test("my photo never stands in for the other person's", () {
      final chat = conversation('d', ChatType.direct);
      expect(directChatPhoto(chat, {'me': png}), isNull);
      // Nor does anyone else's.
      expect(directChatPhoto(chat, {'me': png, 'third': png}), isNull);
    });

    test('the other person is never me, and never a guess', () {
      final me = member('me', isMe: true);
      final unmarked = member('me');
      final peer = member('peer');
      String? peerOf(List<ChatMember> members, [String id = '']) =>
          directChatPeer(members, currentUserId: id)?.userId;

      expect(peerOf([me, peer]), 'peer');
      expect(peerOf([peer, me]), 'peer');
      expect(peerOf([unmarked, peer], 'me'), 'peer');
      expect(peerOf([me]), isNull);
      expect(peerOf([unmarked], 'me'), isNull);
      // A chat just started knows only the other person.
      expect(peerOf([peer]), 'peer');
      // Nobody marked as me: either could be.
      expect(peerOf([unmarked, peer]), isNull);
      expect(peerOf([]), isNull);
    });

    test('a conversation from the server marks me when told who I am', () {
      final json = {
        'conversation': {
          'conversation_id': 'd',
          'type': 'DIRECT',
          'members': [
            {'user_id': 'me', 'role': 'MEMBER'},
            {'user_id': 'peer', 'role': 'MEMBER'},
          ],
        },
      };
      final chat = ChatConversation.fromJson(json, currentUserId: 'me');
      expect(chat.members.map((m) => m.isMe), [true, false]);
      expect(directChatPeer(chat.members)?.userId, 'peer');
      expect(
        ChatConversation.fromJson(json).members.map((m) => m.isMe),
        [false, false],
      );
    });

    test('a direct chat with no loaded photo falls back to the placeholder',
        () {
      expect(directChatPhoto(conversation('d', ChatType.direct), {}), isNull);
    });
  });

  group('chat list and header agree', () {
    testWidgets('group in the list: group icon, never a member photo', (
      tester,
    ) async {
      await pump(
        tester,
        ChatListItem(
          chat: conversation('g1', ChatType.group),
          photo: png, // even if a caller still passes one
          onTap: () {},
        ),
      );

      expect(find.byType(GroupConversationAvatar), findsOneWidget);
      // (The row also has a small group badge next to the name.)
      expect(
        find.descendant(
          of: find.byType(GroupConversationAvatar),
          matching: find.byIcon(Icons.groups_rounded),
        ),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('group in the header: the same icon on the same colour', (
      tester,
    ) async {
      final chat = conversation('g1', ChatType.group);

      await pump(
        tester,
        ChatListItem(chat: chat, onTap: () {}),
      );
      final listTone = groupTone(tester);

      await pump(
        tester,
        ConversationHeaderAvatar(
          isGroup: true,
          photo: png,
          name: chat.name,
          id: chat.id,
        ),
      );

      expect(find.byIcon(Icons.groups_rounded), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(
        tester
            .widget<GroupConversationAvatar>(
              find.byType(GroupConversationAvatar),
            )
            .conversationId,
        chat.id,
      );
      expect(groupTone(tester), listTone);
    });

    testWidgets("direct chat in the list shows the peer's photo", (
      tester,
    ) async {
      final chat = conversation('d1', ChatType.direct);
      await pump(
        tester,
        ChatListItem(
          chat: chat,
          photo: directChatPhoto(chat, {'peer': png}),
          onTap: () {},
        ),
      );

      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(GroupConversationAvatar), findsNothing);
    });

    testWidgets("direct chat in the header shows the peer's photo", (
      tester,
    ) async {
      await pump(
        tester,
        const ConversationHeaderAvatar(
          isGroup: false,
          photo: null,
          name: 'Peer Person',
          id: 'd1',
        ),
      );
      expect(find.text('PP'), findsOneWidget, reason: 'initials without photo');

      await pump(
        tester,
        ConversationHeaderAvatar(
          isGroup: false,
          photo: png,
          name: 'Peer Person',
          id: 'd1',
        ),
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(GroupConversationAvatar), findsNothing);
    });
  });
}
