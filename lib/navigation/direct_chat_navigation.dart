import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/chat_models.dart';
import '../screens/chat_detail_screen.dart';
import '../services/chat_service.dart';
import '../services/direct_chat.dart';
import 'chat_route.dart';

/// Guards against double taps starting two chats at once.
bool _opening = false;

/// Opens the one-to-one chat with [userId] — the existing one when there is
/// one (this phone, then the server), otherwise creates it — and goes there.
/// Used from a group chat (sender photo) and from a workspace's members.
Future<void> openDirectChat(
  BuildContext context, {
  required String userId,
  required String name,
  String username = '',
  ChatService? service,
}) async {
  final peer = userId.trim();
  if (_opening || peer.isEmpty) return;
  _opening = true;
  final chat = service ?? ChatService.shared;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  try {
    final alreadyHere = ChatService.findDirectConversationWith(
      await chat.getCachedConversations(),
      peer,
    );
    if (alreadyHere == null) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.openingChat)));
    }
    final person = ChatMember(
      userId: peer,
      username: username,
      displayName: name,
      avatarUrl: '',
      role: ConversationRole.member,
    );
    final result = await resolveDirectConversation(
      peerId: peer,
      cached: chat.getCachedConversations,
      remote: chat.fetchConversations,
      create: () => chat.createConversation(
        type: ChatType.direct,
        title: name,
        memberIds: [peer],
      ),
      load: chat.getConversationFromServer,
      fallback: (id) => ChatConversation(
        id: id,
        name: name,
        description: '',
        avatarUrl: '',
        lastMessage: '',
        timestamp: DateTime.now(),
        unreadCount: 0,
        isOnline: false,
        type: ChatType.direct,
        members: [person],
      ),
    );
    if (!context.mounted) return;
    messenger?.hideCurrentSnackBar();
    await Navigator.push(
      context,
      ChatRoute(
        builder: (context) =>
            ChatDetailScreen(chat: result.conversation, service: chat),
      ),
    );
  } catch (e) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(
      content: Text(
        e is ChatServiceException ? e.message : l10n.couldNotOpenTheChat,
      ),
    ));
  } finally {
    _opening = false;
  }
}
