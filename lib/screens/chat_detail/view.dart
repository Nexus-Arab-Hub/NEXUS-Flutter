part of '../chat_detail_screen.dart';

/// The parts of the screen: header, messages, day pills, empty chat.
extension _View on _ChatDetailScreenState {
  Widget _buildHeader(BuildContext context) => _selectedMessageIds.isEmpty
      ? _headerBar(context)
      : LayoutBuilder(
          builder: (context, box) =>
              _headerBar(context, narrow: box.maxWidth < 360),
        );

  Widget _headerBar(BuildContext context, {bool narrow = false}) {
    final p = NexusScope.of(context);
    final selecting = _selectedMessageIds.isNotEmpty;
    final actions = selecting
        ? _selectionActions(context, p, narrow: narrow)
        : [
            IconButton(
              tooltip: context.l10n.searchConversation,
              onPressed: _openSearch,
              icon: Icon(Icons.search_rounded, color: p.ink),
            ),
            // Tapping the name also opens it (platform habit); the icon makes
            // members, media and group settings visible to people who don't know.
            IconButton(
              key: const ValueKey('chat-info-button'),
              tooltip: context.l10n.conversationInfo,
              onPressed: _openConversationManagement,
              icon: Icon(Icons.info_outline_rounded, color: p.ink),
            ),
          ];
    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size.square(48),
    );
    // One flat bar: frames around each part took room from the name.
    return Material(
      type: MaterialType.transparency,
      child: IconButtonTheme(
        data: IconButtonThemeData(style: buttonStyle),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Row(
            children: [
              // In the desktop pane the list stays beside the chat: no Back.
              if (widget.onClose == null || selecting)
                IconButton(
                  tooltip: selecting
                      ? context.l10n.closeSelection
                      : context.l10n.back,
                  onPressed: selecting
                      ? _clearMessageSelection
                      : () => Navigator.maybePop(context),
                  icon: Icon(
                    selecting
                        ? Icons.close_rounded
                        : Icons.chevron_left_rounded,
                    size: selecting ? null : 28,
                    color: p.ink,
                  ),
                ),
              Expanded(
                child: selecting
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: _selectedCountLabel(context, p),
                      )
                    : _buildHeaderTitle(),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderTitle() {
    final p = NexusScope.of(context);
    final isGroup = _chat.isGroup;
    final memberCount = _chat.members.length;
    final hasMembersLine = isGroup && memberCount > 0;
    final streak = ChatStreakBadge(conversationId: _chat.id, compact: true);
    final name = _chat.name.isEmpty ? context.l10n.conversation : _chat.name;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(NexusRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        onTap: _openConversationManagement,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 6, 4),
          child: Row(
            children: [
              ConversationHeaderAvatar(
                isGroup: isGroup,
                photo: _headerPhoto,
                name: name,
                id: conversationToneKey(_chat),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: ChatStreakStore.version,
                  builder: (context, _, _) => LayoutBuilder(
                    builder: (context, box) {
                      // The name comes first: the streak is beside it only
                      // when both fit whole, else on the line below, and
                      // there only when it leaves that line's words whole.
                      final streakWidth = ChatStreakBadge.compactWidth(
                        context,
                        _chat.id,
                      );
                      bool roomBeside(String text, TextStyle style) =>
                          singleLineWidth(context, text, style) + streakWidth <=
                          box.maxWidth;
                      final streakBelow =
                          hasMembersLine || !roomBeside(name, NexusText.strong(p));
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: ContentText(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NexusText.strong(p),
                                ),
                              ),
                              if (!streakBelow) streak,
                            ],
                          ),
                          ListenableBuilder(
                            listenable: _headerStatus,
                            builder: (context, _) {
                              final (:text, :key, :style, :live) =
                                  _headerStatusLine(p, memberCount);
                              if (text == null) {
                                return streakBelow
                                    ? Row(children: [streak])
                                    : const SizedBox.shrink();
                              }
                              final line = Text(
                                text,
                                key: key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style,
                              );
                              return Row(
                                children: [
                                  Flexible(
                                    child: live
                                        ? Semantics(
                                            liveRegion: true,
                                            child: line,
                                          )
                                        : line,
                                  ),
                                  if (streakBelow && roomBeside(text, style))
                                    streak,
                                ],
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The line under the name: the connection, else who is typing, else how
  /// many members a group has.
  ({String? text, Key? key, TextStyle style, bool live}) _headerStatusLine(
    NexusPalette p,
    int memberCount,
  ) {
    final cap = NexusText.cap(p);
    final connection = _connectionLabel(_service.connectionState.value);
    if (connection != null) {
      return (
        text: connection,
        key: const ValueKey('chat-connection'),
        style: cap,
        live: true,
      );
    }
    final typing = _typingLabel(
      _service.typingTracker.typing.value[_chat.id] ?? const [],
    );
    if (typing != null) {
      return (
        text: typing,
        key: const ValueKey('chat-typing'),
        style: cap.copyWith(color: p.accent, fontWeight: FontWeight.w700),
        live: true,
      );
    }
    return (
      text: _chat.isGroup && memberCount > 0
          ? context.l10n.membersCount(memberCount)
          : null,
      key: null,
      style: cap,
      live: false,
    );
  }

  /// Why messages are waiting, under the chat's name; null when connected.
  String? _connectionLabel(ChatConnectionState state) => switch (state) {
    ChatConnectionState.connecting ||
    ChatConnectionState.reconnecting => context.l10n.chatConnecting,
    ChatConnectionState.offline => context.l10n.chatWaitingForNetwork,
    ChatConnectionState.connected ||
    ChatConnectionState.disconnected ||
    ChatConnectionState.authRequired => null,
  };

  /// "typing…" in a direct chat; who is typing in a group.
  String? _typingLabel(List<String> userIds) => typingText(
    context,
    isGroup: _chat.isGroup,
    names: [for (final id in userIds) _userName(id)],
  );

  /// Who is typing here, for the bubble at the bottom of the chat.
  List<Typer> _typers(List<String> userIds) => [
    for (final id in userIds)
      if (id != _currentUserId)
        Typer(id: id, name: _userName(id), photo: _senderPhotos[id]),
  ];

  Widget _buildMessagesArea() {
    final p = NexusScope.of(context);
    if (_isLoading) {
      // Reading the phone's own copy normally takes a few milliseconds:
      // the chat's layout (header, background, composer) is already up and
      // the message area stays empty; only a slow read shows the loader.
      return _slowLocalRead
          ? const NexusLoader()
          : const SizedBox.expand(key: ValueKey('chat-local-read'));
    }

    // Cached messages are never replaced by an error: it is shown only when
    // there is nothing else to show.
    if (_errorMessage != null && _messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: NexusErrorCard(
            title: context.l10n.couldNotLoadMessages,
            message: _errorMessage!,
            onRetry: widget.searchTarget == null
                ? _loadMessages
                : () => _revealHit(widget.searchTarget!, external: true),
          ),
        ),
      );
    }

    if (_messages.isEmpty) {
      return ListenableBuilder(
        listenable: Listenable.merge([_headerSize, _composerSize]),
        builder: (context, child) => Padding(
          padding: EdgeInsets.only(top: _headerHeight, bottom: _composerHeight),
          child: child,
        ),
        child: _buildEmptyConversation(p),
      );
    }

    final highlightedLocalId = _currentHighlightedLocalId;

    return Stack(
      key: _listAreaKey,
      children: [
        ValueListenableBuilder<int>(
          valueListenable: ChatThemeStore.selected,
          builder: (context, themeIndex, _) {
            final themeColors = chatBubbleThemeColors(themeIndex);
            // [index] is the position in [_messages] (oldest first).
            // Photos sent together show as one album (not while selecting:
            // then each can be picked on its own).
            final albumHead = <int, List<int>>{};
            final inAlbum = <int>{};
            if (_selectedMessageIds.isEmpty && highlightedLocalId == null) {
              for (final run in photoAlbumRuns(
                _messages,
                breakBefore: _unreadAnchorLocalId,
              )) {
                albumHead[run.last] = run;
                inAlbum.addAll(run);
              }
            }

            Widget messageAt(BuildContext context, int index) {
              final message = _messages[index];
              final albumRun = albumHead[index];
              if (albumRun == null && inAlbum.contains(index)) {
                // Drawn inside the album (its newest photo's row); keeps its
                // key so jumping to it still finds the album's place.
                return KeyedSubtree(
                  key: ValueKey(message.localId),
                  child: Container(
                    key: _messageKeys.putIfAbsent(
                      message.localId,
                      () => GlobalKey(),
                    ),
                  ),
                );
              }
              final albumMessages = albumRun == null
                  ? null
                  : [for (final i in albumRun) _messages[i]];
              if (albumMessages != null) {
                // Only the four on show are fetched; the rest open in the
                // viewer.
                for (final m in albumMessages.take(4)) {
                  final id = m.attachment?.assetId.trim() ?? '';
                  if (id.isNotEmpty) _requestInlineImage(m, id);
                }
              }

              // An album stands where its first photo is.
              final first = albumRun?.first ?? index;
              final previous = first > 0 ? _messages[first - 1] : null;
              final next = index + 1 < _messages.length
                  ? _messages[index + 1]
                  : null;
              final incomingGroup = _chat.isGroup && !message.isMe;
              final grouped =
                  previous != null && _joinsMessageRun(previous, message);
              final groupedWithNext =
                  incomingGroup &&
                  next != null &&
                  _joinsMessageRun(message, next);

              final key = _messageKeys.putIfAbsent(
                message.localId,
                () => GlobalKey(),
              );

              final assetId = message.attachment?.assetId.trim() ?? '';

              final inlineImageBytes = _inlineImageFor(message);
              _requestLocalMediaPreview(message);
              _requestAutoDownload(message);
              if (assetId.isNotEmpty &&
                  !message.isDeleted &&
                  message.kind != ChatMessageKind.deleted) {
                _requestInlineImage(message, assetId);
              }

              final isReplyJumpHighlighted =
                  message.seqId != null &&
                  message.seqId == _replyJumpHighlightedSeqId;

              // A day pill goes between two days. It is drawn at the end
              // of the earlier day's last message, decided by the message
              // after it (always loaded), so loading older history never
              // adds or removes a pill on a row already on screen. The
              // very first pill shows only once the start of the chat is
              // loaded.
              final showLeadingDay = first == 0 && !_hasOlder;
              final showTrailingDay =
                  next != null && !_sameDay(message.createdAt, next.createdAt);

              Widget bubble = Container(
                key: key,
                child: ConversationMessageBubble(
                  message: message,
                  album: albumMessages,
                  albumImageBytes: albumMessages == null
                      ? null
                      : [for (final m in albumMessages) _inlineImageFor(m)],
                  albumWaitsForTap: albumMessages == null
                      ? null
                      : [
                          for (final m in albumMessages)
                            _inlineImageOnTap.contains(
                              m.attachment?.assetId.trim() ?? '',
                            ),
                        ],
                  onOpenAlbumPhoto: _downloadAttachment,
                  selectionMode: _selectedMessageIds.isNotEmpty,
                  isSelected: _selectedMessageIds.contains(message.localId),
                  onSelect: () =>
                      _onSelectMessage(message, album: albumMessages),
                  onOpenMenu: () => _onMessageMenu(message),
                  isHighlighted:
                      highlightedLocalId == message.localId ||
                      isReplyJumpHighlighted,
                  // The applied (debounced) query, so highlights always
                  // agree with the result count.
                  searchQuery: _isSearchActive
                      ? _search.query
                      : _externalHit?.query ?? '',
                  isActiveSearchMatch: highlightedLocalId == message.localId,
                  isExpanded: _expandedMessages.contains(message.localId),
                  onExpand: (growth) => _expandMessage(message, growth),
                  // Double tap: ❤️ (again to remove), on text only, so a
                  // tap on media or a voice note is never held back.
                  onDoubleTap:
                      _selectedMessageIds.isEmpty &&
                          message.canReact &&
                          message.attachment == null
                      ? () => _reactWithHeart(message)
                      : null,
                  onReply: () => _startReply(message),
                  onInfo: () => _openMessageInfo(message),
                  onRetry: () => _retryMessage(message),
                  onDeleteUnsent: () => _deleteUnsentMessage(message),
                  onDeleteMessage: _canDeleteForEveryone(message)
                      ? _deleteMessage
                      : null,
                  onDeleteForMe: _deleteMessageForMe,
                  onReplyPreviewTap: _jumpToRepliedMessage,
                  onDownloadAttachment: () => _downloadAttachment(message),
                  onPlayVideo: () => _playVideo(message),
                  onMakeSticker: _makeStickerFrom,
                  onToggleFavouriteSticker: _toggleFavouriteSticker,
                  onSenderTap: _openSenderOptions,
                  startInset: 14,
                  onPlayVoice: _toggleVoicePlayback,
                  isPlayingVoice:
                      _playingVoiceMessageLocalId == message.localId &&
                      _isVoicePlaying,
                  isVoicePaused:
                      _playingVoiceMessageLocalId == message.localId &&
                      !_isVoicePlaying,
                  voicePositionNotifier:
                      _playingVoiceMessageLocalId == message.localId
                      ? _voicePositionNotifier
                      : null,
                  onSeekVoice: _playingVoiceMessageLocalId == message.localId
                      ? _seekVoice
                      : null,
                  photo: _senderPhotos[message.senderId],
                  readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
                  isGroup: _chat.isGroup,
                  showSenderHeader: !grouped,
                  showSenderAvatar: !groupedWithNext,
                  groupedWithPrevious: grouped,
                  groupedWithNext: groupedWithNext,
                  inlineImageBytes: inlineImageBytes,
                  inlineImageFailed: _inlineImageFailedAt.containsKey(assetId),
                  inlineImageWaitsForTap: _inlineImageOnTap.contains(assetId),
                  themeColors: themeColors,
                  voiceWaveform: _cachedVoiceWaveform(message),
                  videoThumbnail: _videoThumbnails[message.localId],
                  downloadProgress: _downloadProgress,
                  voiceSpeed: _voiceSpeed,
                  onVoiceSpeed: _playingVoiceMessageLocalId == message.localId
                      ? _cycleVoiceSpeed
                      : null,
                  currentUserId: _currentUserId,
                  onReactionsTap: _openReactions,
                ),
              );

              bubble = MessageEntrance(
                // An album already on screen does not come in again with
                // each photo added to it.
                play:
                    _entering.remove(message.localId) &&
                    (message.isMe || albumRun == null),
                duration: message.isMe
                    ? MessageEntrance.sent
                    : MessageEntrance.received,
                child: bubble,
              );

              final unreadDivider =
                  _unreadAnchorLocalId == message.localId && _unreadAtOpen > 0;
              if (!showLeadingDay && !showTrailingDay && !unreadDivider) {
                return KeyedSubtree(
                  key: ValueKey(message.localId),
                  child: bubble,
                );
              }
              Widget pill(DateTime day, {required bool leading}) {
                final at = (message.localId, leading);
                final divider = (
                  key: _dayDividers[at]?.key ?? GlobalKey(),
                  label: _dayLabel(day),
                );
                _dayDividers[at] = divider;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Center(
                    child: KeyedSubtree(
                      key: divider.key,
                      child: _dayPill(p, divider.label),
                    ),
                  ),
                );
              }

              // The bubble takes the start margin itself: it belongs to
              // the sender avatar's touch area.
              Widget inset(Widget child) => Padding(
                padding: const EdgeInsetsDirectional.only(start: 14),
                child: child,
              );

              return Column(
                key: ValueKey(message.localId),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showLeadingDay) inset(pill(message.createdAt, leading: true)),
                  if (unreadDivider)
                    inset(_unreadDividerBar(p, _unreadAtOpen)),
                  bubble,
                  if (showTrailingDay) inset(pill(next.createdAt, leading: false)),
                ],
              );
            }

            return CustomScrollView(
              controller: _scrollController,
              reverse: true,
              slivers: [
                // Under the newest message (the list is upside down): the
                // typing bubble, as in WhatsApp.
                ValueListenableBuilder<double>(
                  valueListenable: _composerSize,
                  builder: (context, composer, sliver) => SliverPadding(
                    padding: EdgeInsets.fromLTRB(14, 0, 14, composer + 6),
                    sliver: sliver,
                  ),
                  child: SliverToBoxAdapter(
                    child: ValueListenableBuilder<Map<String, List<String>>>(
                      valueListenable: _service.typingTracker.typing,
                      builder: (context, typing, _) {
                        final typers = _isSearchActive
                            ? const <Typer>[]
                            : _typers(typing[_chat.id] ?? const []);
                        return AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.bottomCenter,
                          child: typers.isEmpty
                              ? const SizedBox(width: double.infinity)
                              : Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: ChatTypingBubble(
                                    typers: typers,
                                    isGroup: _chat.isGroup,
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsetsDirectional.only(end: _ChatDetailScreenState._listEnd),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) =>
                          messageAt(context, _messages.length - 1 - i),
                      childCount: _messages.length,
                      findChildIndexCallback: (key) {
                        final index = _messages.indexWhere(
                          (m) => ValueKey(m.localId) == key,
                        );
                        return index < 0 ? null : _messages.length - 1 - index;
                      },
                    ),
                  ),
                ),
                if (_loadingOlder)
                  const SliverToBoxAdapter(
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _headerSize,
                    builder: (context, header, _) =>
                        SizedBox(height: header + 6),
                  ),
                ),
              ],
            );
          },
        ),
        // floating day pill while scrolling
        ListenableBuilder(
          listenable: Listenable.merge([_headerSize, _sticky]),
          builder: (context, _) => Positioned(
            top: _headerHeight + 8,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 120),
                opacity: _stickyVisible && _stickyDay != null ? 1 : 0,
                child: Center(
                  key: const ValueKey('floating-day'),
                  child: KeyedSubtree(
                    key: _stickyPillKey,
                    child: _dayPill(p, _stickyDay ?? '', glass: true),
                  ),
                ),
              ),
            ),
          ),
        ),
        // jump to the newest message
        ListenableBuilder(
          listenable: Listenable.merge([_composerSize, _jumpShown]),
          builder: (context, _) => Positioned(
            // The 44 circle sits in the middle of its 48 touch area.
            right: 12,
            bottom: _composerHeight + 10,
            child: AnimatedScale(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              scale: _showJumpToLatest ? 1 : 0,
              child: _jumpButton(p, _unseenCount),
            ),
          ),
        ),
      ],
    );
  }

  /// WhatsApp's "N unread messages" band above the first unread message.
  Widget _unreadDividerBar(NexusPalette p, int count) => Padding(
    key: const ValueKey('chat-unread-divider'),
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      color: p.glassTop.withValues(alpha: .85),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: p.glassTop,
            borderRadius: BorderRadius.circular(NexusRadius.full),
            border: Border.all(color: p.glassBorder),
          ),
          child: Text(
            context.l10n.unreadMessagesDivider(count),
            style: NexusText.small(
              p,
            ).copyWith(color: p.accent, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ),
  );

  Widget _dayPill(NexusPalette p, String label, {bool glass = false}) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text(
        label,
        style: NexusText.cap(p).copyWith(fontWeight: FontWeight.w700),
      ),
    );
    if (glass) {
      return GlassSurface(
        radius: 999,
        padding: EdgeInsets.zero,
        blurSigma: 16,
        child: child,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.isDark
            ? Colors.white.withValues(alpha: .08)
            : Colors.white.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(NexusRadius.full),
      ),
      child: child,
    );
  }

  String _dayLabel(DateTime when) => formatChatDay(when, context.l10n);

  bool _joinsMessageRun(ChatMessage older, ChatMessage newer) {
    if (older.senderId.trim().isEmpty ||
        older.senderId != newer.senderId ||
        older.isMe != newer.isMe ||
        older.isDeleted ||
        newer.isDeleted ||
        older.kind == ChatMessageKind.deleted ||
        newer.kind == ChatMessageKind.deleted) {
      return false;
    }
    final gap = newer.createdAt.difference(older.createdAt);
    return !gap.isNegative &&
        gap <= const Duration(minutes: 5) &&
        _sameDay(older.createdAt, newer.createdAt);
  }

  bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal();
    final y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  Widget _jumpButton(NexusPalette p, int unseen) {
    return Tooltip(
      message: context.l10n.jumpToLatest,
      child: PressScale(
        pressedScale: .9,
        child: GestureDetector(
          key: const ValueKey('jump-to-latest'),
          behavior: HitTestBehavior.opaque,
          onTap: _jumpToLatest,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: GlassSurface(
                  radius: 999,
                  padding: EdgeInsets.zero,
                  blurSigma: 16,
                  child: SizedBox.expand(
                    child: Center(
                      child: Icon(
                        Icons.keyboard_double_arrow_down_rounded,
                        color: p.ink,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
              if (unseen > 0)
                Positioned(
                  top: -6,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(NexusRadius.full),
                      gradient: LinearGradient(
                        colors: [p.primaryTop, p.primary],
                      ),
                      border: Border.all(
                        color: p.isDark
                            ? ChatColors.canvas(p)
                            : Colors.white,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      unseen > 99 ? '99+' : '$unseen',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  /// First-message screen: a playful illustration and quick starters that
  /// fill the composer (nothing is sent until the user taps send).
  Widget _buildEmptyConversation(NexusPalette p) {
    final starters = [
      context.l10n.starterHi,
      context.l10n.starterNotes,
      context.l10n.starterDeadline,
      context.l10n.starterDone,
    ];
    final name = _chat.name.trim();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RiseIn(
              child: SizedBox(
                width: 132,
                height: 132,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Floating(
                      child: Container(
                        width: 112,
                        height: 112,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [p.primaryTop, p.primary, p.primaryBottom],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: p.primary.withValues(alpha: .35),
                              blurRadius: 30,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.forum_rounded,
                          color: Colors.white,
                          size: 46,
                        ),
                      ),
                    ),
                    const Positioned(
                      top: 6,
                      right: 10,
                      child: Text('✨', style: TextStyle(fontSize: 22)),
                    ),
                    const Positioned(
                      bottom: 8,
                      left: 6,
                      child: Text('💬', style: TextStyle(fontSize: 22)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              name.isEmpty
                  ? context.l10n.startTheConversation
                  : context.l10n.sayHiTo('\u2068$name\u2069'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              // Nothing on this phone yet: until the first sync answers we
              // don't know that the chat is empty, so it says so truthfully.
              _initialSyncRunning
                  ? context.l10n.checkingForMessages
                  : context.l10n.noMessagesYetPickAStarter,
              key: const ValueKey('chat-empty-subtitle'),
              textAlign: TextAlign.center,
              style: NexusText.small(p),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < starters.length; i++)
                  RiseIn(
                    delay: Duration(milliseconds: 120 + i * 60),
                    offsetY: 8,
                    child: PressScale(
                      pressedScale: .92,
                      child: GestureDetector(
                        onTap: () {
                          _messageController.text = starters[i];
                          _messageController.selection =
                              TextSelection.collapsed(
                                offset: starters[i].length,
                              );
                          _messageFocusNode.requestFocus();
                        },
                        child: GlassSurface(
                          radius: 999,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          blurSigma: 12,
                          child: Text(
                            starters[i],
                            style: NexusText.strong(p).copyWith(fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
