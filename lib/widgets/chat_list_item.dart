import 'package:flutter/material.dart';
import '../models/chat_models.dart';

class ChatListItem extends StatelessWidget {
  final ChatConversation chat;
  final VoidCallback onTap;

  const ChatListItem({
    super.key,
    required this.chat,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color.fromARGB(255, 235, 234, 235),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            _buildAvatar(),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          chat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1A1C1E),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        chat.timeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          color: chat.hasUnread
                              ? kChatAccentColor
                              : const Color(0xFF838786),
                          fontWeight:
                              chat.hasUnread ? FontWeight.bold : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          chat.lastMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Color.fromARGB(255, 53, 60, 64),
                          ),
                        ),
                      ),
                      if (chat.hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: const BoxDecoration(
                            color: kChatAccentColor,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${chat.unreadCount}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar() {
    // Group chats with multiple members: show a stacked-avatar cluster.
    if (chat.type == ChatType.group && chat.memberAvatars.isNotEmpty) {
      return SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          children: [
            for (int i = 0; i < chat.memberAvatars.length && i < 3; i++)
              Positioned(
                left: i * 12.0,
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Colors.white,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundImage: AssetImage(chat.memberAvatars[i]),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // Course & direct chats: single avatar photo, with an online dot
    // for direct messages when the person is online.
    return Stack(
      children: [
 ClipOval(
  child: Image.asset(
    chat.avatarUrl,
    width: 48,
    height: 48,
    fit: BoxFit.cover,
    cacheWidth: 96,
    errorBuilder: (context, error, stackTrace) {
      return Container(
        width: 48,
        height: 48,
        color: const Color(0xFFD8E4EB),
        child: const Icon(Icons.person, color: Color(0xFF7D0418)),
      );
    },
  ),
),
        if (chat.type == ChatType.direct && chat.isOnline)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: Colors.green,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}