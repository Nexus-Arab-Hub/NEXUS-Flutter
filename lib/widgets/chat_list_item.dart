import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'chat_theme.dart';
import 'conversation_avatar.dart';
import 'nexus_ui/nexus_ui.dart';

/// One conversation row on the Chats page (glass card from the design).
/// Same inputs as before: the conversation, its photo and the tap action.
class ChatListItem extends StatelessWidget {
  final ChatConversation chat;
  final VoidCallback onTap;
  final Uint8List? photo;

  const ChatListItem({
    super.key,
    required this.chat,
    required this.onTap,
    this.photo,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final name = chat.name.isEmpty ? 'Conversation' : chat.name;
    final unread = chat.hasUnread;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressScale(
        pressedScale: .97,
        child: GlassSurface(
          backdropEnabled: false,
          shadow: false,
          radius: 22,
          padding: EdgeInsets.zero,
          interactive: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    _ChatAvatar(chat: chat, photo: photo, name: name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NexusText.strong(p),
                                ),
                              ),
                              ChatStreakBadge(
                                conversationId: chat.id,
                                compact: true,
                              ),
                              if (chat.type == ChatType.group) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.groups_rounded,
                                  size: 16,
                                  color: p.ink3,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            chat.lastMessage.trim().isEmpty
                                ? 'No messages yet'
                                : chatMediaPreviewLabel(chat.lastMessage) ??
                                    chat.lastMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: unread
                                ? NexusText.small(p).copyWith(
                                    color: p.ink2,
                                    fontWeight: FontWeight.w600,
                                  )
                                : NexusText.cap(p),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(chat.timeLabel, style: NexusText.cap(p)),
                        const SizedBox(height: 6),
                        if (unread)
                          Container(
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  p.primaryTop,
                                  p.primary,
                                  p.primaryBottom,
                                ],
                                stops: const [0, .6, 1],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: p.primary.withValues(alpha: .3),
                                  blurRadius: 12,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Text(
                              chat.unreadCount > 99
                                  ? '99+'
                                  : '${chat.unreadCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )
                        else
                          const SizedBox(height: 22),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatAvatar extends StatelessWidget {
  final ChatConversation chat;
  final Uint8List? photo;
  final String name;

  const _ChatAvatar({required this.chat, required this.name, this.photo});

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final tone = nexusToneFor(chat.id);
    final colors = nexusToneColors(tone, p);

    Widget face(double size) {
      // A group never shows a member's photo (see conversation_avatar.dart).
      if (chat.type == ChatType.group) {
        return GroupConversationAvatar(conversationId: chat.id, size: size);
      }

      Widget fallback() => Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            color: colors.bg,
            child: Text(
              nexusInitials(name),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: colors.fg,
              ),
            ),
          );

      if (photo != null && photo!.isNotEmpty) {
        return Image.memory(
          photo!,
          width: size,
          height: size,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          cacheHeight: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      }
      final url = chat.avatarUrl.trim();
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return Image.network(
          url,
          width: size,
          height: size,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          cacheHeight: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      }
      return fallback();
    }

    // Unread chats get the animated colour ring from the design.
    final avatar = chat.hasUnread
        ? NexusAvatarRing(size: 52, ringWidth: 3, child: face(42))
        : Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: p.isDark ? const Color(0xFF120A10) : Colors.white,
                width: 2,
              ),
            ),
            child: ClipOval(child: face(48)),
          );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        if (chat.type != ChatType.group && chat.isOnline)
          Positioned(
            right: 1,
            bottom: 1,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: const Color(0xFF2F9E6B),
                shape: BoxShape.circle,
                border: Border.all(
                  color: p.isDark ? const Color(0xFF120A10) : Colors.white,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
