// Shots of WhatsApp-style message info (group and direct).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/message_info_screen.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

import 'harness.dart';

ChatMember _m(String id, String name) => ChatMember(
  userId: id,
  username: id,
  displayName: name,
  avatarUrl: '',
  role: ConversationRole.member,
);

void main() {
  setUpAll(loadUxFonts);
  final now = DateTime.now().toUtc();
  final msg = ChatMessage(
    localId: 'm1',
    conversationId: 'c1',
    senderId: 'me',
    senderName: 'Me',
    isMe: true,
    kind: ChatMessageKind.text,
    text: 'Lab report is due Thursday, please send your parts by tonight',
    status: ChatMessageStatus.delivered,
    seqId: 5,
    createdAt: now.subtract(const Duration(hours: 2)),
  );
  Widget screen(bool group, Map<String, MessageReceiptTimes> r, List<ChatMember> members) =>
      NexusScope(
        palette: NexusPalette.light,
        child: MessageInfoScreen(
          message: msg,
          isGroup: group,
          members: members,
          loadReceipts: () async => r,
          preview: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ConversationMessageBubble(
              message: msg,
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              isGroup: group,
            ),
          ),
        ),
      );

  testWidgets('message_info_group', (t) async {
    phone(t);
    await t.pumpWidget(app(screen(true, {
      'u1': (deliveredAt: now.subtract(const Duration(minutes: 110)), readAt: now.subtract(const Duration(minutes: 90))),
      'u2': (deliveredAt: now.subtract(const Duration(minutes: 100)), readAt: now.subtract(const Duration(minutes: 20))),
      'u3': (deliveredAt: now.subtract(const Duration(minutes: 60)), readAt: null),
    }, [
      _m('u1', 'Sara Ahmed'),
      _m('u2', 'Omar Ali'),
      _m('u3', 'Mona Adel'),
      _m('u4', 'Youssef Hany'),
      _m('u5', 'Laila Samir'),
    ])));
    await settle(t);
    await snap(t, 'after_message_info_group');
  });

  testWidgets('message_info_direct', (t) async {
    phone(t);
    await t.pumpWidget(app(screen(false, {
      'u1': (deliveredAt: now.subtract(const Duration(minutes: 110)), readAt: now.subtract(const Duration(minutes: 30))),
    }, [_m('u1', 'Sara Ahmed')])));
    await settle(t);
    await snap(t, 'after_message_info_direct');
  });
}
