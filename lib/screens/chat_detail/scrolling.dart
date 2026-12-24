part of '../chat_detail_screen.dart';

/// Where the list is: the latest message, a message to show, the floating
/// day.
extension _Scrolling on _ChatDetailScreenState {
  void _scrollAfterSend() {
    _tickOnSend();
    if (_hasNewer) {
      // The optimistic send is already on screen. Reconnect it to the
      // latest local page without dropping it while its INSERT is pending.
      final version = ++_windowVersion;
      _searchRevealSeq++;
      _revealing = false;
      _externalHit = null;
      _hasNewer = false;
      _searchWindow = false;
      _messages = _messages.where((m) => m.seqId == null).toList();
      _windowFloorSeq = null;
      _hasOlder = false;
      unawaited(_restoreTail(version));
    }
    _scrollToBottom();
  }

  Future<void> _restoreTail(int version) async {
    try {
      final page = await _service.loadCachedMessagesPage(
        _chat.id,
        limit: _ChatDetailScreenState.pageSize,
      );
      if (!mounted || version != _windowVersion) return;
      setState(() {
        _messages = _prepareMessages(_ChatDetailScreenState._mergeOlder(page.messages, _messages));
        _windowFloorSeq = page.floorSeqId;
        _hasOlder = page.hasOlder;
      });
    } catch (_) {
      if (mounted && version == _windowVersion) {
        _showSnackBar(context.l10n.couldNotLoadMessages);
      }
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels == 0) {
      return;
    }
    _autoScrolls++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        _autoScrollEnded();
        return;
      }

      _scrollController
          .animateTo(
            0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(_autoScrollEnded);
    });
  }

  /// Ends one automatic scroll; once none is left, loads the photos of the
  /// rows that are still built (on screen or about to be).
  void _autoScrollEnded() {
    if (_autoScrolls > 0) _autoScrolls--;
    if (_autoScrolls > 0 || !mounted) return;
    final deferred = Map<String, String>.of(_deferredInlineImages);
    _deferredInlineImages.clear();
    if (deferred.isEmpty) return;
    final byLocalId = {for (final m in _messages) m.localId: m};
    deferred.forEach((localId, assetId) {
      final message = byLocalId[localId];
      if (message == null) return;
      if (_messageKeys[localId]?.currentContext == null) return; // passed
      _requestInlineImage(message, assetId);
    });
  }

  /// Automatic jumps to the newest message (load, incoming message) must not
  /// pull the user away from a search result they are looking at. The user's
  /// own sends still scroll down.
  void _scrollToBottomUnlessSearching() {
    if (_searchWindow ||
        _revealing ||
        _selectedMessageIds.isNotEmpty ||
        _messageMenuOpen ||
        (_isSearchActive && _search.query.isNotEmpty)) {
      return;
    }
    _scrollToBottom();
  }

  Future<void> _jumpToRepliedMessage(ChatReplyPreview reply) async {
    final seqId = reply.seqId;

    if (seqId == null) {
      _showSnackBar(context.l10n.originalMessageIsNotAvailable);
      return;
    }

    var targetIndex = _messages.indexWhere((message) => message.seqId == seqId);

    if (targetIndex == -1 &&
        _hasOlder &&
        _windowFloorSeq != null &&
        seqId < _windowFloorSeq!) {
      await _ensureLoadedDownTo(seqId);
      if (!mounted) return;
      targetIndex = _messages.indexWhere((message) => message.seqId == seqId);
    }

    if (targetIndex == -1) {
      _showSnackBar(context.l10n.originalMessageIsNotAvailableIn);
      return;
    }

    final target = _messages[targetIndex];

    _highlightRepliedMessage(seqId);
    await _revealMessage(target.localId, targetIndex);
  }

  void _highlightRepliedMessage(int seqId) {
    _replyJumpHighlightTimer?.cancel();

    setState(() {
      _replyJumpHighlightedSeqId = seqId;
    });

    _replyJumpHighlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;

      setState(() {
        _replyJumpHighlightedSeqId = null;
      });
    });
  }

  double _messageRevealAlignment(double fraction) {
    if (!_scrollController.hasClients) return fraction;
    final viewport = _scrollController.position.viewportDimension;
    if (viewport <= _headerHeight + _composerHeight) return fraction;
    // Alignment is measured from the bottom of the reversed viewport.
    final usableHeight = viewport - _headerHeight - _composerHeight;
    return (_composerHeight + usableHeight * fraction) / viewport;
  }

  Future<void> _revealMessage(
    String localId,
    int index, {
    double fraction = .28,
    bool animate = true,
  }) async {
    if (_ensureMessageVisibleByKey(
      localId,
      fraction: fraction,
      animate: animate,
    )) {
      return;
    }
    // Translate chronological indexes to the reversed visual order. A chat
    // just opened has its list laid out only after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      unawaited(
        revealListItem(
          controller: _scrollController,
          index: _messages.length - 1 - index,
          itemCount: _messages.length,
          contextOf: (i) => i < _messages.length
              ? _messageKeys[_messages[_messages.length - 1 - i].localId]
                    ?.currentContext
              : null,
          alignment: _messageRevealAlignment(fraction),
          duration: animate
              ? const Duration(milliseconds: 260)
              : const Duration(milliseconds: 1),
        ),
      );
    });
  }

  bool _ensureMessageVisibleByKey(
    String localId, {
    double fraction = .28,
    bool animate = true,
  }) {
    final key = _messageKeys[localId];
    final context = key?.currentContext;

    if (context == null) return false;

    Scrollable.ensureVisible(
      context,
      duration: animate ? const Duration(milliseconds: 280) : Duration.zero,
      curve: Curves.easeOutCubic,
      alignment: _messageRevealAlignment(fraction),
    );

    return true;
  }

  /// Whether the user is at (or close to) the newest message. Unknown
  /// (no list yet) counts as yes, so a first load lands at the bottom.
  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.pixels - position.minScrollExtent < 160;
  }

  /// The day pill only floats while reading older messages, and not when the
  /// day's own divider is on screen.
  void _updateStickyDay() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final nearBottom = position.pixels - position.minScrollExtent < 160;
    var day = nearBottom ? null : _firstVisibleDay();
    if (day != null && _dividerReplacesPill(day)) day = null;
    final wantSticky = day != null;
    final changed =
        (day != null && day != _stickyDay) ||
        wantSticky != _stickyVisible;
    if (changed && mounted) {
      setState(() {
        if (day != null) _stickyDay = day;
        _stickyVisible = wantSticky;
      });
    }
    _stickyTimer?.cancel();
    _stickyTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted && _stickyVisible) setState(() => _stickyVisible = false);
    });
  }

  /// Day label of the first message visible at the top of the list.
  String? _firstVisibleDay() {
    final areaBox =
        _listAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null || !areaBox.attached) return null;
    final top = areaBox.localToGlobal(Offset.zero).dy + _headerHeight;
    for (final message in _messages) {
      final ctx = _messageKeys[message.localId]?.currentContext;
      final box = ctx?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (bottom > top + 8) return _dayLabel(message.createdAt);
    }
    return null;
  }

  /// Whether [day]'s divider is on screen, or any divider is where the
  /// floating pill would be: one date at a time.
  bool _dividerReplacesPill(String day) {
    final areaBox =
        _listAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null || !areaBox.attached) return false;
    final area = areaBox.localToGlobal(Offset.zero).dy;
    final pillTop = area + _headerHeight + 8;
    final pillBottom =
        pillTop + (_stickyPillKey.currentContext?.size?.height ?? 28);
    final areaBottom = area + areaBox.size.height - _composerHeight;
    for (final divider in _dayDividers.values) {
      final box = divider.key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      if (top + box.size.height <= pillTop || top >= areaBottom) continue;
      if (divider.label == day || top < pillBottom + 4) return true;
    }
    return false;
  }

  int get _unseenCount {
    final since = _awayFromBottomAt;
    if (since == null) return 0;
    return _messages.where((m) => !m.isMe && m.createdAt.isAfter(since)).length;
  }

  void _jumpToLatest() {
    if (_searchWindow) {
      if (_isSearchActive) _closeSearch();
      _revealing = false;
      _windowVersion++;
      _searchRevealSeq++;
      _searchWindow = false;
      _externalHit = null;
      _hasNewer = false;
      _hasOlder = false;
      _windowFloorSeq = null;
      _messages = [];
      _readCursorAtOpen = 0;
      _showJumpToLatest = false;
      unawaited(_loadMessages());
      return;
    }
    _awayFromBottomAt = null;
    _scrollToBottom();
  }
}
