part of '../chat_detail_screen.dart';

/// The emoji bar and the reactions of a message.
extension _Reactions on _ChatDetailScreenState {
  /// WhatsApp's emoji bar, pinned to the long-pressed message on its side
  /// (mine on the end side) and moving with it while the list scrolls.
  Widget _anchoredReactionBar(BuildContext context, ChatMessage target) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final right = target.isMe != rtl;
    final below = _reactionBarBelow;
    // Incoming group messages are indented by the sender's photo.
    final inset = 12.0 + (_chat.isGroup && !target.isMe ? 36 : 0);
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, box) {
          // The whole bar stays on screen: on a narrow one it gives up the
          // indent, then shrinks.
          const edge = 8.0;
          final room = box.maxWidth - ReactionPickerBar.width - edge;
          // The message it hangs on may itself start inside the screen.
          final start = target.isMe ? _ChatDetailScreenState._listEnd : 0.0;
          final shift = max(edge, min(start + inset, room)) - start;
          return Align(
            alignment: Alignment.topLeft,
            child: CompositedTransformFollower(
              link: _reactionLink,
              showWhenUnlinked: false,
              targetAnchor: below
                  ? (right ? Alignment.bottomRight : Alignment.bottomLeft)
                  : (right ? Alignment.topRight : Alignment.topLeft),
              followerAnchor: below
                  ? (right ? Alignment.topRight : Alignment.topLeft)
                  : (right ? Alignment.bottomRight : Alignment.bottomLeft),
              offset: Offset(right ? -shift : shift, below ? 2 : -2),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth - 2 * edge),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ReactionPickerBar(
                    key: ValueKey('reaction-bar-${target.localId}'),
                    mine: {
                      for (final r in target.reactions)
                        if (r.userId == _currentUserId) r.emoji,
                    },
                    onPick: (emoji) => _reactFromSelection(target, emoji),
                    onMore: () => _pickMoreReaction(target),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The message the emoji bar reacts to: exactly one sent message selected.
  ChatMessage? get _reactionTarget {
    final message = _singleSelectedMessage;
    return message != null && message.canReact ? message : null;
  }

  void _reactFromSelection(ChatMessage message, String emoji) {
    _clearMessageSelection();
    unawaited(_toggleReaction(message, emoji));
  }

  Future<void> _pickMoreReaction(ChatMessage message) async {
    final emoji = await showMoreReactionsSheet(context);
    if (emoji == null || !mounted) return;
    _reactFromSelection(message, emoji);
  }

  void _reactWithHeart(ChatMessage message) {
    unawaited(HapticFeedback.lightImpact());
    unawaited(_toggleReaction(message, kDoubleTapReaction));
  }

  /// One reaction per person, like WhatsApp: the same emoji again removes
  /// it, another emoji replaces it.
  Future<void> _toggleReaction(ChatMessage message, String emoji) async {
    final seq = message.seqId;
    if (seq == null || !message.canReact) return;
    final current =
        _messages.where((m) => m.localId == message.localId).firstOrNull ??
        message;
    final mine = [
      for (final r in current.reactions)
        if (r.userId == _currentUserId) r.emoji,
    ];
    final removing = mine.contains(emoji);
    try {
      for (final old in mine) {
        if (old == emoji) continue;
        await _service.reactToMessage(
          conversationId: _chat.id,
          seqId: seq,
          emoji: old,
          add: false,
        );
      }
      await _service.reactToMessage(
        conversationId: _chat.id,
        seqId: seq,
        emoji: emoji,
        add: !removing,
      );
    } on ChatTransportException {
      if (mounted) _showSnackBar(context.l10n.reactionOffline);
    } catch (_) {
      if (mounted) _showSnackBar(context.l10n.reactionFailed);
    }
    await _refreshReactions(seq);
  }

  Future<void> _onReactionFrame(Map<String, dynamic> frame) async {
    if ((frame['conversation_id'] ?? '').toString() != _chat.id) return;
    final seq = parseSeqId(frame['seq_id']);
    if (seq != null) await _refreshReactions(seq);
  }

  /// Re-reads one message's reactions from SQLite.
  Future<void> _refreshReactions(int seqId) async {
    final stored = await _service.loadReactions(_chat.id, [seqId]);
    if (!mounted) return;
    final index = _messages.indexWhere((m) => m.seqId == seqId);
    if (index < 0) return;
    setState(() {
      final updated = List<ChatMessage>.of(_messages);
      updated[index] = updated[index].copyWith(
        reactions: stored[seqId] ?? const [],
      );
      _messages = updated;
    });
  }

  void _openReactions(ChatMessage message) {
    if (_selectedMessageIds.isNotEmpty) return;
    unawaited(
      showReactionsSheet(
        context,
        reactions: message.reactions,
        currentUserId: _currentUserId,
        nameOf: _userName,
        loadPhoto: _service.fetchUserAvatarBytes,
        onRemoveMine: (emoji) => unawaited(_toggleReaction(message, emoji)),
      ),
    );
  }
}
