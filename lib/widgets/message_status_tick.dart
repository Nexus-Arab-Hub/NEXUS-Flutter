import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'nexus_ui/nexus_ui.dart';

/// The tick shown for one of my messages: the single rule used by the chat
/// bubble and by the Chat List, so both always agree.
///
/// A READ message shows as Read in groups, or in a direct chat when read
/// receipts are on; otherwise it shows as Delivered (the existing privacy
/// rule).
class MessageTick {
  const MessageTick(this.icon, this.label, {this.isRead = false});

  final IconData icon;
  final String label;
  final bool isRead;
}

MessageTick messageTickFor(
  ChatMessageStatus status, {
  required bool isGroup,
  required bool readReceiptsEnabled,
}) {
  return switch (status) {
    ChatMessageStatus.pending =>
      const MessageTick(Icons.schedule_rounded, 'Pending'),
    ChatMessageStatus.sent => const MessageTick(Icons.done_rounded, 'Sent'),
    ChatMessageStatus.delivered =>
      const MessageTick(Icons.done_all_rounded, 'Delivered'),
    ChatMessageStatus.read => isGroup || readReceiptsEnabled
        ? const MessageTick(Icons.done_all_rounded, 'Read', isRead: true)
        : const MessageTick(Icons.done_all_rounded, 'Delivered'),
    ChatMessageStatus.failed =>
      const MessageTick(Icons.error_outline_rounded, 'Send failed'),
  };
}

/// WhatsApp-style blue for Read ticks on the Chat List.
const Color kChatListReadTickColor = Color(0xFF53BDEB);

/// The Chat List's tick in front of the last-message preview: grey for
/// sending / sent / delivered, blue for read.
class ChatListMessageTick extends StatelessWidget {
  const ChatListMessageTick({
    super.key,
    required this.status,
    required this.isGroup,
    required this.readReceiptsEnabled,
  });

  final ChatMessageStatus status;
  final bool isGroup;
  final bool readReceiptsEnabled;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final tick = messageTickFor(
      status,
      isGroup: isGroup,
      readReceiptsEnabled: readReceiptsEnabled,
    );
    return Icon(
      tick.icon,
      key: const ValueKey('chat-list-tick'),
      size: 16,
      semanticLabel: tick.label,
      color: tick.isRead ? kChatListReadTickColor : p.ink3,
    );
  }
}
