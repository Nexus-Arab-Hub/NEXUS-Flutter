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

  bool _mayActOn(ChatMessage message) =>
      !_isSearchActive &&
      !_isRecording &&
      !_startingRecording &&
      _canSelectMessage(message);

  /// Long press, as in WhatsApp: the message is selected at once. While
  /// messages are being selected, a tap adds or removes one. Photos shown
  /// as one [album] are selected together; they then show one by one.
  void _onSelectMessage(ChatMessage message, {List<ChatMessage>? album}) {
    if (!_mayActOn(message)) return;
    if (_selectedMessageIds.isNotEmpty) {
      unawaited(HapticFeedback.selectionClick());
      _toggleMessageSelection(message);
      return;
    }
    _messageFocusNode.unfocus();
    _panelOpen.value = false;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _selectedMessageIds.addAll([
        for (final m in album ?? [message])
          if (_canSelectMessage(m)) m.localId,
      ]);
    });
  }

  /// Right click: the menu beside the message, as computers do.
  void _onMessageMenu(ChatMessage message) {
    if (_selectedMessageIds.isEmpty && _mayActOn(message)) {
      unawaited(_openMessageMenu(message));
    }
  }

  void _toggleMessageSelection(ChatMessage message) => setState(() {
    if (!_selectedMessageIds.remove(message.localId)) {
      _selectedMessageIds.add(message.localId);
    }
  });

  ReactionPickerBar _reactionBar(
    ChatMessage message,
    void Function(VoidCallback action) choose,
  ) {
    final id = message.localId;
    return ReactionPickerBar(
      key: ValueKey('reaction-bar-$id'),
      mine: {
        for (final r in message.reactions)
          if (r.userId == _currentUserId) r.emoji,
      },
      onPick: (emoji) => choose(
        () => _actOnMessage(
          id,
          (current) => unawaited(_toggleReaction(current, emoji)),
        ),
      ),
      onMore: () => choose(() => unawaited(_pickMoreReaction(id))),
    );
  }

  /// The emoji bar beside the selected message, while it is the only one.
  Widget? _selectionReactions(BuildContext context) {
    if (_selectedMessageIds.length != 1) return null;
    final message = _currentMessage(_selectedMessageIds.single);
    if (message == null || !message.canReact) return null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SelectionReactionBar(
      key: ValueKey('selection-reactions-${message.localId}'),
      measure: () => _bubbleRect(message.localId, onScreen: true),
      top: _headerHeight,
      bottom: _composerHeight,
      alignRight: message.isMe != rtl,
      child: _reactionBar(message, (action) => action()),
    );
  }

  Future<void> _openMessageMenu(ChatMessage message) async {
    if (_messageMenuOpen) return;
    final id = message.localId;
    if (_bubbleRect(id) == null) return;
    _messageFocusNode.unfocus();
    _panelOpen.value = false;
    unawaited(HapticFeedback.mediumImpact());
    _messageMenuOpen = true;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Rect? last;
    final chosen = await showMessageMenu<VoidCallback>(
      context,
      measure: () => _currentMessage(id) == null
          ? null
          : last = _bubbleRect(id) ?? last,
      alignRight: message.isMe != rtl,
      label: context.l10n.messageMenu,
      items: _messageActions(message),
      reactions: message.canReact
          ? (choose) => _reactionBar(message, choose)
          : null,
    );
    _messageMenuOpen = false;
    if (!mounted) return;
    _updateScreenOnTop();
    chosen?.call();
  }

  /// Where the bubble shows between the header and the message box, in the
  /// navigator's coordinates (or the whole screen's). Null when it is not
  /// on the screen.
  Rect? _bubbleRect(String localId, {bool onScreen = false}) {
    final row = _messageKeys[localId]?.currentContext;
    final screen = context.findRenderObject();
    final navigator = Navigator.of(context).context.findRenderObject();
    if (row == null || screen is! RenderBox || !screen.hasSize) return null;
    RenderBox? bubble;
    void find(Element element) {
      if (bubble != null) return;
      if (element.widget.key == messageBubbleKey) {
        bubble = element.renderObject as RenderBox?;
      } else {
        element.visitChildren(find);
      }
    }

    (row as Element).visitChildren(find);
    final box = bubble;
    if (box == null || !box.attached || !box.hasSize) return null;
    final list = Rect.fromLTRB(
      0,
      _headerHeight,
      screen.size.width,
      max(_headerHeight, screen.size.height - _composerHeight),
    );
    final rect = (box.localToGlobal(Offset.zero, ancestor: screen) & box.size);
    if (!rect.overlaps(list)) return null;
    return rect
        .intersect(list)
        .shift(
          screen.localToGlobal(
            Offset.zero,
            ancestor: onScreen ? null : navigator,
          ),
        );
  }

  /// The message as it is now, or null once it is gone or deleted.
  ChatMessage? _currentMessage(String localId) => _messages
      .where((m) => m.localId == localId && _canSelectMessage(m))
      .firstOrNull;

  void _clearMessageSelection() => setState(_selectedMessageIds.clear);

  void _actOnMessage(String localId, void Function(ChatMessage) action) {
    final message = _currentMessage(localId);
    if (message == null) return;
    if (_selectedMessageIds.isNotEmpty) _clearMessageSelection();
    action(message);
  }

  void _confirmDeletion(ChatMessage message) {
    final id = message.localId;
    if (message.canDeleteUnsentMessage) {
      _actOnMessage(id, _deleteUnsentMessage);
      return;
    }
    if (message.seqId == null) return;

    showConversationDeleteChoice(
      context,
      onDeleteForMe: () => _actOnMessage(id, _deleteMessageForMe),
      onDeleteForEveryone: _canDeleteForEveryone(message)
          ? () => _actOnMessage(id, _deleteMessage)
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

  /// What can be done with one message, the most used first.
  List<NexusMenuItem<VoidCallback>> _messageActions(ChatMessage message) {
    final id = message.localId;
    final l10n = context.l10n;
    NexusMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      void Function(ChatMessage) action, {
      bool danger = false,
      Widget? iconWidget,
    }) => NexusMenuItem(
      value: () => _actOnMessage(id, action),
      icon: icon,
      label: label,
      danger: danger,
      iconWidget: iconWidget,
    );

    return [
      if (message.isEligibleForRetry())
        item(Icons.refresh_rounded, l10n.retrySend, _retryMessage),
      if (message.seqId != null)
        item(Icons.reply_rounded, l10n.reply, _startReply),
      if (_copyableText(message).isNotEmpty)
        item(Icons.copy_rounded, l10n.copyText, (m) => _copyMessages([m])),
      if (message.canForward)
        item(
          Icons.shortcut_rounded,
          l10n.forwardAction,
          (m) => unawaited(_forwardMessages([m])),
          iconWidget: ForwardIcon(color: NexusScope.of(context).ink2, size: 21),
        ),
      if (message.canEdit) item(Icons.edit_outlined, l10n.edit, _startEdit),
      if (message.isMe && message.seqId != null)
        item(
          Icons.info_outline_rounded,
          l10n.messageInfo,
          (m) => unawaited(_openMessageInfo(m)),
        ),
      if (message.attachment?.assetId.trim().isNotEmpty ?? false)
        item(
          Icons.open_in_new_rounded,
          l10n.openAttachment,
          (m) => unawaited(
            hasVideoMessageAttachment(m) ? _playVideo(m) : _downloadAttachment(m),
          ),
        ),
      if (canMakeMessageSticker(message, _inlineImageFor(message)))
        item(Icons.auto_awesome_outlined, l10n.makeSticker, _makeStickerFrom),
      item(
        Icons.check_circle_outline_rounded,
        l10n.selectAction,
        _toggleMessageSelection,
      ),
      if (message.seqId != null || message.canDeleteUnsentMessage)
        item(
          Icons.delete_outline_rounded,
          l10n.delete,
          _confirmDeletion,
          danger: true,
        ),
    ];
  }

  /// The top bar while selecting: what works for all the selected messages.
  /// On a [narrow] screen Reply goes into the menu at the end.
  List<Widget> _selectionActions(
    BuildContext context,
    NexusPalette p, {
    bool narrow = false,
  }) {
    final l10n = context.l10n;
    final selected = _selectedMessages;
    final single = selected.length == 1 ? selected.single : null;
    final canDelete = single != null
        ? single.seqId != null || single.canDeleteUnsentMessage
        : selected.isNotEmpty && selected.every((m) => m.seqId != null);
    final replies = single != null && single.seqId != null;
    // One message: whatever else its menu has.
    final onBar = {
      l10n.copyText,
      l10n.forwardAction,
      l10n.selectAction,
      l10n.delete,
      if (!narrow) l10n.reply,
    };
    final more = [
      if (single != null)
        for (final item in _messageActions(single))
          if (!onBar.contains(item.label)) item,
    ];
    return [
      if (replies && !narrow)
        IconButton(
          key: const ValueKey('selection-reply'),
          tooltip: l10n.reply,
          onPressed: () => _actOnMessage(single.localId, _startReply),
          icon: Icon(Icons.reply_rounded, color: p.ink),
        ),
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
      if (_selectedForForward().isNotEmpty)
        IconButton(
          key: const ValueKey('selection-forward'),
          tooltip: context.l10n.forwardAction,
          onPressed: _forwardSelected,
          icon: ForwardIcon(color: p.ink),
        ),
      if (canDelete)
        IconButton(
          key: const ValueKey('selection-delete'),
          tooltip: single != null
              ? context.l10n.deleteMessage
              : context.l10n.deleteForMe,
          onPressed: () => single != null
              ? _confirmDeletion(single)
              : showConversationDeleteChoice(
                  context,
                  onDeleteForMe: () {
                    _clearMessageSelection();
                    unawaited(_deleteForMe(selected));
                  },
                ),
          icon: Icon(Icons.delete_outline_rounded, color: p.danger),
        ),
      if (more.isNotEmpty)
        NexusMenuButton<VoidCallback>(
          key: const ValueKey('selection-more'),
          tooltip: l10n.moreActions,
          iconColor: p.ink,
          items: more,
          onSelected: (action) => action(),
        ),
    ];
  }
}
