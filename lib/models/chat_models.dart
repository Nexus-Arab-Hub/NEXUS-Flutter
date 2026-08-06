import 'package:flutter/material.dart';

enum ChatType { direct, group }

ChatType _parseChatType(String? raw) {
  switch ((raw ?? '').toLowerCase()) {
    case 'group':
      return ChatType.group;
    case 'direct':
    default:
      return ChatType.direct;
  }
}

class ChatData {
  final List<ChatConversation> conversations;

  ChatData({required this.conversations});

  factory ChatData.fromJson(Map<String, dynamic> json) {
    return ChatData(
      conversations: (json['conversations'] as List<dynamic>? ?? [])
          .map((e) => ChatConversation.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class ChatConversation {
  final String id;
  final String name;
  final String avatarUrl;
  final String lastMessage;
  final DateTime timestamp;
  final int unreadCount;
  final bool isOnline;
  final ChatType type;

  /// Only used for group chats to render a stacked-avatar cluster,
  /// like the "Hackathon Team '24" row in the design.
  final List<String> memberAvatars;

  ChatConversation({
    required this.id,
    required this.name,
    required this.avatarUrl,
    required this.lastMessage,
    required this.timestamp,
    required this.unreadCount,
    required this.isOnline,
    required this.type,
    this.memberAvatars = const [],
  });

  bool get hasUnread => unreadCount > 0;

  String get timeLabel {
    final now = DateTime.now();
    final isToday = now.year == timestamp.year &&
        now.month == timestamp.month &&
        now.day == timestamp.day;

    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = yesterday.year == timestamp.year &&
        yesterday.month == timestamp.month &&
        yesterday.day == timestamp.day;

    if (isToday) {
      final hour = timestamp.hour.toString().padLeft(2, '0');
      final minute = timestamp.minute.toString().padLeft(2, '0');
      return '$hour:$minute';
    } else if (isYesterday) {
      return 'Yesterday';
    } else if (now.difference(timestamp).inDays < 7) {
      const weekdays = [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ];
      return weekdays[timestamp.weekday - 1];
    } else {
      return '${timestamp.month}/${timestamp.day}';
    }
  }

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    return ChatConversation(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      lastMessage: json['lastMessage'] as String? ?? '',
      timestamp: DateTime.parse(json['timestamp'] as String),
      unreadCount: json['unreadCount'] as int? ?? 0,
      isOnline: json['isOnline'] as bool? ?? false,
      type: _parseChatType(json['type'] as String?),
      memberAvatars: (json['memberAvatars'] as List<dynamic>? ?? [])
          .map((e) => e as String)
          .toList(),
    );
  }
}

/// Frontend-only accent color for unread badges / active chat indicators.
/// Not read from JSON — kept consistent with the app's primary accent.
const Color kChatAccentColor = Color(0xFF7D0418);