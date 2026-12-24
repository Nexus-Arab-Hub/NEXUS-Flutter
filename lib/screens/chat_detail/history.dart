part of '../chat_detail_screen.dart';

/// Loading the messages: the first page, older ones, and their order.
extension _History on _ChatDetailScreenState {
  bool _isUnreadAtOpen(ChatMessage m, int cursor) =>
      !m.isMe &&
      !m.isDeleted &&
      m.kind != ChatMessageKind.deleted &&
      (m.seqId ?? 0) > cursor;

  /// Scrolls to the first message that arrived since the last visit.
  /// Returns whether the chat is (now) anchored there.
  Future<bool> _openAtFirstUnread() async {
    if (_searchWindow || _revealing) return true;
    if (_unreadAnchorLocalId != null) return true;
    final cursor = _readCursorAtOpen;
    if (cursor == null || _messages.isEmpty || _isSearchActive) return false;
    // No cursor stored and the chat list showed nothing unread: we don't
    // know where the user stopped, so keep the usual newest-first opening.
    if (cursor == 0 && widget.chat.unreadCount == 0) return false;
    if (!_messages.any((m) => _isUnreadAtOpen(m, cursor))) return false;

    // The first unread may be older than the loaded page.
    final floor = _windowFloorSeq;
    if (cursor > 0 && _hasOlder && floor != null && floor > cursor + 1) {
      await _ensureLoadedDownTo(cursor + 1);
      if (!mounted) return false;
    }
    final index = _messages.indexWhere((m) => _isUnreadAtOpen(m, cursor));
    if (index < 0) return false;
    setState(() {
      _unreadAnchorLocalId = _messages[index].localId;
      _unreadAtOpen = _messages
          .skip(index)
          .where((m) => _isUnreadAtOpen(m, cursor))
          .length;
    });
    // Divider near the top, the new messages below it.
    await _revealMessage(
      _messages[index].localId,
      index,
      fraction: .7,
      animate: false,
    );
    return true;
  }

  /// Shows what this chat showed when it was last left, in its first frame.
  /// Not with unread messages: it then opens at the first of them.
  void _showRecentMessages() {
    final account = ChatService.knownUserId;
    if (account == null || widget.chat.unreadCount > 0) return;
    final recent = ChatRecentMessages.get(account, _chat.id);
    if (recent == null) return;
    _currentUserId = account;
    _locallyDeletedSeqIds = recent.hiddenSeqIds;
    _messages = _prepareMessages(recent.messages);
    _windowFloorSeq = recent.floorSeqId;
    _hasOlder = recent.hasOlder;
    _fromMemory = _messages.isNotEmpty;
    // The photos already in memory too, so none pops in a moment later.
    final photos = UserAvatarCache.instance;
    for (final id in {for (final m in _messages) m.senderId.trim()}) {
      final photo = id.isEmpty ? null : photos.cachedPhotoFor(id);
      if (photo != null) _senderPhotos[id] = photo;
    }
    final peer = _chat.type == ChatType.direct
        ? _chat.members
              .where((m) => m.userId.isNotEmpty && m.userId != account)
              .firstOrNull
        : null;
    if (peer != null) _headerPhoto = photos.cachedPhotoFor(peer.userId);
  }

  /// Keeps what the chat shows for the next time it opens.
  void _keepRecentMessages() {
    // A part of the history opened from a search is not its latest messages.
    if (_searchWindow || _hasNewer || _isLoading || _chatDeleted) return;
    if (_fromMemory) return; // nothing newer to keep
    ChatRecentMessages.put(
      _currentUserId,
      _chat.id,
      (
        messages: _messages,
        floorSeqId: _windowFloorSeq,
        hasOlder: _hasOlder,
        hiddenSeqIds: _locallyDeletedSeqIds,
      ),
      limit: _ChatDetailScreenState.pageSize,
      session: _memorySession,
    );
  }

  Future<void> _loadMessages() async {
    if (_searchWindow || _revealing) {
      _search.refresh();
      return;
    }
    final version = _windowVersion;
    final remembered = _fromMemory
        ? {for (final m in _messages) m.localId}
        : null;
    _slowLocalReadTimer?.cancel();
    setState(() {
      _isLoading = _messages.isEmpty;
      _slowLocalRead = false;
      _errorMessage = null;
    });
    if (_isLoading) {
      _slowLocalReadTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted && _isLoading) setState(() => _slowLocalRead = true);
      });
    }

    try {
      // Local-first: nothing below may wait on the network before the
      // messages stored in SQLite are on screen.
      //
      // Privacy settings come from SQLite at once and refresh from the
      // server in the background (the screen listens for the change). Read
      // receipts wait for them further down, before acking.
      final privacyReady = PrivacySettingsStore.ensureLoaded();

      // Decoded from the stored token; no network.
      final account = await _service.getCurrentUserId() ?? '';
      if (_fromMemory && account != _currentUserId && mounted) {
        // Another account's messages are never kept on screen.
        setState(() {
          _fromMemory = false;
          _messages = [];
          _windowFloorSeq = null;
          _hasOlder = false;
          _isLoading = true;
        });
      }
      _currentUserId = account;

      // Before anything below marks the chat read.
      try {
        _readCursorAtOpen ??= await _service.ownReadCursor(
          widget.chat.id,
          account: account,
        );
      } catch (_) {
        _readCursorAtOpen ??= 0;
      }

      // The other person's photo, from memory when it was shown in the
      // chat list (no placeholder flash), else from the avatar cache. It
      // used to wait for two server calls further down.
      unawaited(_loadHeaderPhoto());

      try {
        _locallyDeletedSeqIds = await _service.getLocallyDeletedSeqIds(
          widget.chat.id,
        );
      } catch (e) {
        debugPrint('CHAT_DIAG: loading locally deleted ids failed: $e');
      }

      // Fast initial render from SQLite cache: the newest page only. On a
      // reload (reconnect, retry) with messages already showing, the window
      // the user is reading stays as it is and the sync below refreshes it.
      var initialCached = const <ChatMessage>[];
      if (version != _windowVersion || !mounted) return;
      if (_messages.isEmpty || remembered != null) {
        final page = await _service.loadCachedMessagesPage(
          widget.chat.id,
          limit: _ChatDetailScreenState.pageSize,
          account: account,
        );
        if (version != _windowVersion || !mounted) return;
        initialCached = page.messages;
        if (remembered != null) {
          // The page takes the place of what was remembered, never joined
          // to it: messages in between may be missing.
          _windowFloorSeq = null;
          _hasOlder = false;
          _fromMemory = false;
        }
        if (_windowFloorSeq == null && page.floorSeqId != null) {
          _windowFloorSeq = page.floorSeqId;
          _hasOlder = page.hasOlder;
        }
      }
      if (initialCached.isEmpty && _hasOlder && mounted) {
        // The newest page was all hidden ("Delete for me"): look further.
        await _loadOlderPage();
      }
      final hydratedCached = initialCached.isEmpty || !mounted
          ? const <ChatMessage>[]
          : await _hydrateMessageAttachments(
              initialCached,
              resolveMissingMetadata: false,
            );
      if (!mounted) return;

      if (version != _windowVersion) return;
      // The local read is done: what the phone has is on screen now, and
      // nothing below blocks it (an empty result shows the truthful empty
      // state while the sync checks the server).
      _slowLocalReadTimer?.cancel();
      setState(() {
        if (hydratedCached.isNotEmpty || remembered != null) {
          final read = {for (final m in hydratedCached) m.localId};
          _messages = _prepareMessages([
            ...hydratedCached,
            // Sent, or loaded, while the page was being read.
            if (remembered != null)
              for (final m in _messages)
                if (!remembered.contains(m.localId) && !read.contains(m.localId))
                  m,
          ]);
        }
        _isLoading = false;
        _slowLocalRead = false;
      });
      if (remembered != null) {
        // Already scrolled to the top meanwhile: older ones were held back.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) _onScroll();
        });
      }

      if (hydratedCached.isNotEmpty) {
        _loadSenderPhotos(hydratedCached);
        // Inline images load lazily, as their rows are built (on screen or
        // about to be): see _requestInlineImage.
        _preloadVoiceAttachments(hydratedCached, allowDownload: false);
        _rescheduleRetryTimer();
        await _openAtFirstUnread();
        if (!mounted) return;
        unawaited(
          privacyReady.then((_) {
            _mayAckRead = true;
            _scheduleReadAck();
          }, onError: (_) {}),
        );
      }

      // My own name and photo, after the messages are already showing.
      unawaited(_loadCurrentUserProfile());

      // Live messages first, then the server work side by side: the
      // conversation/header refresh no longer delays the sync (each of its
      // calls can take up to 15 s on a poor network), and frames arriving
      // meanwhile are shown at once instead of after it.
      if (version != _windowVersion || !mounted) return;
      _frameSubscription ??= _service.frames.listen(_onFrame);
      unawaited(_refreshConversationInfo());

      // Then only the loaded window is read again (the newest page plus
      // older pages the user already loaded), whatever the history's size.
      await _service.syncConversation(_chat.id, priority: true);
      if (!mounted || version != _windowVersion) return;
      final loadedFloor = _windowFloorSeq;
      final window = await _service.loadCachedMessagesPage(
        _chat.id,
        limit: loadedFloor == null ? _ChatDetailScreenState.pageSize : null,
        fromSeqId: loadedFloor,
        resolveNames: true,
      );
      if (!mounted || version != _windowVersion) return;
      final hydratedMessages = await _hydrateMessageAttachments(
        window.messages,
        resolveMissingMetadata: true,
      );

      if (!mounted) return;

      if (version != _windowVersion) return;
      // Cached messages were on screen while syncing: if the user scrolled
      // up meanwhile, the synced list must not pull them back down.
      final hadCachedList = _messages.isNotEmpty;
      final following = !hadCachedList || _isNearBottom;
      setState(() {
        // Older pages may have loaded while attachments were prepared:
        // keep them, and their floor.
        final floor = loadedFloor ?? window.floorSeqId;
        final current = _windowFloorSeq;
        final floorMovedMeanwhile =
            floor != null && current != null && current < floor;
        _messages = _prepareMessages(
          _ChatDetailScreenState._mergeOlder(_ChatDetailScreenState._olderThan(_messages, floor), hydratedMessages),
        );
        if (!floorMovedMeanwhile) {
          _windowFloorSeq = floor;
          _hasOlder = window.hasOlder;
        }
        _syncedOnce = true;
        _initialSyncRunning = false;
        _isLoading = false;
      });

      unawaited(_refreshStreak());
      _loadSenderPhotos(hydratedMessages);
      _preloadVoiceAttachments(hydratedMessages, allowDownload: true);
      // Whether to send read receipts depends on the user's setting.
      await privacyReady;
      if (!mounted) return;
      // Messages that arrived while away may only come with the sync.
      final anchored = await _openAtFirstUnread();
      if (!mounted) return;
      _mayAckRead = true;
      if (anchored && _ackedReadSeq == 0) {
        _scheduleReadAck(); // once it has moved to the first unread
      } else {
        _ackLatestRead(always: true);
      }
      _rescheduleRetryTimer();
      if (following && !anchored) _scrollToBottomUnlessSearching();
    } catch (e) {
      if (!mounted || version != _windowVersion) return;
      _slowLocalReadTimer?.cancel();
      _mayAckRead = true;

      setState(() {
        _isLoading = false;
        _slowLocalRead = false;
        _initialSyncRunning = false;
        // Shown only when there is nothing to show instead (see
        // _buildMessagesArea): cached messages are never replaced by it.
        _errorMessage = userMessageFor(e, fallback: context.l10n.failedToLoadConversationMessages);
      });
    } finally {
      _fromMemory = false;
    }
  }

  /// The conversation's server copy (members, title) and the header name,
  /// refreshed in the background; what is shown stays if it fails.
  Future<void> _refreshConversationInfo() async {
    try {
      final fresh = await _service.getConversation(widget.chat.id);
      if (!mounted) return;
      setState(() => _chat = fresh);
    } catch (_) {
      // Offline, or refused: keep the conversation as shown.
    }
    if (!mounted) return;
    await _resolveHeaderName();
    if (!mounted) return;
    unawaited(_loadHeaderPhoto());
  }

  /// Works the 🔥 chat streak out again: when the first message of a day
  /// shows up, and after a sync, which may bring older days.
  Future<void> _refreshStreak() async {
    try {
      final days = await _service.messagesDao.getMessageDays(_chat.id);
      // A message just sent may not be stored yet.
      ChatStreakStore.update(_chat.id, [...days, ?_streakDay]);
    } catch (e) {
      debugPrint('CHAT: streak not refreshed: ${e.runtimeType}');
    }
  }

  List<ChatMessage> _prepareMessages(List<ChatMessage> messages) {
    // Every list update funnels through here, so hidden ("Delete for me")
    // messages are dropped for live frames and sync results alike.
    final visible = ChatService.excludeLocallyDeleted(
      messages,
      _locallyDeletedSeqIds,
    );
    final sorted = List<ChatMessage>.from(visible)..sort(_ChatDetailScreenState._compareMessages);
    final prepared = _withResolvedReplyPreviews(placeUnseenDeletions(sorted));
    _preserveReadingPosition(prepared);
    _syncMessageKeys(prepared);
    if (prepared.isNotEmpty) {
      final newest = prepared.last.createdAt.toLocal();
      final day = DateTime(newest.year, newest.month, newest.day);
      if (day != _streakDay) {
        _streakDay = day;
        unawaited(_refreshStreak());
      }
    }
    if (_selectedMessageIds.isNotEmpty) {
      _selectedMessageIds.retainAll(
        prepared.where(_canSelectMessage).map((message) => message.localId),
      );
    }
    return prepared;
  }

  /// A photo waiting to load learnt its size, so its frame will change.
  bool _photoFramesChange(List<ChatMessage> next) {
    final unknown = {
      for (final m in _messages)
        if (m.attachment != null && (m.attachment!.pixelWidth ?? 0) <= 0)
          m.localId,
    };
    return unknown.isNotEmpty &&
        next.any(
          (m) =>
              (m.attachment?.pixelWidth ?? 0) > 0 &&
              unknown.contains(m.localId),
        );
  }

  void _preserveReadingPosition(List<ChatMessage> next) {
    if ((_isNearBottom && !_hasNewer) ||
        _messages.isEmpty ||
        next.isEmpty ||
        (next.last.localId == _messages.last.localId &&
            !_photoFramesChange(next))) {
      return;
    }
    final viewport = _listAreaKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final origin = viewport.localToGlobal(Offset.zero).dy;
    final top = origin + _headerHeight;
    final bottom = origin + viewport.size.height - _composerHeight;
    for (final message in _messages.reversed) {
      final key = _messageKeys[message.localId];
      final box = key?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y >= bottom || y + box.size.height <= top) continue;
      final oldPixels = _scrollController.position.pixels;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final current = key?.currentContext?.findRenderObject();
        if (current is! RenderBox || !current.attached) return;
        final position = _scrollController.position;
        // Do not undo a user gesture that happened while the frame was pending.
        if ((position.pixels - oldPixels).abs() > 1) return;
        final delta = y - current.localToGlobal(Offset.zero).dy;
        if (delta.abs() > .5) {
          _scrollController.jumpTo(
            (position.pixels + delta).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
        }
      });
      break;
    }
  }

  /// Loads the next older page (all remaining history down to [fromSeqId]
  /// when given) from SQLite and puts it above
  /// the loaded messages. One load at a time; concurrent callers share it.
  Future<void> _loadOlderPage({int? fromSeqId}) {
    if (_searchWindow && fromSeqId == null) return _extendWindow(false);
    return _olderInFlight ??= _fetchOlderPage(fromSeqId: fromSeqId)
        .whenComplete(() {
          _olderInFlight = null;
        });
  }

  Future<void> _fetchOlderPage({int? fromSeqId}) async {
    final version = _windowVersion;
    final floor = _windowFloorSeq;
    if (!_hasOlder || floor == null || !mounted || _fromMemory) return;
    setState(() => _loadingOlder = true);

    try {
      var before = floor;
      var hasOlder = true;
      final added = <ChatMessage>[];
      // A page can be entirely hidden ("Delete for me"): keep going, a few
      // pages at most, until something visible turns up.
      for (var i = 0; i < 5 && hasOlder && added.isEmpty; i++) {
        final page = await _service.loadCachedMessagesPage(
          _chat.id,
          limit: fromSeqId != null ? null : _ChatDetailScreenState.pageSize,
          beforeSeqId: before,
          fromSeqId: fromSeqId,
        );
        hasOlder = page.hasOlder;
        added.addAll(page.messages);
        final pageFloor = page.floorSeqId;
        if (pageFloor == null) {
          hasOlder = false;
          break;
        }
        before = pageFloor;
      }

      if (!mounted) return;
      final hydrated = await _hydrateMessageAttachments(
        added,
        resolveMissingMetadata: _syncedOnce,
      );
      if (!mounted) return;

      setState(() {
        if (version != _windowVersion) return;
        // Merged with the list as it is now: live messages may have
        // arrived while the page loaded.
        _messages = _prepareMessages(_ChatDetailScreenState._mergeOlder(hydrated, _messages));
        if (_messages.isNotEmpty) _isLoading = false;
        if (_windowFloorSeq == floor) {
          _windowFloorSeq = before;
          _hasOlder = hasOlder;
        }
      });

      _loadSenderPhotos(hydrated);
      _preloadVoiceAttachments(hydrated, allowDownload: _syncedOnce);
    } catch (e) {
      debugPrint('CHAT_DIAG: loading older messages failed: $e');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// Loads older history down to [seqId] (a reply's original).
  Future<void> _ensureLoadedDownTo(int seqId) async {
    for (var i = 0; i < 20 && _hasOlder && mounted; i++) {
      final floor = _windowFloorSeq;
      if (floor == null || floor <= seqId) return;
      await _loadOlderPage(fromSeqId: seqId);
      if (_windowFloorSeq == floor && _olderInFlight == null) break;
    }
  }

  void _syncMessageKeys(List<ChatMessage> messages) {
    final ids = messages.map((message) => message.localId).toSet();

    _messageKeys.removeWhere((localId, _) => !ids.contains(localId));
    _dayDividers.removeWhere((at, _) => !ids.contains(at.$1));

    for (final message in messages) {
      _messageKeys.putIfAbsent(message.localId, () => GlobalKey());
    }
  }

  List<ChatMessage> _withResolvedReplyPreviews(List<ChatMessage> messages) {
    final bySeqId = <int, ChatMessage>{};

    for (final message in messages) {
      final seqId = message.seqId;
      if (seqId != null) {
        bySeqId[seqId] = message;
      }
    }

    return messages.map((message) {
      final reply = message.replyTo;
      final repliedSeqId = reply?.seqId;

      if (reply == null || repliedSeqId == null) {
        return message;
      }

      final original = bySeqId[repliedSeqId];
      if (original == null) {
        return message;
      }

      return message.copyWith(replyTo: ChatReplyPreview.fromMessage(original));
    }).toList();
  }
}
