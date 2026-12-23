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

/// Up to two letters that stand for a group: the first letters of its first
/// two words ("مشروع التخرج" → م ت, without the article "ال"), or the first two
/// of a single word. Empty when the name has no letters or digits.
String groupInitials(String name) {
  final words = [
    for (final m in RegExp(
      r'[\p{L}\p{N}][\p{L}\p{N}\p{M}]*',
      unicode: true,
    ).allMatches(name))
      _withoutArticle(m.group(0)!),
  ];
  if (words.isEmpty) return '';
  // Marks (tashkeel) stay with their letter.
  final letters = words.length == 1
      ? words.first.characters.take(2)
      : words.take(2).map((w) => w.characters.first);
  // A zero-width non-joiner keeps two Arabic initials apart: joined, they
  // look like a word of their own.
  return letters.map((c) => c.toUpperCase()).join('\u200c');
}

String _withoutArticle(String word) =>
    word.startsWith('ال') && word.characters.length > 3
    ? word.substring(2)
    : word;

/// The group placeholder: a small group icon (it is not a person) over the
/// initials of the group's [name], on the conversation's own tone. Fills a
/// [size] x [size] square; the caller supplies the circular clip or frame.
class GroupConversationAvatar extends StatelessWidget {
  const GroupConversationAvatar({
    super.key,
    required this.conversationId,
    required this.size,
    required this.name,
  });

  final String conversationId;
  final double size;
  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = nexusToneColors(
      nexusToneFor(conversationId),
      NexusScope.of(context),
    );
    final initials = groupInitials(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: colors.bg,
      child: initials.isEmpty
          ? Icon(Icons.groups_rounded, size: size * 0.5, color: colors.fg)
          // The name is beside it, and a circle can't grow with the text.
          : ExcludeSemantics(
              child: MediaQuery.withNoTextScaling(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.groups_rounded,
                      size: size * .3,
                      color: colors.fg,
                    ),
                    Text(
                      initials,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: size * .3,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
        image: GroupConversationAvatar(
          conversationId: id,
          size: size,
          name: name,
        ),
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
