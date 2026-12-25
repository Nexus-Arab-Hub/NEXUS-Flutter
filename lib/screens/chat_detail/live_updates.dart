part of '../chat_detail_screen.dart';

/// What the server pushes while the chat is open, and telling it what was
/// read.
extension _LiveUpdates on _ChatDetailScreenState {
  void _onFrame(Map<String, dynamic> frame) {
    final type = _service.frameType(frame);

    switch (type) {
      case 'SEND_ACK':
        unawaited(_onSendAck(frame));
        break;
      case frameTypeAttachmentState:
        _onAttachmentState(frame);
        break;
      case 'PUSH_MESSAGE':
        _onPushMessage(frame);
        break;
      case 'MESSAGE_DELETED':
        _onMessageDeleted(frame);
        break;
      case 'MESSAGE_EDITED':
        unawaited(_onMessageEdited(frame));
        break;
      case 'MESSAGE_DELIVERED':
      case 'MESSAGE_READ':
        unawaited(_onReceipt(frame));
        break;
      case 'CONVERSATION_UPDATED':
        _onConversationUpdated(frame);
        break;
      case 'CONVERSATION_DELETED':
        // ACK + local cascade delete are handled centrally by ChatService
        // (_handleConversationDeleted) with the event's own conversation
        // id. This screen only leaves the now-deleted conversation — a
        // second ack from here would duplicate the service's.
        final payload = _service.framePayload(frame);
        final deletedId =
            (frame['conversation_id'] ??
                    frame['conversationId'] ??
                    payload['conversation_id'] ??
                    payload['conversationId'] ??
                    '')
                .toString()
                .trim();
        // Every deleted chat is announced here, not only this one.
        if (mounted && deletedId == _chat.id) _leaveDeletedChat();
        break;
      case 'MESSAGE_REACTION':
        unawaited(_onReactionFrame(frame));
        break;
      case 'ERROR' when ChatService.isReactionErrorFrame(frame):
        // ChatService already undid the reaction it matched to this error
        // and named its message here.
        final convId = (frame['conversation_id'] ?? '').toString();
        final seq = parseSeqId(frame['seq_id']);
        if (convId == _chat.id && seq != null) {
          unawaited(_refreshReactions(seq));
          _showSnackBar(context.l10n.reactionFailed);
        }
        break;
      case 'ERROR' when ChatService.isEditErrorFrame(frame):
        // ChatService already undid the edit, announced the old text and
        // named its message here.
        if ((frame['conversation_id'] ?? '').toString() == _chat.id) {
          _showSnackBar(context.l10n.editFailed);
        }
        break;
      case 'DELETE_FAILED':
      case 'ERROR':
        // When this answers OUR outstanding delete request, ChatService
        // (running ahead in its serialized frame chain) has already
        // restored the optimistically tombstoned row and injected the
        // delete's coordinates into this frame. Reload so the message
        // reappears, then tell the user.
        debugPrint('CHAT: server error frame: ${frame['code'] ?? type}');
        // Resync only when the frame concerns a message: a rejected delete
        // (ChatService injects its seq_id into an ERROR it attributes to
        // our delete). Any other ERROR (e.g. a rate limit) used to start a
        // full conversation sync each time.
        final concernsMessage =
            type == 'DELETE_FAILED' ||
            (frame['seq_id'] ?? frame['seqId']) != null;
        // The server's own wording is English and technical: not shown.
        _showSnackBar(
          concernsMessage
              ? context.l10n.theMessageCouldNotBeDeleted
              : context.l10n.somethingWentWrongTryAgain,
        );
        if (concernsMessage) unawaited(_loadMessages());
        break;
    }
  }

  Future<void> _onSendAck(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);

    final localId =
        (frame['local_id'] ??
                frame['localId'] ??
                payload['local_id'] ??
                payload['localId'] ??
                '')
            .toString();

    final status =
        (frame['status'] ??
                frame['error_code'] ??
                frame['errorCode'] ??
                payload['status'] ??
                payload['error_code'] ??
                payload['errorCode'] ??
                '')
            .toString()
            .toUpperCase();

    final seqId = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );

    final errorCode =
        frame['error_code'] ??
        frame['errorCode'] ??
        payload['error_code'] ??
        payload['errorCode'];

    final failed = status.contains('FAILED');

    debugPrint(
      '[CHAT_DIAG] SEND_ACK received: local_id=$localId, status=$status, seq_id=$seqId, error_code=$errorCode',
    );

    final index = _messages.indexWhere((item) => item.localId == localId);

    if (index == -1) {
      debugPrint(
        '[CHAT_DIAG] ACK match result: local_id=$localId not found in messages list',
      );
      return;
    }

    if (_messages[index].conversationId != _chat.id) {
      debugPrint(
        '[CHAT_DIAG] ACK match rejected: message conversationId ${_messages[index].conversationId} != current conversation ${_chat.id}',
      );
      return;
    }

    final current = _messages[index];
    var incomingStatus = failed
        ? ChatMessageStatus.failed
        : ChatMessageStatus.sent;

    if (!failed && seqId != null) {
      // Aggregate per-member watermarks ("EVERY other member has
      // delivered/read up to X"), 0 when no aggregate level is known.
      final readWm = await _service.getReadWatermark(_chat.id);
      final deliveredWm = await _service.getDeliveredWatermark(_chat.id);

      if (seqId <= readWm) {
        incomingStatus = ChatMessageStatus.read;
      } else if (seqId <= deliveredWm) {
        incomingStatus = ChatMessageStatus.delivered;
      }
    }

    final resolvedStatus = mergeChatMessageStatus(
      current.status,
      incomingStatus,
    );

    debugPrint(
      '[CHAT_DIAG] ACK match success: local_id=$localId matched index=$index, '
      'ack_status=${incomingStatus.name}, resolved_status=${resolvedStatus.name}, seq_id=$seqId',
    );

    setState(() {
      final updatedMessages = List<ChatMessage>.from(_messages);
      updatedMessages[index] = current.copyWith(
        status: resolvedStatus,
        seqId: seqId ?? current.seqId,
        lastAttemptAt: failed ? DateTime.now() : current.lastAttemptAt,
      );
      _messages = _prepareMessages(updatedMessages);
      _rescheduleRetryTimer();
    });

    if (failed && resolvedStatus == ChatMessageStatus.failed) {
      final code =
          (frame['error_code'] ??
                  frame['errorCode'] ??
                  payload['error_code'] ??
                  payload['errorCode'] ??
                  '')
              .toString();

      _showSnackBar(
        // The code itself is for the log above, not for the user.
        switch (code.trim().toUpperCase()) {
          'UNAUTHORIZED' => currentL10n().sendRefusedNotMember,
          'INVALID_CONVERSATION' => currentL10n().sendRefusedChatGone,
          _ => currentL10n().couldNotSendTheMessage,
        },
      );
    } else if (failed) {
      debugPrint(
        '[CHAT_DIAG] Ignoring stale SEND_ACK FAILED for local_id=$localId: '
        'message already advanced to ${current.status.name}',
      );
    }
  }

  Future<void> _onPushMessage(Map<String, dynamic> frame) async {
    final rawIncoming = _service.messageFromWs(
      frame,
      currentUserId: _currentUserId,
    );

    if (rawIncoming.conversationId.isNotEmpty &&
        rawIncoming.conversationId != _chat.id) {
      return;
    }

    final hydratedList = await _hydrateMessageAttachments([
      rawIncoming,
    ], resolveMissingMetadata: true);

    if (!mounted || hydratedList.isEmpty) return;

    final incoming = hydratedList.first;

    final existing = _messages.indexWhere(
      (item) =>
          item.localId == incoming.localId ||
          (incoming.seqId != null && item.seqId == incoming.seqId),
    );

    if (existing != -1) {
      final current = _messages[existing];

      final resolvedStatus = mergeChatMessageStatus(
        current.status,
        ChatMessageStatus.sent,
      );

      final updated = current.copyWith(
        seqId: current.seqId ?? incoming.seqId,
        status: resolvedStatus,
        text: (incoming.text ?? '').isEmpty ? current.text : incoming.text,
        kind: incoming.kind == ChatMessageKind.text
            ? current.kind
            : incoming.kind,
        // The echo of my own voice note must not reset its length to 0.
        attachment: mergeIncomingAttachment(
          current.attachment,
          incoming.attachment,
        ),
        voiceWaveform: current.voiceWaveform ?? incoming.voiceWaveform,
        isForwarded: current.isForwarded || incoming.isForwarded,
      );

      setState(() {
        final updatedMessages = List<ChatMessage>.from(_messages);
        updatedMessages[existing] = updated;
        _messages = _prepareMessages(updatedMessages);
      });

      _preloadInlineImages(
        [updated],
        allowDownload: _mayAutoDownload(updated),
        waitForTap: !_mayAutoDownload(updated),
      );
      _preloadVoiceAttachments([updated], allowDownload: true);
    } else if (_hasNewer || _revealing) {
      return;
    } else if (incoming.seqId != null &&
        _windowFloorSeq != null &&
        incoming.seqId! < _windowFloorSeq!) {
      // An older message outside the loaded window (e.g. redelivered after
      // a reconnect): it is in SQLite and shows when that page loads.
      return;
    } else {
      // Decided before the list grows: was the user following along?
      final following = _isNearBottom;
      // The name this chat already shows for them: without it the message
      // appeared nameless, then everything was drawn again.
      final known = incoming.senderName.isNotEmpty
          ? null
          : _messages
                .where(
                  (m) =>
                      m.senderId == incoming.senderId &&
                      m.senderName.isNotEmpty,
                )
                .lastOrNull
                ?.senderName;
      final named = known == null
          ? incoming
          : incoming.copyWith(senderName: known);
      if (following &&
          !_searchWindow &&
          _screenOnTop &&
          (!_receivedEntrance.isRunning ||
              _receivedEntrance.elapsed > MessageEntrance.received)) {
        _receivedEntrance
          ..reset()
          ..start();
        _entering.add(named.localId);
      }
      setState(() {
        _messages = _prepareMessages([..._messages, named]);
      });

      // Someone reading older messages stays where they are; the
      // jump-to-latest button counts what arrived meanwhile.
      if (following) _scrollToBottomUnlessSearching();
      _resolveSenderName(incoming);
      _loadSenderPhotos([incoming]);
      _preloadInlineImages(
        [incoming],
        allowDownload: _mayAutoDownload(incoming),
        waitForTap: !_mayAutoDownload(incoming),
      );
      _preloadVoiceAttachments([incoming], allowDownload: true);
    }

    // ACK_DELIVERY is sent centrally from ChatService for every incoming push.
    // This screen only updates local read state and optionally sends ACK_READ,
    // because read depends on the message being visible here.
    if (incoming.seqId != null && !incoming.isMe) _scheduleReadAck();
  }

  /// DELETE_ACK is sent centrally from ChatService for every MESSAGE_DELETED
  /// frame. This screen only updates the visible in-memory list.
  void _onMessageDeleted(Map<String, dynamic> frame) {
    final payload = _service.framePayload(frame);

    final conversationId =
        (frame['conversation_id'] ??
                frame['conversationId'] ??
                payload['conversation_id'] ??
                payload['conversationId'] ??
                '')
            .toString();

    if (conversationId.isNotEmpty && conversationId != _chat.id) {
      return;
    }

    final seqId = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );

    if (seqId == null) return;

    _markMessageDeletedInMemory(seqId);
  }

  void _markMessageDeletedInMemory(int seqId) {
    setState(() {
      final updated = _messages.map((message) {
        if (message.seqId != seqId) return message;

        return message.copyWith(
          isDeleted: true,
          kind: ChatMessageKind.deleted,
          text: '',
        );
      }).toList();

      _messages = _prepareMessages(updated);

      if (_replyingTo?.seqId == seqId) {
        _replyingTo = null;
      }
    });
    if (_editing?.seqId == seqId) _endEdit();
  }

  /// Shows a message's new content; ChatService has stored it already.
  Future<void> _onMessageEdited(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);
    final conversationId =
        (frame['conversation_id'] ?? payload['conversation_id'] ?? '')
            .toString();
    final seqId = parseSeqId(frame['seq_id'] ?? payload['seq_id']);
    if (conversationId != _chat.id || seqId == null) return;

    final row = await _service.messagesDao.getMessageBySeqId(_chat.id, seqId);
    if (!mounted || row == null || row.status == 'DELETED') return;
    final index = _messages.indexWhere((m) => m.seqId == seqId);
    if (index < 0) return; // not loaded; read from SQLite when it is
    final current = _messages[index];
    if ((row.assetId ?? '') != (current.attachment?.assetId ?? '')) {
      // Another attachment: it needs the usual preparation.
      unawaited(_loadMessages());
      return;
    }
    setState(() {
      final updated = List<ChatMessage>.of(_messages);
      updated[index] = current.copyWith(
        text: row.text ?? '',
        isEdited: row.isEdited,
      );
      _messages = _prepareMessages(updated);
    });
  }

  /// MESSAGE_DELIVERED / MESSAGE_READ: a SINGLE member acked everything up
  /// to some seq. The screen never turns that raw cursor into a display
  /// status on its own — the per-member receipts persisted by ChatService
  /// (ahead of this frame in the serialized chain) are recomputed into
  /// "delivered/read by EVERY other member" statuses, and only those are
  /// applied here to the caller's own messages.
  Future<void> _onReceipt(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);

    final conversationId =
        (frame['conversation_id'] ??
                frame['conversationId'] ??
                payload['conversation_id'] ??
                payload['conversationId'] ??
                '')
            .toString();

    if (conversationId.isNotEmpty && conversationId != _chat.id) {
      return;
    }

    debugPrint(
      '[CHAT_DIAG] Receipt frame received: conv=${_chat.id} — applying '
      'aggregate receipt statuses from local DB',
    );

    await _applyReceiptStatusesFromDb();
  }

  Future<void> _applyReceiptStatusesFromDb() async {
    final currentUserId = await _service.getCurrentUserId() ?? '';
    if (currentUserId.isEmpty) return;

    // Only what can still change: my loaded messages nobody has read yet.
    int? from;
    for (final message in _messages) {
      final seq = message.seqId;
      if (!message.isMe ||
          seq == null ||
          message.status == ChatMessageStatus.read) {
        continue;
      }
      if (from == null || seq < from) from = seq;
    }
    if (from == null) return;

    final statuses = await _service.messagesDao.getOwnSeqStatusMap(
      _chat.id,
      currentUserId,
      fromSeqId: from,
    );

    if (!mounted || statuses.isEmpty) return;

    // Ticks never move or hide a message, so the list needs no sorting.
    List<ChatMessage>? updated;
    for (var i = 0; i < _messages.length; i++) {
      final message = _messages[i];
      if (!message.isMe) continue;
      final raw = statuses[message.seqId];
      if (raw == null || raw.isEmpty) continue;
      final status = mergeChatMessageStatus(
        message.status,
        parseChatMessageStatus(raw),
      );
      if (status == message.status) continue;
      (updated ??= List.of(_messages))[i] = message.copyWith(status: status);
    }
    if (updated != null) setState(() => _messages = updated!);
  }

  void _onConversationUpdated(Map<String, dynamic> frame) {
    // ACK_CONVERSATION_UPDATE is sent centrally by ChatService
    // (_handleConversationUpdated) using the conversation id from the
    // event itself — including updates for OTHER conversations, which
    // this screen must never ack with the open chat's id. Here we only
    // refresh the visible chat when the event actually targets it.
    try {
      final updated = ChatConversation.fromJson(
        frame,
        currentUserId: _currentUserId,
      );

      if (updated.id.isEmpty || updated.id != _chat.id) {
        return;
      }

      setState(() => _chat = updated);

      _resolveHeaderName();
      _loadHeaderPhoto();
    } catch (_) {
      // Parse failures are logged by the service; nothing to refresh.
    }
  }

  /// News from [AttachmentOutbox] about an attachment of this chat.
  void _onAttachmentState(Map<String, dynamic> frame) {
    if (!mounted || frame['conversation_id'] != _chat.id) return;
    final index = _messages.indexWhere((m) => m.localId == frame['local_id']);
    if (index == -1) return;
    final current = _messages[index];
    final uploaded = frame['attachment'];

    if (uploaded is ChatAttachment) {
      final bytes = _inlineImageFor(current);
      if (bytes != null && _attachmentLooksImage(uploaded)) {
        _keepInlineImage(uploaded.assetId, bytes);
      }
      setState(() {
        final updated = List<ChatMessage>.from(_messages);
        updated[index] = current.copyWith(attachment: uploaded);
        _messages = _prepareMessages(updated);
      });
      return;
    }

    if (frame['state'] != ChatUploadState.failed) return;
    setState(() {
      final updated = List<ChatMessage>.from(_messages);
      updated[index] = current.copyWith(
        status: ChatMessageStatus.failed,
        lastAttemptAt: DateTime.now(),
        attachment: current.attachment?.copyWith(
          uploadState: ChatUploadState.failed,
        ),
      );
      _messages = _prepareMessages(updated);
      _rescheduleRetryTimer();
    });
    final message = frame['message'];
    if (message is String) _showSnackBar(message);
  }

  /// Reports what is on screen now as read, shortly: called while
  /// scrolling, so at most a few times a second.
  void _scheduleReadAck() {
    if (!_mayAckRead || (_readAckTimer?.isActive ?? false)) return;
    _readAckTimer = Timer(
      const Duration(milliseconds: 300),
      () => _ackLatestRead(),
    );
  }

  /// The newest message the user can see: all of them at the bottom of the
  /// chat, else the lowest one on screen. 0 when it cannot be told.
  int _seenSeq() {
    if (!_hasNewer && _isNearBottom) {
      // Hidden messages were still received: the read cursor must cover
      // them, or the sender would never see them as read.
      return ChatService.highestReceivedSeqId(_messages, _locallyDeletedSeqIds);
    }
    final area = _listAreaKey.currentContext?.findRenderObject();
    if (area is! RenderBox || !area.hasSize) return 0;
    final bottom =
        area.localToGlobal(Offset.zero).dy + area.size.height - _composerHeight;
    for (final message in _messages.reversed) {
      final seqId = message.seqId;
      if (seqId == null) continue;
      final box = _messageKeys[message.localId]?.currentContext
          ?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      // Its first lines are enough for a message taller than the screen.
      if (top + min(box.size.height, 48) <= bottom) return seqId;
    }
    return 0;
  }

  /// Marks as read what is on screen, if someone can be looking at it.
  /// Only news is reported, unless [always] (after a sync).
  void _ackLatestRead({bool always = false}) {
    if (!mounted || _searchWindow || _revealing || !_screenOnTop) return;
    final appState = WidgetsBinding.instance.lifecycleState;
    if (appState != null && appState != AppLifecycleState.resumed) return;
    final maxSeq = max(_seenSeq(), _ackedReadSeq);
    if (maxSeq == 0 || (!always && maxSeq == _ackedReadSeq)) return;
    _ackedReadSeq = maxSeq;

    unawaited(
      // E.g. the database closing on sign-out: the server still has it.
      _service.markConversationRead(_chat.id, maxSeq).catchError((Object e) {
        debugPrint('CHAT: read mark not saved: ${e.runtimeType}');
      }),
    );

    if (_chat.type == ChatType.group ||
        PrivacySettingsStore.readReceiptsEnabled) {
      _service.ackRead(conversationId: _chat.id, lastReadSeqId: maxSeq);
    }
  }
}
