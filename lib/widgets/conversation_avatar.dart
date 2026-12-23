import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'nexus_ui/nexus_ui.dart';

// A conversation has no picture of its own: the backend Conversation message
// carries no image field. A direct chat shows the other person's photo; a
// group always shows [GroupConversationAvatar], never a member's photo, so the
// chat list, the chat header and the group info page all agree.

/// The member photo to show for [chat], or null for the placeholder.
///
/// Only direct chats use a member photo (the other person's, else any loaded
/// one). Groups always return null, whatever member photos are loaded.
Uint8List? directChatPhoto(
  ChatConversation chat,
  Map<String, Uint8List> photos,
) {
  if (chat.type != ChatType.direct) return null;

  for (final member in chat.members) {
    if (!member.isMe && photos.containsKey(member.userId)) {
      return photos[member.userId];
    }
  }
  for (final member in chat.members) {
    if (photos.containsKey(member.userId)) return photos[member.userId];
  }
  return null;
}

/// What a conversation's avatar colour is picked from. A direct chat uses the
/// other person's id, as their messages and member rows do, so a person has
/// one colour everywhere; a group uses its own id.
String conversationToneKey(ChatConversation chat) {
  if (chat.type != ChatType.direct) return chat.id;
  for (final member in chat.members) {
    if (!member.isMe && member.userId.isNotEmpty) return member.userId;
  }
  return chat.id;
}

/// The group placeholder: the group icon on the conversation's own tone
/// (same styling as the group info page). Fills a [size] x [size] square;
/// the caller supplies the circular clip or frame.
class GroupConversationAvatar extends StatelessWidget {
  const GroupConversationAvatar({
    super.key,
    required this.conversationId,
    required this.size,
  });

  final String conversationId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = nexusToneColors(
      nexusToneFor(conversationId),
      NexusScope.of(context),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: colors.bg,
      child: Icon(Icons.groups_rounded, size: size * 0.5, color: colors.fg),
    );
  }
}

/// Avatar in the open chat's header: the group placeholder for a group, the
/// other person's [photo] (or their initials) for a direct chat.
class ConversationHeaderAvatar extends StatelessWidget {
  const ConversationHeaderAvatar({
    super.key,
    required this.isGroup,
    required this.photo,
    required this.name,
    required this.id,
    this.size = 40,
  });

  final bool isGroup;
  final Uint8List? photo;
  final String name;

  /// Picks the colour: see [conversationToneKey].
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (isGroup) {
      return NexusPersonAvatar(
        initials: '',
        tone: nexusToneFor(id),
        size: size,
        image: GroupConversationAvatar(conversationId: id, size: size),
      );
    }

    final fallback = NexusPersonAvatar(
      initials: nexusInitials(name),
      tone: nexusToneFor(id),
      size: size,
    );

    if (photo != null && photo!.isNotEmpty) {
      return NexusPersonAvatar(
        initials: '',
        tone: NexusTone.neutral,
        size: size,
        image: Image.memory(
          photo!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }

    return fallback;
  }
}
