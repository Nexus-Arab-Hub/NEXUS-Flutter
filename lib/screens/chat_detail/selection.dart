part of '../chat_detail_screen.dart';

/// Selecting messages: the top bar and what it does with them.
extension _Selection on _ChatDetailScreenState {
  List<ChatMessage> _selectedForForward() {
    final selected = _selectedMessages;
    return selected.isNotEmpty && selected.every((m) => m.canForward)
        ? selected
        : const [];
  }

  List<ChatMessage> get _selectedMessages => [
    for (final m in _messages)
      if (_selectedMessageIds.contains(m.localId)) m,
  ];

  /// What copying [message] gives: its text, or the caption of its photo,
  /// video or file. Empty when it has neither.
  static String _copyableText(ChatMessage message) =>
      (message.attachment == null ? message.text : messageCaption(message))
          ?.trim() ??
      '';

  void _copyMessages(List<ChatMessage> messages) {
    final text = [
      for (final message in messages)
        if (_copyableText(message) case final part when part.isNotEmpty) part,
    ].join('\n');
    if (text.isEmpty) return;
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    // Short: it lies over the newest message.
    _showSnackBar(
      context.l10n.chatTextCopied,
      duration: const Duration(milliseconds: 1500),
    );
  }

  Future<void> _forwardSelected() async {
    final messages = _selectedForForward();
    if (messages.isEmpty) {
      _showSnackBar(context.l10n.forwardUnavailable);
      return;
    }
    _clearMessageSelection();
    await _forwardMessages(messages);
  }

  Future<void> _forwardMessages(List<ChatMessage> messages) async {
    if (messages.isEmpty || !messages.every((m) => m.canForward)) {
      _showSnackBar(context.l10n.forwardUnavailable);
      return;
    }
    final targets = await Navigator.of(context).push<List<ChatConversation>>(
      ChatRoute(
        builder: (_) => ForwardPickerScreen(
          loadChats: () async =>
              (await _service.getCachedChats()).conversations,
          loadPhoto: _service.fetchUserAvatarBytes,
          messageCount: messages.length,
        ),
      ),
    );
    if (targets == null || targets.isEmpty || !mounted) return;
    final failed = await _service.forwardMessages(messages, [
      for (final t in targets) t.id,
    ], newLocalId: newLocalUuid);
    if (!mounted) return;
    if (failed > 0) {
      _showSnackBar(context.l10n.forwardSomeFailed(failed));
    }
    final single = targets.length == 1 ? targets.single : null;
    // Like WhatsApp: forwarding to one chat takes you there (on a phone;
    // in the desktop side pane the list beside it stays in charge).
    if (failed == 0 &&
        single != null &&
        single.id != _chat.id &&
        widget.onClose == null) {
      await Navigator.of(context).pushReplacement(
        ChatRoute(
          builder: (_) => ChatDetailScreen(chat: single, service: _service),
        ),
      );
      return;
    }
    if (targets.any((t) => t.id == _chat.id)) unawaited(_loadMessages());
    if (failed == 0) {
      _showSnackBar(context.l10n.forwardedToChats(targets.length));
    }
  }

  bool _canSelectMessage(ChatMessage message) =>
      !message.isDeleted && message.kind != ChatMessageKind.deleted;

  void _toggleMessageSelection(ChatMessage message) {
    if (_isSearchActive ||
        _isRecording ||
        _startingRecording ||
        !_canSelectMessage(message)) {
      return;
    }
    _messageFocusNode.unfocus();
    final starting = _selectedMessageIds.isEmpty;
    setState(() {
      if (!_selectedMessageIds.remove(message.localId)) {
        _selectedMessageIds.add(message.localId);
      }
      if (starting) _reactionBarBelow = _bubbleNearTop(message);
    });
    if (starting) HapticFeedback.mediumImpact();
  }

  /// The emoji bar goes above the message unless that would cover the
  /// header; then it goes below, as in WhatsApp.
  bool _bubbleNearTop(ChatMessage message) {
    final box = _messageKeys[message.localId]?.currentContext
        ?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    return top < _headerHeight + 68;
  }

  void _clearMessageSelection() => setState(_selectedMessageIds.clear);

  ChatMessage? get _singleSelectedMessage {
    if (_selectedMessageIds.length != 1) return null;
    final id = _selectedMessageIds.single;
    return _messages.where((message) => message.localId == id).firstOrNull;
  }

  void _actOnSelectedMessage(
    String localId,
    void Function(ChatMessage) action,
  ) {
    final message = _singleSelectedMessage;
    if (message == null || message.localId != localId) return;
    _clearMessageSelection();
    action(message);
  }

  void _confirmSelectedDeletion(BuildContext context, ChatMessage message) {
    final id = message.localId;
    if (message.canDeleteUnsentMessage) {
      _actOnSelectedMessage(id, _deleteUnsentMessage);
      return;
    }
    if (message.seqId == null) return;

    showConversationDeleteChoice(
      context,
      onDeleteForMe: () => _actOnSelectedMessage(id, _deleteMessageForMe),
      onDeleteForEveryone: _canDeleteForEveryone(message)
          ? () => _actOnSelectedMessage(id, _deleteMessage)
          : null,
    );
  }

  /// "3 selected", or just "3" where the actions leave no room for it.
  Widget _selectedCountLabel(BuildContext context, NexusPalette p) {
    final count = _selectedMessageIds.length;
    final label = context.l10n.selectedCount(count);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = MediaQuery.textScalerOf(context).scale(100);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            liveRegion: true,
            label: label,
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  constraints.maxWidth < room ? '$count' : label,
                  style: NexusText.strong(p),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// [roomForCopy]: Copy gets its own button; on a very narrow phone it
  /// stays in the menu.
  List<Widget> _selectionActions(
    BuildContext context,
    NexusPalette p, {
    required bool roomForCopy,
  }) {
    final forward = IconButton(
      key: const ValueKey('selection-forward'),
      tooltip: context.l10n.forwardAction,
      onPressed: _forwardSelected,
      icon: Icon(Icons.shortcut_rounded, color: p.ink),
    );
    final message = _singleSelectedMessage;
    if (message == null) {
      // Several messages: what works for all of them.
      final selected = _selectedMessages;
      return [
        if (selected.any((m) => _copyableText(m).isNotEmpty))
          IconButton(
            key: const ValueKey('selection-copy'),
            tooltip: context.l10n.copyText,
            onPressed: () {
              _clearMessageSelection();
              _copyMessages(selected);
            },
            icon: Icon(Icons.copy_rounded, color: p.ink),
          ),
        if (_selectedForForward().isNotEmpty) forward,
        if (selected.isNotEmpty && selected.every((m) => m.seqId != null))
          IconButton(
            key: const ValueKey('selection-delete'),
            tooltip: context.l10n.deleteForMe,
            onPressed: () => showConversationDeleteChoice(
              context,
              onDeleteForMe: () {
                _clearMessageSelection();
                unawaited(_deleteForMe(selected));
              },
            ),
            icon: Icon(Icons.delete_outline_rounded, color: p.danger),
          ),
      ];
    }
    final id = message.localId;
    final canCopy = _copyableText(message).isNotEmpty;
    final canOpenAttachment =
        message.attachment?.assetId.trim().isNotEmpty ?? false;

    final more = <NexusMenuItem<VoidCallback>>[
      if (message.isMe && message.seqId != null && !message.isDeleted)
        NexusMenuItem(
          value: () => _actOnSelectedMessage(id, _openMessageInfo),
          icon: Icons.info_outline_rounded,
          label: context.l10n.messageInfo,
        ),
      if (message.canEdit)
        NexusMenuItem(
          value: () => _actOnSelectedMessage(id, _startEdit),
          icon: Icons.edit_outlined,
          label: context.l10n.edit,
        ),
      if (canCopy && !roomForCopy)
        NexusMenuItem(
          value: () => _actOnSelectedMessage(
            id,
            (current) => _copyMessages([current]),
          ),
          icon: Icons.copy_rounded,
          label: context.l10n.copyText,
        ),
      if (canOpenAttachment)
        NexusMenuItem(
          value: () => _actOnSelectedMessage(id, (current) {
            if (hasVideoMessageAttachment(current)) {
              unawaited(_playVideo(current));
            } else {
              unawaited(_downloadAttachment(current));
            }
          }),
          icon: Icons.open_in_new_rounded,
          label: context.l10n.openAttachment,
        ),
      if (canMakeMessageSticker(message, _inlineImageFor(message)))
        NexusMenuItem(
          value: () => _actOnSelectedMessage(id, _makeStickerFrom),
          icon: Icons.auto_awesome_outlined,
          label: context.l10n.makeSticker,
        ),
      if (message.isEligibleForRetry())
        NexusMenuItem(
          value: () => _actOnSelectedMessage(id, _retryMessage),
          icon: Icons.refresh_rounded,
          label: context.l10n.retrySend,
        ),
    ];

    return [
      if (message.seqId != null)
        IconButton(
          tooltip: context.l10n.reply,
          onPressed: () => _actOnSelectedMessage(id, _startReply),
          icon: Icon(Icons.reply_rounded, color: p.ink),
        ),
      if (canCopy && roomForCopy)
        IconButton(
          key: const ValueKey('selection-copy'),
          tooltip: context.l10n.copyText,
          onPressed: () => _actOnSelectedMessage(
            id,
            (current) => _copyMessages([current]),
          ),
          icon: Icon(Icons.copy_rounded, color: p.ink),
        ),
      if (message.canForward) forward,
      if (message.seqId != null || message.canDeleteUnsentMessage)
        IconButton(
          tooltip: context.l10n.deleteMessage,
          onPressed: () => _confirmSelectedDeletion(context, message),
          icon: Icon(Icons.delete_outline_rounded, color: p.danger),
        ),
      if (more.isNotEmpty)
        NexusMenuButton<VoidCallback>(
          tooltip: context.l10n.moreMessageActions,
          items: more,
          onSelected: (action) => action(),
        ),
    ];
  }
}
