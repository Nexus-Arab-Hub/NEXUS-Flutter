import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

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
      MessageTick(Icons.schedule_rounded, currentL10n().tickPending),
    ChatMessageStatus.sent => MessageTick(Icons.done_rounded, currentL10n().tickSent),
    ChatMessageStatus.delivered =>
      MessageTick(Icons.done_all_rounded, currentL10n().tickDelivered),
    ChatMessageStatus.read => isGroup || readReceiptsEnabled
        ? MessageTick(Icons.done_all_rounded, currentL10n().tickRead, isRead: true)
        : MessageTick(Icons.done_all_rounded, currentL10n().tickDelivered),
    ChatMessageStatus.failed =>
      MessageTick(Icons.error_outline_rounded, currentL10n().tickFailed),
  };
}

/// Blue for Read ticks on my (maroon) bubbles and over photos, where the
/// app's red would not show.
const Color kReadTickOnMaroon = Color(0xFF53BDEB);

/// The same blue, lighter, for bubbles in a colour the user chose (some of
/// them, Ocean and Honey, are too close to the darker one) and for the
/// brighter maroon of dark mode.
const Color kReadTickOnTheme = Color(0xFF8AD8FF);

/// Read ticks on the app's own surfaces (the Chat List, Message info): its
/// red (the rose accent in dark mode), apart from the grey Sent / Delivered.
Color readTickOnSurface(NexusPalette p) => p.isDark ? p.accent : p.primary;

/// The Chat List's tick in front of the last-message preview: grey for
/// sending / sent / delivered, red for read, the error color for not sent.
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
      color: tick.isRead
          ? readTickOnSurface(p)
          : status == ChatMessageStatus.failed
          ? p.danger
          : p.ink3,
    );
  }
}
