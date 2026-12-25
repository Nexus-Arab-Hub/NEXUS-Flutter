part of '../chat_detail_screen.dart';

/// Writing, sending, editing, retrying and deleting messages.
extension _Sending on _ChatDetailScreenState {
  String _newClientLabel(String prefix) {
    _localMessageCounter++;
    return 'local#$prefix${_localMessageCounter.toString().padLeft(4, '0')}';
  }

  /// The small tick in the hand that says the tap was received. Many photos
  /// sent together are one send: one tick.
  void _tickOnSend() {
    final now = DateTime.now();
    final last = _lastSendTick;
    _lastSendTick = now;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    unawaited(HapticFeedback.lightImpact());
  }

  void _startReply(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    if (_editing != null) _endEdit();
    setState(() {
      _replyingTo = ChatReplyPreview.fromMessage(message);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selectedMessageIds.isEmpty && _replyingTo != null) {
        _messageFocusNode.requestFocus();
      }
    });
  }

  void _startEdit(ChatMessage message) {
    if (!message.canEdit) return;
    final text = message.text ?? '';
    if (_editing == null) _draftBeforeEdit = _messageController.text;
    setState(() {
      _editing = message;
      _replyingTo = null;
    });
    _messageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selectedMessageIds.isEmpty && _editing != null) {
        _messageFocusNode.requestFocus();
      }
    });
  }

  /// Leaves edit mode, putting back what was being written before it.
  void _endEdit() {
    final draft = _draftBeforeEdit;
    _draftBeforeEdit = '';
    setState(() => _editing = null);
    _messageController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  /// The edit stays open, with its text, until it could be sent.
  Future<void> _saveEdit(ChatMessage editing) async {
    final seqId = editing.seqId;
    if (_savingEdit || seqId == null) return;
    _savingEdit = true;
    try {
      await _service.editMessage(
        conversationId: _chat.id,
        seqId: seqId,
        text: _messageController.text,
      );
      if (mounted && _editing?.seqId == seqId) _endEdit();
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        userMessageFor(e, fallback: context.l10n.editFailed),
      );
    } finally {
      _savingEdit = false;
    }
  }

  void _cancelReply() {
    setState(() => _replyingTo = null);
  }

  Future<void> _sendTextMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty) return;

    final editing = _editing;
    if (editing != null) return _saveEdit(editing);

    // Checked before the field is cleared: the user can still shorten it.
    if (ChatService.isTextTooLong(text)) {
      _showSnackBar(context.l10n.messageTooLong);
      return;
    }

    final reply = _replyingTo;

    final newMessage = ChatMessage(
      localId: newLocalUuid(),
      clientLabel: _newClientLabel('reply_'),
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: '',
      isMe: true,
      kind: ChatMessageKind.text,
      text: text,
      replyTo: reply,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    _entering.add(newMessage.localId);
    setState(() {
      _messages = _prepareMessages([..._messages, newMessage]);
      _messageController.clear();
      _replyingTo = null;
    });
    _rescheduleRetryTimer();

    _scrollAfterSend();

    debugPrint(
      '[CHAT_DIAG] Preparing SEND_MESSAGE: local_id=${newMessage.localId}, conv_id=${_chat.id}',
    );

    try {
      await _service.sendTextMessage(
        localId: newMessage.localId,
        conversationId: _chat.id,
        text: text,
        repliedToSeqId: reply?.seqId,
      );
    } catch (e) {
      if (!mounted) return;

      final index = _messages.indexWhere(
        (item) => item.localId == newMessage.localId,
      );

      if (index == -1) return;

      // ChatTransportException = the frame never provably left: the row
      // stays PENDING in SQLite and the reconnect outbox re-sends it with
      // the same local_id (server dedupes). Showing FAILED would invite a
      // manual duplicate send, so the bubble stays pending-retryable.
      // Nothing to say either: the bubble's clock and the header show it.
      if (e is ChatTransportException) return;

      setState(() {
        final updatedMessages = List<ChatMessage>.from(_messages);
        updatedMessages[index] = updatedMessages[index].copyWith(
          status: ChatMessageStatus.failed,
          lastAttemptAt: DateTime.now(),
        );
        _messages = _prepareMessages(updatedMessages);
        _rescheduleRetryTimer();
      });

      _showSnackBar(
        userMessageFor(e, fallback: context.l10n.couldNotSendTheMessage),
      );
    }
  }

  Future<void> _retryMessage(ChatMessage message) async {
    final index = _messages.indexWhere(
      (item) => item.localId == message.localId,
    );

    if (index == -1) return;

    final assetId = message.attachment?.assetId.trim() ?? '';

    // Not uploaded yet: its saved file is uploaded, then sent.
    if (assetId.startsWith(AttachmentOutbox.localPrefix)) {
      unawaited(_retryLocalAttachment(message.localId));
      return;
    }

    final now = DateTime.now();
    setState(() {
      final updatedMessages = List<ChatMessage>.from(_messages);
      final curIdx = updatedMessages.indexWhere(
        (m) => m.localId == message.localId,
      );
      if (curIdx != -1) {
        updatedMessages[curIdx] = message.copyWith(
          status: ChatMessageStatus.pending,
          lastAttemptAt: now,
        );
        _messages = _prepareMessages(updatedMessages);
        _rescheduleRetryTimer();
      }
    });

    unawaited(_service.messagesDao.updateMessageAttempt(message.localId, now));

    debugPrint(
      '[CHAT_DIAG] Retrying SEND_MESSAGE: local_id=${message.localId}, conv_id=${_chat.id}',
    );

    try {
      await _service.sendTextMessage(
        localId: message.localId,
        conversationId: _chat.id,
        text: message.text?.trim().isNotEmpty == true
            ? message.text!
            : message.attachment?.fileName ?? '',
        assetId: assetId.isEmpty ? null : assetId,
        repliedToSeqId: message.replyTo?.seqId,
        durationMs: message.attachment?.duration?.inMilliseconds,
        isForwarded: message.isForwarded,
      );
    } catch (e) {
      if (!mounted) return;

      // Transport failure on a retry: the row is still PENDING and the
      // outbox keeps ownership of it.
      if (e is ChatTransportException) {
        setState(() {
          final updatedMessages = List<ChatMessage>.from(_messages);
          final curIdx = updatedMessages.indexWhere(
            (m) => m.localId == message.localId,
          );
          if (curIdx != -1) {
            updatedMessages[curIdx] = updatedMessages[curIdx].copyWith(
              status: ChatMessageStatus.pending,
            );
            _messages = _prepareMessages(updatedMessages);
            _rescheduleRetryTimer();
          }
        });
        return;
      }

      setState(() {
        final updatedMessages = List<ChatMessage>.from(_messages);
        final curIdx = updatedMessages.indexWhere(
          (m) => m.localId == message.localId,
        );
        if (curIdx != -1) {
          updatedMessages[curIdx] = updatedMessages[curIdx].copyWith(
            status: ChatMessageStatus.failed,
            lastAttemptAt: now,
          );
          _messages = _prepareMessages(updatedMessages);
          _rescheduleRetryTimer();
        }
      });
    }
  }

  /// Shows the attachment as uploading again and hands it back to the
  /// outbox, which tells [_onAttachmentState] how it went.
  Future<void> _retryLocalAttachment(String localId, {Future<void>? after}) {
    setState(() {
      _messages = _prepareMessages([
        for (final m in _messages)
          m.localId == localId
              ? m.copyWith(
                  status: ChatMessageStatus.pending,
                  lastAttemptAt: DateTime.now(),
                  attachment: m.attachment?.copyWith(
                    uploadState: ChatUploadState.uploading,
                  ),
                )
              : m,
      ]);
      _rescheduleRetryTimer();
    });
    return _service.attachments.retry(localId, after: after);
  }

  Future<void> _retryAllPending() async {
    final pendingOrFailed = _messages
        .where(
          (message) =>
              message.isMe &&
              message.seqId == null &&
              message.isEligibleForRetry() &&
              (message.status == ChatMessageStatus.pending ||
                  message.status == ChatMessageStatus.failed),
        )
        .toList();

    if (pendingOrFailed.isEmpty) return;

    final now = DateTime.now();
    setState(() {
      _messages = _prepareMessages(
        _messages.map((message) {
          if (!pendingOrFailed.any((m) => m.localId == message.localId)) {
            return message;
          }

          return message.copyWith(
            status: ChatMessageStatus.pending,
            lastAttemptAt: now,
          );
        }).toList(),
      );
      _rescheduleRetryTimer();
    });

    // Files not uploaded yet, one after the other, in the chat's order.
    Future<void>? previous;
    for (final message in pendingOrFailed) {
      final assetId = message.attachment?.assetId.trim() ?? '';
      if (!assetId.startsWith(AttachmentOutbox.localPrefix)) continue;
      previous = _retryLocalAttachment(message.localId, after: previous);
    }

    for (final message in pendingOrFailed) {
      final assetId = message.attachment?.assetId.trim() ?? '';
      if (assetId.startsWith(AttachmentOutbox.localPrefix)) continue;
      unawaited(
        _service.messagesDao.updateMessageAttempt(message.localId, now),
      );
      if (message.kind != ChatMessageKind.text && assetId.isEmpty) continue;

      debugPrint(
        '[CHAT_DIAG] Retrying message: local_id=${message.localId}, conv_id=${_chat.id}',
      );

      try {
        await _service.sendTextMessage(
          localId: message.localId,
          conversationId: _chat.id,
          // Same non-empty-text rule as the initial send (backend B-6):
          // a voice retry falls back to the attachment file name when the
          // in-memory text is empty. The original local_id is reused, so
          // the server dedupes if the first send actually persisted.
          text: message.text?.trim().isNotEmpty == true
              ? message.text!
              : message.attachment?.fileName ?? '',
          assetId: assetId.isEmpty ? null : assetId,
          repliedToSeqId: message.replyTo?.seqId,
        );
      } catch (e) {
        debugPrint(
          '[CHAT_DIAG] Retry failed for local_id=${message.localId}: $e',
        );
        if (mounted) {
          setState(() {
            final updatedMessages = List<ChatMessage>.from(_messages);
            final idx = updatedMessages.indexWhere(
              (m) => m.localId == message.localId,
            );
            if (idx != -1) {
              updatedMessages[idx] = updatedMessages[idx].copyWith(
                status: ChatMessageStatus.failed,
                lastAttemptAt: now,
              );
              _messages = _prepareMessages(updatedMessages);
              _rescheduleRetryTimer();
            }
          });
        }
      }
    }
  }

  Future<void> _deleteUnsentMessage(ChatMessage message) async {
    if (!message.isMe || message.seqId != null) return;

    final localId = message.localId;
    setState(() {
      final updated = _messages.where((m) => m.localId != localId).toList();
      _messages = _prepareMessages(updated);
      _rescheduleRetryTimer();
    });

    try {
      await _service.deleteUnsentMessage(localId);
    } catch (e) {
      debugPrint('[CHAT_DIAG] deleteUnsentMessage failed for $localId: $e');
    }
  }

  /// "Delete for me": hides [message] from THIS account's local history only.
  ///
  /// No server request is made. The UI changes only after the SQLite write
  /// succeeded, so there is nothing to roll back on failure.
  Future<void> _deleteMessageForMe(ChatMessage message) =>
      _deleteForMe([message]);

  Future<void> _deleteForMe(List<ChatMessage> messages) async {
    final hidden = <int>{};
    var failed = false;
    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }
      final seqId = message.seqId;
      if (seqId == null) {
        _showSnackBar(context.l10n.onlySentMessagesCanBeDeleted);
        return;
      }
      try {
        final done = await _service.deleteMessageForMe(
          conversationId: _chat.id,
          seqId: seqId,
        );
        done ? hidden.add(seqId) : failed = true;
      } catch (e) {
        debugPrint('CHAT_DIAG: delete for me failed: $e');
        failed = true;
      }
      if (!mounted) return;
    }

    if (failed) _showSnackBar(context.l10n.couldNotDeleteTheMessage);
    if (hidden.isEmpty) return;
    setState(() {
      _locallyDeletedSeqIds = {..._locallyDeletedSeqIds, ...hidden};
      _messages = _prepareMessages(_messages);
      if (hidden.contains(_replyingTo?.seqId)) _replyingTo = null;
    });
    if (hidden.contains(_editing?.seqId)) _endEdit();
  }

  bool _canDeleteForEveryone(ChatMessage message) =>
      ChatService.canRequestMessageDeletionFromClient(
        message,
        role: _chat.isGroup ? _myRole() : ConversationRole.member,
      );

  /// Sends the documented WebSocket DELETE_MESSAGE frame.
  ///
  /// No REST endpoint is used and no client-side time window is enforced:
  /// the backend is the single authority on whether a message may still be
  /// deleted (MESSAGE_DELETED broadcast = success, DELETE_FAILED/ERROR =
  /// rejection, handled with a local restore).
  Future<void> _deleteMessage(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    if (!_canDeleteForEveryone(message)) {
      final reason = ChatService.deleteMessageUnavailableReason(message).trim();
      _showSnackBar(reason.isEmpty ? context.l10n.messageCannotDelete : reason);
      return;
    }

    final seqId = message.seqId;

    if (seqId == null) {
      _showSnackBar(context.l10n.messageStillSending);
      return;
    }

    try {
      await _service.deleteMessage(conversationId: _chat.id, seqId: seqId);

      _markMessageDeletedInMemory(seqId);

      try {
        await _service.messagesDao.deleteMessagesBySeqIds(_chat.id, [seqId]);
      } catch (e) {
        debugPrint('CHAT_DIAG: local delete tombstone persistence failed: $e');
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: DELETE_MESSAGE send failed: $e');
      if (mounted) {
        _showSnackBar(
          userMessageFor(e, fallback: context.l10n.couldNotDeleteMessage),
        );
      }
    }
  }

  Future<void> _restoreDraft() async {
    _draftAccount = await _service.getCurrentUserId() ?? '';
    unawaited(VoiceDraftStore.ensureLoaded(_draftAccount));
    await ChatDraftStore.ensureLoaded(_draftAccount);
    final draft = ChatDraftStore.of(_chat.id);
    if (!mounted || draft.isEmpty || _draftTouched) return;
    _lastComposerText = draft; // not typing: nobody is told
    _messageController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  /// Keeps what is being written; while a message is being edited, what
  /// was written before the edit.
  void _saveDraft() {
    _draftTimer?.cancel();
    if (!_draftTouched) return;
    unawaited(
      ChatDraftStore.save(
        _draftAccount,
        _chat.id,
        _editing == null ? _messageController.text : _draftBeforeEdit,
      ),
    );
  }
}
