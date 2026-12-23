import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../local_storage/daos/message_search.dart';
import '../models/chat_models.dart';
import '../utils/date_formatting.dart';
import '../utils/text_direction.dart';
import 'chat_list_item.dart';
import 'nexus_ui/nexus_ui.dart';

class MessageSearchRow extends StatelessWidget {
  final MessageHit hit;
  final ChatConversation chat;
  final Uint8List? photo;
  final VoidCallback onTap;
  const MessageSearchRow({
    super.key,
    required this.hit,
    required this.chat,
    required this.photo,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final member = chat.members
        .where((m) => m.userId == hit.senderId)
        .firstOrNull;
    final name = member?.displayName.trim() ?? '';
    final sender = hit.senderId == hit.account
        ? context.l10n.you
        : name.isNotEmpty
        ? name
        : (member?.username.isNotEmpty ?? false)
        ? member!.username
        : context.l10n.searchUnknownSender;
    final date = DateTime.tryParse(hit.createdAt)?.toLocal();
    final stamp = date == null
        ? ''
        : formatChatListTime(date, context.l10n);
    final spans = <TextSpan>[];
    var offset = 0;
    for (final range in hit.ranges) {
      spans.add(TextSpan(text: hit.snippet.substring(offset, range.start)));
      spans.add(
        TextSpan(
          text: hit.snippet.substring(range.start, range.end),
          style: TextStyle(
            backgroundColor: p.accent.withValues(alpha: .24),
            fontWeight: FontWeight.bold,
          ),
        ),
      );
      offset = range.end;
    }
    spans.add(TextSpan(text: hit.snippet.substring(offset)));
    return Semantics(
      button: true,
      label: '${chat.name}, $sender, $stamp, ${hit.snippet}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                ChatListAvatar(chat: chat, name: chat.name, photo: photo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ContentText(
                              chat.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.small(p).copyWith(
                                fontWeight: FontWeight.bold,
                                color: p.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(stamp, style: NexusText.small(p)),
                        ],
                      ),
                      ContentText(
                        sender,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.small(p),
                      ),
                      Text.rich(
                        TextSpan(children: spans),
                        textDirection: contentDirection(context, hit.snippet),
                        textAlign: appStartAlign(context),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.small(p).copyWith(color: p.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
