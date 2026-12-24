part of '../chat_detail_screen.dart';

/// The reactions of a message.
extension _Reactions on _ChatDetailScreenState {
  Future<void> _pickMoreReaction(String localId) async {
    final emoji = await showMoreReactionsSheet(context);
    if (emoji == null || !mounted) return;
    _actOnMessage(localId, (m) => unawaited(_toggleReaction(m, emoji)));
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
