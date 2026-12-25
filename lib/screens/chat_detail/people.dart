part of '../chat_detail_screen.dart';

/// Names, photos and profiles; the chat's own page.
extension _People on _ChatDetailScreenState {
  /// Direct chats: name comes from Users GET /api/v1/users/{id}
  /// (display_name / username), not from the conversation title.
  Future<void> _resolveHeaderName() async {
    if (_chat.type != ChatType.direct) return;

    String? otherUserId;

    for (final member in _chat.members) {
      if (member.userId.isNotEmpty && member.userId != _currentUserId) {
        otherUserId = member.userId;
        break;
      }
    }

    if (otherUserId == null || otherUserId.isEmpty) return;

    final info = await _service.getUserPublicInfo(otherUserId);
    final name = (info.name ?? '').trim();

    if (name.isEmpty) return;
    if (!mounted) return;

    setState(() {
      _chat = _chat.copyWith(name: name);
    });
  }

  /// Direct: other person's photo via Users GET + avatar download URL.
  /// Group: no single partner photo. Fallback is default icon.
  /// My display name (used on messages I send) and my photo. Runs in the
  /// background; until it finishes my own messages show without them.
  Future<void> _loadCurrentUserProfile() async {
    final userId = _currentUserId;
    if (userId.isEmpty) return;

    try {
      final info = await _service.getUserPublicInfo(userId);
      if (!mounted || _currentUserId != userId) return;
      _currentDisplayName = info.name ?? '';
    } catch (e) {
      debugPrint('CHAT_DIAG: own profile name unavailable: $e');
    }

    final photo = await _service.fetchUserAvatarBytes(userId);
    if (!mounted || photo == null || photo.isEmpty) return;
    setState(() => _senderPhotos[userId] = photo);
  }

  Future<void> _onAvatarChanged(String userId) async {
    if (!mounted) return;
    final shownAsSender = _senderPhotos.containsKey(userId);
    final isHeaderPeer =
        _chat.type == ChatType.direct &&
        _chat.members.any(
          (m) => m.userId == userId && userId != _currentUserId,
        );
    if (!shownAsSender && !isHeaderPeer) return;

    final photo = await _service.fetchUserAvatarBytes(userId);
    if (!mounted) return;
    setState(() {
      // A removed photo falls back to the default avatar.
      if (photo == null || photo.isEmpty) {
        _senderPhotos.remove(userId);
      } else {
        _senderPhotos[userId] = photo;
      }
      if (isHeaderPeer) {
        _headerPhoto = (photo == null || photo.isEmpty) ? null : photo;
      }
    });
  }

  Future<void> _loadHeaderPhoto() async {
    String? userId;

    if (_chat.type == ChatType.direct) {
      for (final member in _chat.members) {
        if (member.userId.isNotEmpty && member.userId != _currentUserId) {
          userId = member.userId;
          break;
        }
      }
    }

    if (userId == null || userId.isEmpty) {
      if (mounted) setState(() => _headerPhoto = null);
      return;
    }

    // Already in memory (e.g. shown in the chat list): no placeholder flash.
    final inMemory = UserAvatarCache.instance.cachedPhotoFor(userId);
    if (inMemory != null && mounted) setState(() => _headerPhoto = inMemory);

    final bytes = await _service.fetchUserAvatarBytes(userId);

    if (!mounted) return;

    setState(() {
      _headerPhoto = (bytes == null || bytes.isEmpty) ? null : bytes;
    });
  }

  Future<void> _loadSenderPhotos(List<ChatMessage> messages) async {
    final ids = <String>{
      if (_currentUserId.isNotEmpty &&
          !_senderPhotos.containsKey(_currentUserId))
        _currentUserId,
    };

    for (final message in messages) {
      final id = message.senderId.trim();
      if (id.isEmpty || _senderPhotos.containsKey(id)) continue;
      ids.add(id);
    }

    // All at once: the shared cache serves known photos without the
    // network and shares concurrent requests.
    await Future.wait(
      ids.map((userId) async {
        final bytes = await _service.fetchUserAvatarBytes(userId);

        if (!mounted || bytes == null || bytes.isEmpty) return;

        setState(() => _senderPhotos[userId] = bytes);
      }),
    );
  }

  Future<void> _resolveSenderName(ChatMessage message) async {
    if (message.senderName.isNotEmpty || message.senderId.isEmpty) return;

    final names = await _service.getUserNamesBatch([message.senderId]);
    final name = names[message.senderId];

    if (!mounted || name == null || name.trim().isEmpty) return;
    // Already shown under this name: nothing to draw again.
    if (_messages.every(
      (item) => item.senderId != message.senderId || item.senderName == name,
    )) {
      return;
    }

    setState(() {
      _messages = _prepareMessages(
        _messages
            .map(
              (item) => item.senderId == message.senderId
                  ? item.copyWith(senderName: name)
                  : item,
            )
            .toList(),
      );
    });
  }

  /// The group member behind [message]'s sender (or one built from the
  /// message when the member list doesn't have them).
  ChatMember _memberForSender(ChatMessage message) {
    final id = message.senderId.trim();
    for (final m in _chat.members) {
      if (m.userId.trim() == id) return m;
    }
    return ChatMember(
      userId: id,
      username: message.senderUsername,
      displayName: message.senderName,
      avatarUrl: message.senderAvatar,
      role: ConversationRole.member,
    );
  }

  String _memberName(ChatMember member) {
    final display = member.displayName.trim();
    if (display.isNotEmpty) return display;
    final username = member.username.trim();
    if (username.isNotEmpty) return username;
    return context.l10n.conversation;
  }

  /// Tap on a sender's photo in a group: View profile / Message them.
  Future<void> _openSenderOptions(ChatMessage message) async {
    if (message.isMe || message.senderId.trim().isEmpty) return;
    final member = _memberForSender(message);
    final name = _memberName(member);
    final existing = ChatService.findDirectConversationWith(
      await _service.getCachedConversations(),
      member.userId,
    );
    if (!mounted) return;
    final username = member.username.trim();
    final choice = await showNexusActionSheet<String>(
      context,
      title: name,
      subtitle: username.isEmpty ? null : '@$username',
      actions: [
        NexusSheetAction(
          value: 'profile',
          icon: Icons.person_outline_rounded,
          label: context.l10n.viewProfile,
          tone: NexusTone.slate,
        ),
        NexusSheetAction(
          value: 'message',
          icon: Icons.chat_bubble_outline_rounded,
          label: context.l10n.messagePerson(name),
          caption: existing != null
              ? context.l10n.openYourChat
              : context.l10n.startPrivateChat,
          tone: NexusTone.maroon,
        ),
      ],
    );
    if (!mounted) return;
    if (choice == 'profile') {
      await _showMemberProfile(member, name);
    } else if (choice == 'message') {
      await _openDirectChatWith(member, name);
    }
  }

  /// A member's profile: photo, name, @username, and their bio / email as
  /// the server shares them (same cache and privacy rules as Contact Info).
  Future<void> _showMemberProfile(ChatMember member, String name) async {
    final details = _service
        .enrichMembers([member])
        .then((list) => list.isEmpty ? member : list.first);
    final photo = UserAvatarCache.instance.cachedPhotoFor(member.userId);
    final message = await showNexusSheet<bool>(
      context,
      builder: (sheetContext) {
        final p = NexusScope.of(sheetContext);
        final username = member.username.trim();
        Widget row(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: p.ink3),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: NexusText.cap(p)),
                    const SizedBox(height: 2),
                    Text(value, style: NexusText.body(p)),
                  ],
                ),
              ),
            ],
          ),
        );
        return Column(
          key: const ValueKey('member-profile-sheet'),
          mainAxisSize: MainAxisSize.min,
          children: [
            NexusPersonAvatar(
              initials: nexusInitials(name),
              tone: nexusToneFor(member.userId),
              size: 88,
              image: photo == null || photo.isEmpty
                  ? null
                  : Image.memory(photo, fit: BoxFit.cover),
            ),
            const SizedBox(height: 12),
            ContentText(
              name,
              textAlign: TextAlign.center,
              style: NexusText.big(p, size: 22),
            ),
            if (username.isNotEmpty) ...[
              const SizedBox(height: 2),
              ContentText(
                '@$username',
                textAlign: TextAlign.center,
                style: NexusText.small(p),
              ),
            ],
            const SizedBox(height: 8),
            FutureBuilder<ChatMember>(
              future: details,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                final m = snapshot.data;
                if (m == null) {
                  return row(
                    Icons.info_outline_rounded,
                    context.l10n.bio,
                    context.l10n.notAvailableOffline,
                  );
                }
                final bio = m.bio.trim();
                final email = m.email.trim();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    row(
                      Icons.info_outline_rounded,
                      context.l10n.bio,
                      bio.isEmpty ? context.l10n.noBioYet : bio,
                    ),
                    if (email.isNotEmpty)
                      row(
                        Icons.mail_outline_rounded,
                        context.l10n.email,
                        email,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            NexusButton(
              key: const ValueKey('member-profile-message'),
              label: context.l10n.messagePerson(name),
              leadingIcon: Icons.chat_bubble_outline_rounded,
              onPressed: () => Navigator.pop(sheetContext, true),
            ),
          ],
        );
      },
    );
    if (message == true && mounted) await _openDirectChatWith(member, name);
  }

  /// Opens (or creates) the one-to-one chat with [member] and goes there.
  Future<void> _openDirectChatWith(ChatMember member, String name) =>
      openDirectChat(
        context,
        userId: member.userId,
        name: name,
        username: member.username,
        service: _service,
      );

  String _userName(String userId) {
    final member = _chat.members.where((m) => m.userId == userId).firstOrNull;
    if (member != null) {
      final name = _memberName(member).trim();
      if (name.isNotEmpty) return name;
    }
    final sender = _messages
        .where((m) => m.senderId == userId && m.senderName.trim().isNotEmpty)
        .lastOrNull;
    return sender?.senderName.trim() ?? context.l10n.unknownSender;
  }

  ConversationRole _myRole() {
    for (final member in _chat.members) {
      if (member.userId == _currentUserId) return member.role;
    }

    return ConversationRole.member;
  }

  Future<void> _openConversationManagement() async {
    if (_isOpeningManagement) return;
    _isOpeningManagement = true;

    try {
      final deleted = await Navigator.push(
        context,
        nexusPushRoute(
          (context) => ConversationManagementScreen(
            chat: _chat,
            currentUserRole: _myRole(),
            service: _service,
          ),
        ),
      );

      if (!mounted) return;

      if (deleted == true) {
        _leaveDeletedChat();
        return;
      }
      if (deleted == ConversationManagementScreen.openSearch) _openSearch();

      try {
        final updated = await _service.getConversation(_chat.id);

        if (!mounted) return;

        setState(() => _chat = updated);

        _resolveHeaderName();
        _loadHeaderPhoto();
      } catch (_) {}
    } finally {
      if (mounted) {
        _isOpeningManagement = false;
      }
    }
  }

  /// This conversation no longer exists: closes the side pane or removes the
  /// page, even with a selection or search open (Back closes those first).
  void _leaveDeletedChat() {
    _chatDeleted = true;
    final close = widget.onClose;
    if (close != null) {
      close();
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || route.isFirst) return;
    final navigator = Navigator.of(context);
    // Menus and dialogs opened over the chat go with it.
    navigator.popUntil((r) => r is! PopupRoute);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      // Its info page is on top and closes itself.
      navigator.removeRoute(route);
    }
  }
}
