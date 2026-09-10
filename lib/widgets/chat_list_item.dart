import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';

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
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F4F6),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                _ChatAvatar(chat: chat, photo: photo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chat.name.isEmpty ? 'Conversation' : chat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF1A1C1E),
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        chat.lastMessage.isEmpty
                            ? 'No messages yet'
                            : chat.lastMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: chat.hasUnread
                              ? const Color(0xFF1A1C1E)
                              : const Color(0xFF838786),
                          fontWeight: chat.hasUnread
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      chat.timeLabel,
                      style: TextStyle(
                        color: chat.hasUnread
                            ? kChatAccentColor
                            : const Color(0xFF838786),
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (chat.hasUnread)
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 18,
                          minHeight: 18,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: kChatAccentColor,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          chat.unreadCount > 99
                              ? '99+'
                              : '${chat.unreadCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 18),
                  ],
                ),
              ],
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

  const _ChatAvatar({required this.chat, this.photo});

  @override
  Widget build(BuildContext context) {
    if (chat.type == ChatType.group) {
      return SizedBox(
        width: 48,
        height: 42,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 4,
              child: _photo(
                chat.memberAvatars.isNotEmpty
                    ? chat.memberAvatars.first
                    : chat.avatarUrl,
                28,
              ),
            ),
            Positioned(
              left: 14,
              top: 0,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFF4F4F6),
                    width: 2,
                  ),
                ),
                child: _photo(
                  chat.memberAvatars.length > 1
                      ? chat.memberAvatars[1]
                      : chat.avatarUrl,
                  28,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        _photo(chat.avatarUrl, 44),
        if (chat.isOnline)
          Positioned(
            right: 1,
            bottom: 1,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: const Color(0xFF2E9E5B),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFFF4F4F6),
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _photo(String url, double size) {
    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    final trimmed = url.trim();

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          trimmed,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    return _fallback(size);
  }

  Widget _fallback(double size) {
    return ClipOval(
      child: Image.asset(
        'assets/images/avatar.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) {
          return Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFD8E4EB),
              shape: BoxShape.circle,
            ),
            child: Icon(
              chat.type == ChatType.group
                  ? Icons.groups_rounded
                  : Icons.person_rounded,
              color: kChatAccentColor,
              size: size * 0.5,
            ),
          );
        },
      ),
    );
  }
}
