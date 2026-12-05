import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme/app_typography.dart';

import '../models/chat_models.dart';
import 'chat_theme.dart';
import 'conversation_avatar.dart';
import 'cover_resize_image.dart';
import 'message_status_tick.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

/// One conversation row on the Chats page (glass card from the design).
/// Same inputs as before: the conversation, its photo and the tap action.
class ChatListItem extends StatelessWidget {
  final ChatConversation chat;
  final VoidCallback onTap;
  final Uint8List? photo;

  /// The user's read-receipt privacy setting: as in the chat screen, a Read
  /// message in a direct chat shows as Delivered when it is off.
  final bool readReceiptsEnabled;

  /// The conversation open beside the list (desktop two-pane layout).
  final bool selected;

  const ChatListItem({
    super.key,
    required this.chat,
    required this.onTap,
    this.photo,
    this.readReceiptsEnabled = true,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final name = chat.name.isEmpty ? context.l10n.conversation : chat.name;
    final unread = chat.hasUnread;

    return Padding(
      padding: const EdgeInsets.only(bottom: NexusSpace.listGap),
      child: PressScale(
        pressedScale: .97,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: selected
                ? Border.all(color: p.accent.withValues(alpha: .6), width: 1.5)
                : null,
          ),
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
                            Row(
                              children: [
                                // My last message: its tick, as in the chat.
                                if (chat.lastMessageStatus != null &&
                                    chat.lastMessage.trim().isNotEmpty) ...[
                                  ChatListMessageTick(
                                    status: chat.lastMessageStatus!,
                                    isGroup: chat.isGroup,
                                    readReceiptsEnabled: readReceiptsEnabled,
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Expanded(
                                  child: Text(
                                    chat.lastMessage.trim().isEmpty
                                        ? context.l10n.noMessagesYet
                                        : chatMediaPreviewLabel(
                                                chat.lastMessage,
                                              ) ??
                                              chat.lastMessage,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    // Quiet preview: regular weight, a touch
                                    // larger; unread is darker, not bolder.
                                    style: NexusText.small(p).copyWith(
                                      fontSize: 13.5,
                                      height: 1.35,
                                      color: unread ? p.ink2 : p.ink3,
                                      fontWeight: unread
                                          ? FontWeight.w500
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .30,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              chat.timeLabel,
                              textAlign: TextAlign.end,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.mono(p),
                            ),
                            const SizedBox(height: 6),
                            if (unread)
                              Container(
                                constraints: const BoxConstraints(
                                  minWidth: 22,
                                  minHeight: 22,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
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
                                  // No blurred shadow: it was recomputed for
                                  // every visible row on every scroll frame.
                                ),
                                child: Text(
                                  chat.unreadCount > 99
                                      ? '99+'
                                      : '${chat.unreadCount}',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.asMono(
                                    const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              )
                            else
                              SizedBox(
                                height:
                                    (MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(11) *
                                                1.2 +
                                            4)
                                        .clamp(22.0, double.infinity),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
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
        // Decoded small (a list of full-size photos is heavy) but at the
        // photo's own aspect ratio; cover then crops it to the circle.
        return Image(
          image: CoverResizeImage(
            MemoryImage(photo!),
            size: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      }
      final url = chat.avatarUrl.trim();
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return Image(
          image: CoverResizeImage(
            NetworkImage(url),
            size: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      }
      return fallback();
    }

    // Unread chats get the animated colour ring from the design.
    return chat.hasUnread
        // Still in list rows: one spinning layer per unread row kept the GPU
        // busy on every frame of a scroll.
        ? NexusAvatarRing(size: 52, ringWidth: 3, spin: false, child: face(42))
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
  }
}
