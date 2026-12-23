part of '../chat_detail_screen.dart';

/// Search inside the chat, and scrolling to a result.
extension _Search on _ChatDetailScreenState {
  void _openSearch() {
    setState(() => _isSearchActive = true);
    _externalHit = null;
    _revealing = false;
    _searchRevealSeq++;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _closeSearch() {
    _isSearchActive = false;
    _searchController.clear();
    _search.change('');
    _messageFocusNode.unfocus();
    _searchFocusNode.unfocus();
  }

  void _onSearchChanged(String value) => _search.change(value);

  void _moveSearchResult(int delta) {
    final next = stepSearchMatchIndex(
      _search.index,
      delta,
      _search.hits.length,
    );
    if (next == null) return;
    _search.index = next;
    _resultsChanged();
  }

  Future<void> _revealHit(SearchTarget target, {bool external = false}) async {
    final request = ++_searchRevealSeq;
    bool current() => mounted && request == _searchRevealSeq;
    _revealing = true;
    _revealedId = target.hit.localId;
    try {
      final search = await _service.localSearch();
      final hit = await search.resolve(target);
      if (!current()) return;
      if (hit == null || hit.conversationId != _chat.id) {
        _unavailable(external);
        return;
      }
      _currentUserId = search.account;
      _search.bindAccount(search.account);
      _frameSubscription ??= _service.frames.listen(_onFrame);
      final loaded = _messages.any(
        (m) =>
            m.localId == hit.localId &&
            m.seqId == hit.seqId &&
            m.matchesQuery(target.query),
      );
      if (!loaded) {
        final page = await _service.searchWindow(
          _chat.id,
          hit.localId,
          account: search.account,
          before: _ChatDetailScreenState.pageSize ~/ 2,
          after: _ChatDetailScreenState.pageSize ~/ 2,
        );
        if (!current()) return;
        if (page == null ||
            !page.messages.any(
              (m) => m.localId == hit.localId && m.matchesQuery(target.query),
            ) ||
            await search.resolve(target) == null) {
          if (current()) _unavailable(external);
          return;
        }
        if (!current()) return;
        _windowVersion++;
        _searchWindow = true;
        _slowLocalReadTimer?.cancel();
        _messages = _prepareMessages(page.messages);
        _windowFloorSeq = _messages.firstOrNull?.seqId;
        _hasOlder = page.older;
        _hasNewer = page.newer;
        _showJumpToLatest = _hasNewer;
        _initialSyncRunning = false;
        _isLoading = false;
        _errorMessage = null;
      }
      setState(() => _externalHit = external ? target : null);
      _ensureCurrentSearchMatchVisible();
    } catch (_) {
      if (!mounted || !current()) return;
      _revealedId = null;
      setState(() {
        _isLoading = false;
        _errorMessage = context.l10n.couldNotLoadMessages;
      });
      _showSnackBar(context.l10n.couldNotLoadMessages);
    } finally {
      if (current()) _revealing = false;
    }
  }

  void _unavailable(bool external) {
    _revealedId = null;
    _showSnackBar(context.l10n.searchUnavailable);
    if (external) {
      setState(() {
        _externalHit = null;
        _isLoading = false;
        _errorMessage = context.l10n.searchUnavailable;
      });
    } else {
      _search.refresh();
    }
  }

  Future<void> _extendWindow(bool newer) async {
    if (_pagingWindow || _revealing || _messages.isEmpty) return;
    final version = _windowVersion;
    _pagingWindow = true;
    try {
      final edge = newer ? _messages.last : _messages.first;
      final page = await _service.searchWindow(
        _chat.id,
        edge.localId,
        account: _currentUserId,
        before: newer ? 0 : _ChatDetailScreenState.pageSize,
        after: newer ? _ChatDetailScreenState.pageSize : 0,
      );
      if (!mounted || version != _windowVersion || page == null) return;
      final more = page.messages
          .where((m) => m.localId != edge.localId)
          .toList();
      setState(() {
        _messages = _prepareMessages(_ChatDetailScreenState._mergeOlder(more, _messages));
        _windowFloorSeq = _messages.firstOrNull?.seqId;
        if (newer) {
          _hasNewer = page.newer;
        } else {
          _hasOlder = page.older;
        }
      });
    } catch (_) {
      if (mounted) _showSnackBar(context.l10n.couldNotLoadMessages);
    } finally {
      _pagingWindow = false;
    }
  }

  /// In a message taller than the screen the word found may still be out of
  /// sight: scrolls on to it.
  void _showMatchIn(String localId) {
    final item = _messageKeys[localId]?.currentContext;
    final list = context.findRenderObject();
    if (item == null || list is! RenderBox) return;
    final match = searchMatchRect(item);
    if (match == null || !_scrollController.hasClients) return;
    final screen = list.localToGlobal(Offset.zero) & list.size;
    final top = screen.top + _headerHeight + 8;
    final bottom = screen.bottom - _composerHeight - 8;
    if (match.top >= top && match.bottom <= bottom) return;
    final position = _scrollController.position;
    // The list is reversed: a larger offset moves the messages down.
    final target = position.pixels + top + (bottom - top) * .35 - match.top;
    unawaited(
      position.animateTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// "Read more": the message opens downwards, and the lines being read stay
  /// where they are. [growth] is null when the text opened by itself.
  void _expandMessage(ChatMessage message, double? growth) {
    final id = message.localId;
    if (!_expandedMessages.add(id) || growth == null) return;
    double? topOf() {
      final box = _messageKeys[id]?.currentContext?.findRenderObject();
      return box is RenderBox && box.attached && box.hasSize
          ? box.localToGlobal(Offset.zero).dy
          : null;
    }

    final before = topOf();
    setState(() {});
    if (before == null || !_scrollController.hasClients) return;
    // The list is reversed, so it would grow upwards: scroll by as much in
    // the same frame, then settle what the estimate missed.
    final position = _scrollController.position;
    position.jumpTo(position.pixels + growth);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final after = mounted ? topOf() : null;
      if (after == null || !_scrollController.hasClients) return;
      final missed = before - after;
      if (missed.abs() > .5) position.jumpTo(position.pixels + missed);
    });
  }

  void _ensureCurrentSearchMatchVisible() {
    final request = ++_searchRevealSeq;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _searchRevealSeq) return;

      final localId = _currentHighlightedLocalId;
      if (localId == null) return;

      final index = _messages.indexWhere((m) => m.localId == localId);
      if (index == -1) return;

      // The match may be far off-screen and not built yet.
      unawaited(
        revealListItem(
          controller: _scrollController,
          index: _messages.length - 1 - index,
          itemCount: _messages.length,
          contextOf: (i) => i < _messages.length
              ? _messageKeys[_messages[_messages.length - 1 - i].localId]
                    ?.currentContext
              : null,
          alignment: _messageRevealAlignment(.35),
          isCurrent: () => mounted && request == _searchRevealSeq,
        ).then((_) {
          if (mounted && request == _searchRevealSeq) _showMatchIn(localId);
        }),
      );
    });
  }
}
