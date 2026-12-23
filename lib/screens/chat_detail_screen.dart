import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../utils/date_formatting.dart';
import '../utils/local_uuid.dart';
import '../utils/user_messages.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/message_row.dart';
import '../models/chat_models.dart';
import '../models/download_progress.dart';
import '../local_storage/daos/message_search.dart';
import '../services/message_search_controller.dart';
import '../navigation/chat_route.dart';
import '../navigation/direct_chat_navigation.dart';
import '../models/voice_waveform.dart';
import '../services/attachment_outbox.dart';
import '../services/chat_connection_manager.dart';
import '../services/chat_draft_store.dart';
import '../services/chat_service.dart';
import '../services/chat_media_memory.dart';
import '../services/chat_media_preview.dart';
import '../services/sticker_store.dart';
import '../services/notification_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../services/voice_draft_store.dart';
import '../services/phone_call_state.dart';
import '../services/workspace_service.dart';
import '../services/media_auto_download.dart';
import '../utils/bounded_concurrency.dart';
import '../widgets/chat_theme.dart';
import '../widgets/chat_search_navigation.dart';
import '../widgets/conversation_attachment_preview.dart';
import '../widgets/conversation_avatar.dart';
import '../widgets/conversation_composer.dart';
import '../widgets/conversation_message_bubble.dart';
import '../widgets/conversation_search_bar.dart';
import '../widgets/message_entrance.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../widgets/sticker_picker_sheet.dart';
import 'chat_image_editor.dart';
import 'chat_media_viewer.dart';
import 'message_info_screen.dart';
import 'sticker_creator_screen.dart';
import 'conversation_management.dart';
import '../l10n/l10n.dart';
import 'package:image_picker/image_picker.dart';
import '../widgets/chat_reactions.dart';
import 'forward_picker_screen.dart';
import '../utils/text_direction.dart';
import '../utils/attachment_picker.dart' show maxPickedAtOnce;
import 'chat_photo_review_screen.dart';
import '../widgets/typing_indicator.dart';

class ChatDetailScreen extends StatefulWidget {
  final ChatConversation chat;
  final SearchTarget? searchTarget;
  final int searchRequest;

  /// Chat service to use; defaults to [ChatService.shared] (tests pass one).
  final ChatService? service;

  const ChatDetailScreen({
    super.key,
    required this.chat,
    this.service,
    this.onClose,
    this.searchTarget,
    this.searchRequest = 0,
    this.startSearch = false,
  });

  /// Opens with the in-chat search ready to type in.
  final bool startSearch;

  /// Set when the conversation is shown beside the Chats list (desktop):
  /// it has no Back button, and leaving it (e.g. the chat was deleted)
  /// calls this instead of popping the route.
  final VoidCallback? onClose;

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen>
    with WidgetsBindingObserver {
  late final ChatService _service = widget.service ?? ChatService.shared;

  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  final FocusNode _messageFocusNode = FocusNode();
  final FocusNode _searchFocusNode = FocusNode();

  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _messageKeys = {};

  final AudioRecorder _audioRecorder = AudioRecorder();
  final _recordingLevels = ValueNotifier<List<double>>(const []);
  VoiceWaveformCapture? _recordingWaveform;
  StreamSubscription<Amplitude>? _recordingAmplitude;
  StreamSubscription<RecordState>? _recordingState;

  bool _finishingRecording = false;

  /// The recording was paused by a call or by leaving, not by its button.
  bool _pausedByItself = false;
  bool _sendingVoice = false;

  /// This conversation was deleted: a running recording is not kept.
  bool _chatDeleted = false;
  final AudioPlayer _audioPlayer = AudioPlayer();

  StreamSubscription<void>? _playerCompleteSubscription;
  StreamSubscription<Map<String, dynamic>>? _frameSubscription;

  /// Someone's profile photo changed (or was removed): refresh their avatar.
  StreamSubscription<String>? _avatarChangeSubscription;
  Timer? _recordingTimer;
  Timer? _replyJumpHighlightTimer;
  Timer? _retryEligibilityTimer;
  bool _isOpeningManagement = false;

  /// The loaded part of the history (oldest first): the newest page plus any
  /// older pages loaded since. Messages below [_windowFloorSeq] stay in
  /// SQLite until the user scrolls up, searches or jumps to a reply there.
  List<ChatMessage> _messages = [];
  late ChatConversation _chat;
  final Set<String> _selectedMessageIds = {};

  /// Messages per page of history.
  static const int pageSize = 50;

  /// Lowest seq_id loaded; null until the first page is known.
  int? _windowFloorSeq;

  /// Whether SQLite holds sequenced messages below [_windowFloorSeq].
  bool _hasOlder = false;
  bool _loadingOlder = false;
  Future<void>? _olderInFlight;

  /// Whether a server sync has completed since the screen opened (pages
  /// loaded after it may resolve attachment metadata over the network, as
  /// the full list did before paging).
  bool _syncedOnce = false;

  /// Day of the newest message the chat streak was last worked out for.
  DateTime? _streakDay;

  String _currentUserId = '';
  final String _currentUsername = '';
  String _currentDisplayName = '';

  Uint8List? _headerPhoto;
  final Map<String, Uint8List> _senderPhotos = {};

  /// Inline image bytes keyed by either asset_id or local_id.
  ///
  /// asset_id is used for persisted/reopened messages.
  /// local_id is used only while an outgoing image is uploading before the
  /// backend returns the asset_id.
  final Map<String, Uint8List> _inlineImageBytes = {};

  /// Asset ids whose inline image is being read or downloaded right now:
  /// one load per image, however often its row is rebuilt.
  final Set<String> _inlineImageLoading = {};

  /// Inline images loaded by asset id, least recently shown first. Beyond
  /// [_maxInlineImagesInMemory] the oldest bytes are dropped; the row reads
  /// them back from the disk cache if it is scrolled into view again.
  final LinkedHashSet<String> _inlineImageOrder = LinkedHashSet();
  static const int _maxInlineImagesInMemory = 40;

  /// When an inline image last failed to load (offline, not permitted,
  /// missing). Rebuilds retry it only after [_inlineImageRetryAfter].
  final Map<String, DateTime> _inlineImageFailedAt = {};
  static const Duration _inlineImageRetryAfter = Duration(seconds: 30);

  /// Asset IDs currently being downloaded by [_preloadVoiceAttachments]
  /// to guard against duplicate concurrent downloads.
  final Set<String> _preloadingVoiceAssetIds = {};
  final Map<String, Uint8List> _videoThumbnails = {};
  final Set<String> _requestedMediaPreviews = {};
  final Set<String> _decodingMediaPreviews = {};

  bool _isLoading = true;
  String? _errorMessage;

  bool _isSearchActive = false;

  late final MessageSearchController _search;
  SearchTarget? _externalHit;
  String? _revealedId;
  bool _hasNewer = false;
  bool _pagingWindow = false;
  bool _revealing = false;
  int _windowVersion = 0;
  bool _searchWindow = false;

  /// Bumped per search navigation; an older scroll-to-match stops early.
  int _searchRevealSeq = 0;

  ChatReplyPreview? _replyingTo;

  /// The sent message whose text is being changed in the composer.
  ChatMessage? _editing;

  /// What was in the composer before [_editing] took it over.
  String _draftBeforeEdit = '';
  bool _savingEdit = false;

  /// seq_ids hidden with "Delete for me". The database queries already
  /// exclude them; this set additionally guards LIVE frames (a pushed or
  /// re-delivered copy must not reappear while the screen is open).
  Set<int> _locallyDeletedSeqIds = {};

  bool _isRecording = false;
  bool _startingRecording = false;
  Duration _recordingDuration = Duration.zero;

  /// Exact recording time (the on-screen counter only ticks whole seconds).
  final Stopwatch _recordingClock = Stopwatch();
  String? _recordingPath;

  String? _playingVoiceMessageLocalId;
  bool _isVoicePlaying = false;
  /// What plays now, for the message info page: it shows a voice note above
  /// this screen, so this screen's own rebuilds don't reach it.
  final ValueNotifier<(String?, bool, double)> _voiceState = ValueNotifier((
    null,
    false,
    1.0,
  ));

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _voiceState.value = (
      _playingVoiceMessageLocalId,
      _isVoicePlaying,
      _voiceSpeed,
    );
  }

  final ValueNotifier<Duration> _voicePositionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  StreamSubscription<Duration>? _playerPositionSubscription;
  int? _replyJumpHighlightedSeqId;

  /// Long messages opened with "Read more", by local id.
  final Set<String> _expandedMessages = {};

  int _localMessageCounter = 0;

  // ---- UI-only state (no effect on messaging logic) ----
  /// Voice note playback speed: 1x → 1.5x → 2x.
  double _voiceSpeed = 1.0;

  /// Shown when the list is scrolled away from the newest message.
  bool _showJumpToLatest = false;

  /// When the user scrolled away from the bottom; messages from others
  /// newer than this are counted on the jump button.
  DateTime? _awayFromBottomAt;

  /// Floating day pill ("Today", "Yesterday"…) while scrolling.
  String? _stickyDay;
  bool _stickyVisible = false;
  bool _stickyCheckPending = false;
  Timer? _stickyTimer;
  final GlobalKey _listAreaKey = GlobalKey();
  final GlobalKey _stickyPillKey = GlobalKey();

  /// The day dividers between the messages, by their row and side.
  final Map<(String, bool), ({GlobalKey key, String label})> _dayDividers = {};

  @override
  void didUpdateWidget(covariant ChatDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.searchTarget;
    if (target != null &&
        (target != oldWidget.searchTarget ||
            widget.searchRequest != oldWidget.searchRequest)) {
      if (_isSearchActive) _closeSearch();
      unawaited(_revealHit(target, external: true));
    } else if (widget.startSearch &&
        widget.searchRequest != oldWidget.searchRequest) {
      _openSearch();
    }
    if (oldWidget.chat.id != widget.chat.id) _selectedMessageIds.clear();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    MediaAutoDownload.settings.addListener(_autoDownloadRulesChanged);
    MediaAutoDownload.network.addListener(_autoDownloadRulesChanged);
    unawaited(ChatThemeStore.ensureLoaded());
    // Lets a sticker's long-press menu say "Add" or "Remove" right away.
    unawaited(StickerStore.instance.warmUp());

    _chat = widget.chat;
    _search = MessageSearchController(
      _service,
      chat: _chat.id,
      account: widget.searchTarget?.hit.account,
    )..addListener(_resultsChanged);
    _messageController.addListener(_onComposerTextChanged);
    unawaited(_restoreDraft());
    VoiceDraftStore.drafts.addListener(_voiceDraftChanged);
    ActiveConversationTracker.instance.pushConversation(_chat.id);
    unawaited(NotificationService.instance.cancelNotification(_chat.id));

    unawaited(_configureAudioPlayback());

    PrivacySettingsStore.notifier.addListener(_onPrivacyChanged);

    _avatarChangeSubscription = UserAvatarCache.instance.changes.listen(
      _onAvatarChanged,
    );

    _playerCompleteSubscription = _audioPlayer.onPlayerComplete.listen((_) {
      final finished = _playingVoiceMessageLocalId;
      _voicePositionNotifier.value = Duration.zero;
      if (!mounted) return;
      setState(() {
        _playingVoiceMessageLocalId = null;
        _isVoicePlaying = false;
      });
      // A voice note right after it plays next (WhatsApp does the same).
      final next = finished == null
          ? null
          : nextVoiceNoteAfter(_messages, finished);
      if (next != null) unawaited(_toggleVoicePlayback(next));
    });

    _playerPositionSubscription = _audioPlayer.onPositionChanged.listen((pos) {
      if (_playingVoiceMessageLocalId != null) {
        _voicePositionNotifier.value = pos;
      }
    });

    final target = widget.searchTarget;
    if (target == null) {
      _loadMessages();
    } else {
      _frameSubscription = _service.frames.listen(_onFrame);
      unawaited(_revealHit(target, external: true));
    }
    if (widget.startSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openSearch();
      });
    }
  }

  void _onPrivacyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleReadAck(); // what arrived meanwhile is seen now
      _rescheduleRetryTimer();
      if (mounted) setState(() {});
    } else {
      _saveDraft(); // the app may be closed from here
      // Not for "inactive" (the notification shade over the chat). Android
      // silences the microphone of an app that is not on screen.
      if (state != AppLifecycleState.inactive) _pauseForLeaving();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // False under another screen (a photo, a menu) or on a hidden tab.
    _screenOnTop =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (_screenOnTop) {
      _scheduleReadAck();
    } else {
      _pauseForLeaving();
    }
  }

  void _rescheduleRetryTimer() {
    _retryEligibilityTimer?.cancel();
    _retryEligibilityTimer = null;

    if (!mounted) return;

    final now = DateTime.now();
    Duration? shortestDelay;

    for (final message in _messages) {
      if (message.isMe &&
          message.seqId == null &&
          (message.status == ChatMessageStatus.pending ||
              message.status == ChatMessageStatus.failed)) {
        final remaining = message.remainingRetryDelay(now: now);
        if (remaining > Duration.zero) {
          if (shortestDelay == null || remaining < shortestDelay) {
            shortestDelay = remaining;
          }
        }
      }
    }

    if (shortestDelay != null) {
      final waitDuration = shortestDelay + const Duration(milliseconds: 100);
      _retryEligibilityTimer = Timer(waitDuration, () {
        if (!mounted) return;
        setState(() {});
        _rescheduleRetryTimer();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaAutoDownload.settings.removeListener(_autoDownloadRulesChanged);
    MediaAutoDownload.network.removeListener(_autoDownloadRulesChanged);
    _downloadProgress.dispose();
    _retryEligibilityTimer?.cancel();
    _retryEligibilityTimer = null;
    PrivacySettingsStore.notifier.removeListener(_onPrivacyChanged);
    _messageController.removeListener(_onComposerTextChanged);
    _saveDraft();
    _readAckTimer?.cancel();
    _service.stopTyping(_chat.id);
    _messageController.dispose();
    _searchController.dispose();
    _messageFocusNode.dispose();
    _searchFocusNode.dispose();
    _scrollController.removeListener(_onScroll);
    _stickyTimer?.cancel();
    _slowLocalReadTimer?.cancel();
    _scrollController.dispose();
    _avatarChangeSubscription?.cancel();

    unawaited(_recordingAmplitude?.cancel());
    unawaited(_recordingState?.cancel());
    _recordingLevels.dispose();
    _recordingTimer?.cancel();
    _replyJumpHighlightTimer?.cancel();
    _search.dispose();
    _playerCompleteSubscription?.cancel();
    _playerPositionSubscription?.cancel();
    _voicePositionNotifier.dispose();
    _voiceState.dispose();
    _frameSubscription?.cancel();

    VoiceDraftStore.drafts.removeListener(_voiceDraftChanged);
    // The recorder runs these in order, the last one after the file is done.
    if (_isRecording && !_finishingRecording) {
      if (_chatDeleted) {
        unawaited(_audioRecorder.cancel().catchError((Object _) {}));
      } else {
        // Found in the chat when it is opened again.
        unawaited(_keepRecording().catchError((Object _) => false));
      }
    }
    ActiveConversationTracker.instance.popConversation(_chat.id);
    _audioRecorder.dispose();
    _audioPlayer.dispose();

    super.dispose();
  }

  Future<void> _configureAudioPlayback() async {
    try {
      await _audioPlayer.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            audioMode: AndroidAudioMode.normal,
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
      await _audioPlayer.setVolume(1.0);
      debugPrint(
        'CHAT_DIAG: audio playback configured with AudioContextAndroid (media/speaker)',
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: audio playback configuration failed: $e');
    }
  }

  /// While true, the phone's own copy of this chat is still being read
  /// ([_isLoading]); the chat's layout shows with an empty message area.
  /// Only if that read takes unusually long does a small loader appear.
  bool _slowLocalRead = false;
  Timer? _slowLocalReadTimer;

  /// The first server sync since the screen opened hasn't finished: an
  /// empty chat says it is still checking instead of "No messages yet".
  bool _initialSyncRunning = true;

  /// My read cursor when the chat was opened, before this visit marks
  /// anything read: messages from others after it are the unread ones.
  int? _readCursorAtOpen;

  /// The first unread message when the chat opened (the chat opens there,
  /// under an "N unread messages" divider, as on WhatsApp).
  String? _unreadAnchorLocalId;
  int _unreadAtOpen = 0;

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

  Future<void> _loadMessages() async {
    if (_searchWindow || _revealing) {
      _search.refresh();
      return;
    }
    final version = _windowVersion;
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
      _currentUserId = await _service.getCurrentUserId() ?? '';

      // Before anything below marks the chat read.
      try {
        _readCursorAtOpen ??= await _service.ownReadCursor(widget.chat.id);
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
      if (_messages.isEmpty) {
        final page = await _service.loadCachedMessagesPage(
          widget.chat.id,
          limit: pageSize,
        );
        if (version != _windowVersion || !mounted) return;
        initialCached = page.messages;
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
        if (hydratedCached.isNotEmpty) {
          _messages = _prepareMessages(hydratedCached);
        }
        _isLoading = false;
        _slowLocalRead = false;
      });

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
        limit: loadedFloor == null ? pageSize : null,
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
          _mergeOlder(_olderThan(_messages, floor), hydratedMessages),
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
    final sorted = List<ChatMessage>.from(visible)..sort(_compareMessages);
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

  void _preserveReadingPosition(List<ChatMessage> next) {
    if ((_isNearBottom && !_hasNewer) ||
        _messages.isEmpty ||
        next.isEmpty ||
        next.last.localId == _messages.last.localId) {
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

  // ---------------------------------------------------------------------------
  // History paging
  // ---------------------------------------------------------------------------

  static List<ChatMessage> _olderThan(List<ChatMessage> messages, int? floor) {
    if (floor == null) return const [];
    return [
      for (final m in messages)
        if (m.seqId != null && m.seqId! < floor) m,
    ];
  }

  /// [older] followed by [rest], minus any of [older] already in [rest].
  static List<ChatMessage> _mergeOlder(
    List<ChatMessage> older,
    List<ChatMessage> rest,
  ) {
    if (older.isEmpty) return rest;
    final ids = {for (final m in rest) m.localId};
    final seqs = {
      for (final m in rest)
        if (m.seqId != null) m.seqId!,
    };
    return [
      for (final m in older)
        if (!ids.contains(m.localId) &&
            (m.seqId == null || !seqs.contains(m.seqId)))
          m,
      ...rest,
    ];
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
    if (!_hasOlder || floor == null || !mounted) return;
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
          limit: fromSeqId != null ? null : pageSize,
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
        _messages = _prepareMessages(_mergeOlder(hydrated, _messages));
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

  static int _compareMessages(ChatMessage a, ChatMessage b) {
    final aSeq = a.seqId;
    final bSeq = b.seqId;

    // 1. Both have seq_id: seq_id ASC
    if (aSeq != null && bSeq != null) {
      return aSeq.compareTo(bSeq);
    }

    // 2. One has seq_id: sequenced message before unsequenced pending message
    if (aSeq != null && bSeq == null) {
      return -1;
    }
    if (aSeq == null && bSeq != null) {
      return 1;
    }

    // 3. Neither has seq_id: createdAt only as a local fallback
    final timeComparison = a.createdAt.compareTo(b.createdAt);
    if (timeComparison != 0) {
      return timeComparison;
    }

    // 4. If createdAt ties: localId deterministic tie-breaker
    return a.localId.compareTo(b.localId);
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

  /// Direct chats: name comes from Users GET /api/v1/users/{id}
  /// (display_name / username), not from the conversation title.
  Future<void> _resolveHeaderName() async {
    if (_chat.type != ChatType.direct) return;

    String? otherUserId;

    for (final member in _chat.members) {
      if (member.userId.isNotEmpty && member.userId != _currentUserId) {
        otherUserId = member.userId;
        break;
      }
    }

    if (otherUserId == null || otherUserId.isEmpty) return;

    final info = await _service.getUserPublicInfo(otherUserId);
    final name = (info.name ?? '').trim();

    if (name.isEmpty) return;
    if (!mounted) return;

    setState(() {
      _chat = _chat.copyWith(name: name);
    });
  }

  /// Direct: other person's photo via Users GET + avatar download URL.
  /// Group: no single partner photo. Fallback is default icon.
  /// My display name (used on messages I send) and my photo. Runs in the
  /// background; until it finishes my own messages show without them.
  Future<void> _loadCurrentUserProfile() async {
    final userId = _currentUserId;
    if (userId.isEmpty) return;

    try {
      final info = await _service.getUserPublicInfo(userId);
      if (!mounted || _currentUserId != userId) return;
      _currentDisplayName = info.name ?? '';
    } catch (e) {
      debugPrint('CHAT_DIAG: own profile name unavailable: $e');
    }

    final photo = await _service.fetchUserAvatarBytes(userId);
    if (!mounted || photo == null || photo.isEmpty) return;
    setState(() => _senderPhotos[userId] = photo);
  }

  Future<void> _onAvatarChanged(String userId) async {
    if (!mounted) return;
    final shownAsSender = _senderPhotos.containsKey(userId);
    final isHeaderPeer =
        _chat.type == ChatType.direct &&
        _chat.members.any(
          (m) => m.userId == userId && userId != _currentUserId,
        );
    if (!shownAsSender && !isHeaderPeer) return;

    final photo = await _service.fetchUserAvatarBytes(userId);
    if (!mounted) return;
    setState(() {
      // A removed photo falls back to the default avatar.
      if (photo == null || photo.isEmpty) {
        _senderPhotos.remove(userId);
      } else {
        _senderPhotos[userId] = photo;
      }
      if (isHeaderPeer) {
        _headerPhoto = (photo == null || photo.isEmpty) ? null : photo;
      }
    });
  }

  Future<void> _loadHeaderPhoto() async {
    String? userId;

    if (_chat.type == ChatType.direct) {
      for (final member in _chat.members) {
        if (member.userId.isNotEmpty && member.userId != _currentUserId) {
          userId = member.userId;
          break;
        }
      }
    }

    if (userId == null || userId.isEmpty) {
      if (mounted) setState(() => _headerPhoto = null);
      return;
    }

    // Already in memory (e.g. shown in the chat list): no placeholder flash.
    final inMemory = UserAvatarCache.instance.cachedPhotoFor(userId);
    if (inMemory != null && mounted) setState(() => _headerPhoto = inMemory);

    final bytes = await _service.fetchUserAvatarBytes(userId);

    if (!mounted) return;

    setState(() {
      _headerPhoto = (bytes == null || bytes.isEmpty) ? null : bytes;
    });
  }

  Future<void> _loadSenderPhotos(List<ChatMessage> messages) async {
    final ids = <String>{
      if (_currentUserId.isNotEmpty &&
          !_senderPhotos.containsKey(_currentUserId))
        _currentUserId,
    };

    for (final message in messages) {
      final id = message.senderId.trim();
      if (id.isEmpty || _senderPhotos.containsKey(id)) continue;
      ids.add(id);
    }

    // All at once: the shared cache serves known photos without the
    // network and shares concurrent requests.
    await Future.wait(
      ids.map((userId) async {
        final bytes = await _service.fetchUserAvatarBytes(userId);

        if (!mounted || bytes == null || bytes.isEmpty) return;

        setState(() => _senderPhotos[userId] = bytes);
      }),
    );
  }

  Future<List<ChatMessage>> _hydrateMessageAttachments(
    List<ChatMessage> messages, {
    required bool resolveMissingMetadata,
  }) async {
    // Order is kept. With network resolution, at most 4 lookups run at once
    // (one by one made a window of photos wait for each round trip in
    // turn); without it, every step is a local read.
    if (!resolveMissingMetadata || !messages.any((m) => m.attachment != null)) {
      final result = <ChatMessage>[];
      for (final message in messages) {
        result.add(
          await _hydrateMessageAttachment(
            message,
            resolveMissingMetadata: resolveMissingMetadata,
          ),
        );
      }
      return result;
    }
    return mapWithConcurrency(
      messages,
      (ChatMessage message) =>
          _hydrateMessageAttachment(message, resolveMissingMetadata: true),
    );
  }

  Future<ChatMessage> _hydrateMessageAttachment(
    ChatMessage message, {
    required bool resolveMissingMetadata,
  }) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return message.copyWith(
        kind: ChatMessageKind.deleted,
        isDeleted: true,
        text: '',
      );
    }

    final originalAttachment = message.attachment;
    if (originalAttachment == null) return message;

    var attachment = originalAttachment;
    final assetId = attachment.assetId.trim();

    if (assetId.isEmpty || assetId.startsWith('local_file:')) {
      return message.copyWith(
        kind: _resolvedKindForAttachment(message, attachment),
        attachment: attachment,
      );
    }

    final textFallback = (message.text ?? '').trim();
    if ((attachment.fileName.trim().isEmpty ||
            attachment.fileName.trim() == assetId) &&
        textFallback.isNotEmpty &&
        looksLikeFileName(textFallback)) {
      attachment = attachment.copyWith(fileName: textFallback);
    }

    AssetCacheRow? cached;
    try {
      cached = await _service.assetCacheDao.getAssetCache(assetId);
      if (cached != null) {
        attachment = _mergeCachedAssetMetadata(attachment, cached);
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: attachment cache read failed: $e');
    }

    final stillMissingMetadata =
        attachment.mimeType.trim().isEmpty ||
        attachment.fileName.trim().isEmpty ||
        attachment.fileName.trim() == assetId ||
        attachment.sizeBytes <= 0;

    final metadataSeqId = message.seqId;

    if (stillMissingMetadata &&
        resolveMissingMetadata &&
        metadataSeqId != null) {
      try {
        final info = await _service.downloadConversationAsset(
          conversationId: message.conversationId,
          assetId: assetId,
          seqId: metadataSeqId,
        );

        final resolvedName = info.fileName.trim().isNotEmpty
            ? info.fileName.trim()
            : attachment.fileName;
        final resolvedMime = info.fileType.trim().isNotEmpty
            ? info.fileType.trim()
            : attachment.mimeType;
        final resolvedSize = info.sizeBytes > 0
            ? info.sizeBytes
            : attachment.sizeBytes;

        attachment = attachment.copyWith(
          fileName: resolvedName,
          mimeType: resolvedMime,
          sizeBytes: resolvedSize,
        );

        await _cacheAttachmentMetadata(attachment);
      } catch (e) {
        debugPrint('CHAT_DIAG: attachment metadata resolve failed: $e');
      }
    }

    if (attachment.duration == null &&
        (message.kind == ChatMessageKind.voice ||
            _attachmentLooksAudio(attachment))) {
      final localPath = cached?.localPath;
      if (localPath != null && localPath.trim().isNotEmpty) {
        final file = File(localPath);
        if (await file.exists() && await file.length() > 0) {
          try {
            final bytes = await file.readAsBytes();
            final computed = parseM4aDuration(bytes);
            if (computed != null) {
              attachment = attachment.copyWith(duration: computed);
              unawaited(
                _service.messagesDao.updateMessageDuration(
                  message.localId,
                  computed.inMilliseconds,
                ),
              );
            }
          } catch (e) {
            debugPrint('CHAT_DIAG: cached voice duration parse failed: $e');
          }
        }
      }
    }

    return message.copyWith(
      kind: _resolvedKindForAttachment(message, attachment),
      attachment: attachment,
    );
  }

  ChatAttachment _mergeCachedAssetMetadata(
    ChatAttachment attachment,
    AssetCacheRow cached,
  ) {
    final cachedFileName = (cached.fileName ?? '').trim();
    final cachedMime = (cached.mimeType ?? '').trim();
    final cachedSize = cached.sizeBytes ?? 0;

    return attachment.copyWith(
      fileName: cachedFileName.isNotEmpty
          ? cachedFileName
          : attachment.fileName,
      mimeType: cachedMime.isNotEmpty ? cachedMime : attachment.mimeType,
      sizeBytes: cachedSize > 0 ? cachedSize : attachment.sizeBytes,
      pixelWidth: cached.pixelWidth,
      pixelHeight: cached.pixelHeight,
    );
  }

  ChatMessageKind _resolvedKindForAttachment(
    ChatMessage message,
    ChatAttachment attachment,
  ) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return ChatMessageKind.deleted;
    }

    if (message.kind == ChatMessageKind.voice ||
        _attachmentLooksAudio(attachment)) {
      return ChatMessageKind.voice;
    }

    return ChatMessageKind.attachment;
  }

  Future<void> _cacheAttachmentMetadata(ChatAttachment attachment) async {
    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return;

    try {
      await _service.assetCacheDao.upsertAssetMetadata(
        AssetCacheRow(
          assetId: assetId,
          pixelWidth: attachment.pixelWidth,
          pixelHeight: attachment.pixelHeight,
          fileName: attachment.fileName.trim().isEmpty
              ? null
              : attachment.fileName,
          mimeType: attachment.mimeType.trim().isEmpty
              ? null
              : attachment.mimeType,
          sizeBytes: attachment.sizeBytes > 0 ? attachment.sizeBytes : null,
          fetchedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: attachment metadata cache failed: $e');
    }
  }

  Future<void> _preloadInlineImages(
    List<ChatMessage> messages, {
    required bool allowDownload,
    bool waitForTap = false,
  }) async {
    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }

      final attachment = message.attachment;
      if (attachment == null || !_attachmentLooksImage(attachment)) {
        continue;
      }

      final assetId = attachment.assetId.trim();
      if (assetId.isEmpty) continue;

      if (_inlineImageBytes.containsKey(assetId)) {
        continue;
      }
      if (!_inlineImageLoading.add(assetId)) continue; // already loading

      try {
        final cached = await _service.assetCacheDao.getAssetCache(assetId);
        // A photo not uploaded yet is read from its saved file.
        final localPath = assetId.startsWith(AttachmentOutbox.localPrefix)
            ? assetId.substring(AttachmentOutbox.localPrefix.length)
            : cached?.localPath;

        if (cached?.downloadState != 'FAILED' &&
            localPath != null &&
            localPath.trim().isNotEmpty) {
          final file = File(localPath);
          if (await file.exists() && await file.length() > 0) {
            final bytes = await file.readAsBytes();
            if (!mounted) return;
            await _rememberImageDimensions(assetId, bytes);
            if (!mounted) return;
            setState(() => _keepInlineImage(assetId, bytes));
            continue;
          }
        }

        if (waitForTap && message.seqId != null) {
          // Not on this connection (Media auto-download): the photo
          // shows its size and downloads when tapped.
          if (mounted) setState(() => _inlineImageOnTap.add(assetId));
          continue;
        }
        if (!allowDownload || message.seqId == null) {
          _inlineImageFailedAt[assetId] = DateTime.now();
          continue;
        }

        final downloaded = await _downloadAttachmentFile(message);
        if (!mounted) return;
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (!mounted) return;
        setState(() => _keepInlineImage(assetId, downloaded.bytes));
      } catch (e) {
        debugPrint('CHAT_DIAG: inline image preload failed: $e');
        if (mounted) {
          setState(() => _inlineImageFailedAt[assetId] = DateTime.now());
        }
        try {
          await _service.assetCacheDao.markFailed(assetId);
        } catch (_) {}
      } finally {
        _inlineImageLoading.remove(assetId);
      }
    }
  }

  Future<void> _rememberImageDimensions(String assetId, Uint8List bytes) async {
    final dimensions = await readImageDimensions(bytes);
    if (dimensions == null) throw const FormatException('Invalid image data');
    await _service.assetCacheDao.saveDimensions(
      assetId,
      dimensions.width,
      dimensions.height,
    );
    // Current placeholders retain their frame; saved dimensions apply on reopen.
  }

  void _keepInlineImage(String assetId, Uint8List bytes) {
    ChatMediaMemory.put(_currentUserId, assetId, bytes);
    _inlineImageFailedAt.remove(assetId);
    _inlineImageBytes[assetId] = bytes;
    _inlineImageOrder
      ..remove(assetId)
      ..add(assetId);
    while (_inlineImageOrder.length > _maxInlineImagesInMemory) {
      _inlineImageBytes.remove(_inlineImageOrder.first);
      _inlineImageOrder.remove(_inlineImageOrder.first);
    }
  }

  /// Called while a message row is built: loads its inline image if it is
  /// missing (disk cache first, then one download), or marks it as recently
  /// shown so it is not the next one dropped from memory.
  void _requestInlineImage(ChatMessage message, String assetId) {
    if (assetId.isEmpty) return;
    if (assetId.startsWith(AttachmentOutbox.localPrefix) &&
        _inlineImageBytes.containsKey(message.localId)) {
      return; // just picked here: already in memory
    }
    final warm = ChatMediaMemory.get(_currentUserId, assetId);
    if (warm != null) _keepInlineImage(assetId, warm);
    if (_inlineImageBytes.containsKey(assetId)) {
      if (_inlineImageOrder.remove(assetId)) _inlineImageOrder.add(assetId);
      return;
    }
    final attachment = message.attachment;
    if (attachment == null || !_attachmentLooksImage(attachment)) return;
    if (_inlineImageLoading.contains(assetId)) return;
    if (_inlineImageOnTap.contains(assetId)) return; // waits for a tap
    if (_autoScrolls > 0) {
      // Built while the list glides to the newest message: decided when
      // the glide ends, so rows only passed on the way aren't downloaded.
      _deferredInlineImages[message.localId] = assetId;
      return;
    }
    final failedAt = _inlineImageFailedAt[assetId];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _inlineImageRetryAfter) {
      return;
    }
    // Runs after this build: the load's first step is an await.
    final auto = _mayAutoDownload(message);
    unawaited(
      _preloadInlineImages(
        [message],
        allowDownload: auto && !_searchWindow && !_isSearchActive,
        waitForTap: !auto,
      ),
    );
  }

  void _requestLocalMediaPreview(ChatMessage message) {
    if (!supportsLocalChatMediaPreview || !_canSelectMessage(message)) return;
    final attachment = message.attachment;
    if (attachment == null || attachment.assetId.trim().isEmpty) return;
    final isVideo = hasVideoMessageAttachment(message);
    if (!isVideo &&
        message.kind != ChatMessageKind.voice &&
        !_attachmentLooksAudio(attachment)) {
      return;
    }
    if (!isVideo && _cachedVoiceWaveform(message) != null) return;
    if (!_requestedMediaPreviews.add(message.localId)) return;
    unawaited(_loadCachedMediaPreview(message, isVideo: isVideo));
  }

  Future<void> _loadCachedMediaPreview(
    ChatMessage message, {
    required bool isVideo,
  }) async {
    const localPrefix = 'local_file:';
    final assetId = message.attachment!.assetId.trim();
    final path = assetId.startsWith(localPrefix)
        ? assetId.substring(localPrefix.length)
        : (await _service.getCachedAttachmentFile(assetId))?.path;
    if (mounted && path != null) {
      await _decodeLocalPreview(message, path, isVideo: isVideo);
    }
  }

  Future<void> _decodeLocalPreview(
    ChatMessage message,
    String path, {
    required bool isVideo,
  }) async {
    if (!supportsLocalChatMediaPreview || !mounted) return;
    final id = message.localId;
    if (_cachedVoiceWaveform(message) != null ||
        _videoThumbnails.containsKey(id) ||
        !_decodingMediaPreviews.add(id)) {
      return;
    }
    try {
      if (isVideo) {
        final thumbnail = await localChatVideoThumbnail(path);
        if (mounted && thumbnail != null) {
          setState(() {
            _videoThumbnails[id] = thumbnail;
            if (_videoThumbnails.length > 24) {
              final oldest = _videoThumbnails.keys.first;
              _videoThumbnails.remove(oldest);
              _requestedMediaPreviews.remove(oldest);
            }
          });
        }
      } else {
        final account = _currentUserId;
        final waveform = await ChatMediaMemory.loadWaveform(
          account,
          message.conversationId,
          id,
          path,
        );
        if (mounted && waveform != null) setState(() {});
        final stored = encodeVoiceWaveform(waveform);
        if (stored != null) {
          await _service.messagesDao.saveVoiceWaveform(
            accountId: account,
            conversationId: message.conversationId,
            localId: id,
            waveform: stored,
          );
        }
      }
    } catch (error) {
      debugPrint(
        'CHAT: Could not save the media preview: ${error.runtimeType}',
      );
    } finally {
      _decodingMediaPreviews.remove(id);
    }
  }

  /// Photos (by asset) that wait for a tap instead of downloading on this
  /// connection; see Profile > Media auto-download.
  final Set<String> _inlineImageOnTap = {};

  /// Videos and documents already looked at for auto-download, by asset,
  /// so a row built again doesn't start a second check.
  final Set<String> _autoDownloadChecked = {};

  /// The Media auto-download group [message] falls in, or null when it
  /// always downloads (voice notes and stickers, as on WhatsApp).
  AutoDownloadMedia? _autoDownloadKind(ChatMessage message) {
    final attachment = message.attachment;
    if (attachment == null || message.kind == ChatMessageKind.voice) {
      return null;
    }
    if (_attachmentLooksImage(attachment)) {
      return attachment.fileName.toLowerCase().startsWith('sticker_')
          ? null
          : AutoDownloadMedia.photos;
    }
    if (hasVideoMessageAttachment(message)) return AutoDownloadMedia.videos;
    if (_attachmentLooksAudio(attachment)) return AutoDownloadMedia.audio;
    return AutoDownloadMedia.documents;
  }

  bool _mayAutoDownload(ChatMessage message) {
    final kind = _autoDownloadKind(message);
    return kind == null || MediaAutoDownload.allows(kind);
  }

  /// Settings or the connection changed: rows decide again, so photos
  /// waiting for a tap load once Wi-Fi is back.
  void _autoDownloadRulesChanged() {
    if (!mounted) return;
    setState(() {
      _inlineImageOnTap.clear();
      _autoDownloadChecked.clear();
    });
  }

  /// Called while a row is built: fetches its video or document in the
  /// background when Media auto-download allows it on this connection, so
  /// a tap opens it at once. The video shows the download ring meanwhile.
  void _requestAutoDownload(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) return;
    if (message.seqId == null) return;
    final kind = _autoDownloadKind(message);
    if (kind != AutoDownloadMedia.videos &&
        kind != AutoDownloadMedia.documents) {
      return;
    }
    final assetId = message.attachment?.assetId.trim() ?? '';
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return;
    // Rows only passed while gliding or searching aren't fetched.
    if (_autoScrolls > 0 || _searchWindow || _isSearchActive) return;
    if (!MediaAutoDownload.allows(kind!)) return;
    if (_downloads.containsKey(assetId)) return;
    if (!_autoDownloadChecked.add(assetId)) return;
    unawaited(_autoDownload(message, assetId, kind));
  }

  Future<void> _autoDownload(
    ChatMessage message,
    String assetId,
    AutoDownloadMedia kind,
  ) async {
    try {
      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      // One that failed before waits for a tap instead of retrying forever.
      if (cached?.downloadState == 'FAILED') return;
      final path = cached?.localPath?.trim() ?? '';
      if (path.isNotEmpty) {
        final file = File(path);
        if (await file.exists() && await file.length() > 0) return;
      }
      if (!mounted || !MediaAutoDownload.allows(kind)) return;
      final downloaded = await _downloadAttachmentFile(message);
      if (mounted && kind == AutoDownloadMedia.videos) {
        unawaited(
          _decodeLocalPreview(message, downloaded.localPath, isVideo: true),
        );
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: auto-download failed: $e');
      try {
        await _service.assetCacheDao.markFailed(assetId);
      } catch (_) {}
    }
  }

  List<double>? _cachedVoiceWaveform(ChatMessage message) =>
      decodeVoiceWaveform(message.voiceWaveform) ??
      ChatMediaMemory.waveform(
        _currentUserId,
        message.conversationId,
        message.localId,
      );

  Future<void> _preloadVoiceAttachments(
    List<ChatMessage> messages, {
    required bool allowDownload,
  }) async {
    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }

      // Voice notes are fetched as they arrive (as on WhatsApp), even when
      // their length is already known from the name: play then starts at
      // once instead of after a download.
      final attachment = message.attachment;
      if (attachment == null) {
        continue;
      }

      if (message.kind != ChatMessageKind.voice &&
          !_attachmentLooksAudio(attachment)) {
        continue;
      }

      final assetId = attachment.assetId.trim();
      if (assetId.isEmpty || assetId.startsWith('local_file:')) {
        continue;
      }

      if (_preloadingVoiceAssetIds.contains(assetId)) {
        continue;
      }

      _preloadingVoiceAssetIds.add(assetId);

      try {
        final cached = await _service.assetCacheDao.getAssetCache(assetId);
        final localPath = cached?.localPath;

        if (localPath != null && localPath.trim().isNotEmpty) {
          final file = File(localPath);
          if (await file.exists() && await file.length() > 0) {
            if (attachment.duration != null) continue; // nothing to do
            final bytes = await file.readAsBytes();
            final computed = parseM4aDuration(bytes);
            if (computed != null) {
              await _service.messagesDao.updateMessageDuration(
                message.localId,
                computed.inMilliseconds,
              );
              if (mounted) {
                final index = _messages.indexWhere(
                  (item) => item.localId == message.localId,
                );
                if (index != -1) {
                  final current = _messages[index];
                  final currentAttachment = current.attachment;
                  if (currentAttachment != null &&
                      currentAttachment.duration == null) {
                    setState(() {
                      final updatedMessages = List<ChatMessage>.from(_messages);
                      updatedMessages[index] = current.copyWith(
                        attachment: currentAttachment.copyWith(
                          duration: computed,
                        ),
                      );
                      _messages = _prepareMessages(updatedMessages);
                    });
                  }
                }
              }
            }
            continue;
          }
        }

        if (!allowDownload ||
            message.seqId == null ||
            !_mayAutoDownload(message)) {
          continue;
        }

        final downloaded = await _downloadAttachmentFile(message);
        if (_requestedMediaPreviews.contains(message.localId)) {
          unawaited(
            _decodeLocalPreview(message, downloaded.localPath, isVideo: false),
          );
        }
      } catch (e) {
        debugPrint('CHAT_DIAG: voice preload failed: $e');
      } finally {
        _preloadingVoiceAssetIds.remove(assetId);
      }
    }
  }

  /// Downloads in progress, by asset: a second request for the same file
  /// (tapping play while a voice note preloads) waits for the first one
  /// instead of downloading it again.
  final Map<String, Future<_DownloadedAttachmentFile>> _downloads = {};

  /// How far each streamed download (videos, large files) has got, for
  /// the video's bubble and the full-screen viewer.
  final ChatDownloadProgress _downloadProgress = ChatDownloadProgress();

  Future<_DownloadedAttachmentFile> _downloadAttachmentFile(
    ChatMessage message,
  ) {
    final key = message.attachment?.assetId.trim() ?? '';
    if (key.isEmpty) return _fetchAttachmentFile(message);
    final running = _downloads[key];
    if (running != null) return running;
    final future = _fetchAttachmentFile(message);
    _downloads[key] = future;
    future.whenComplete(() => _downloads.remove(key)).ignore();
    return future;
  }

  Future<_DownloadedAttachmentFile> _fetchAttachmentFile(
    ChatMessage message,
  ) async {
    final attachment = message.attachment;

    if (attachment == null) {
      throw ChatServiceException('Attachment information is missing.');
    }

    final assetId = attachment.assetId.trim();

    if (assetId.isEmpty || assetId.startsWith('local_file:')) {
      throw ChatServiceException('Attachment is not available on the server.');
    }

    final downloadSeqId = message.seqId;

    if (downloadSeqId == null) {
      throw ChatServiceException('Attachment is not available on the server.');
    }

    await _cacheAttachmentMetadata(attachment);

    try {
      await _service.assetCacheDao.markDownloading(assetId);
    } catch (_) {}

    final info = await _service.downloadConversationAsset(
      conversationId: message.conversationId,
      assetId: assetId,
      seqId: downloadSeqId,
    );

    final fileName = info.fileName.trim().isNotEmpty
        ? info.fileName.trim()
        : attachment.fileName.trim().isNotEmpty
        ? attachment.fileName.trim()
        : assetId;

    final mimeType = info.fileType.trim().isNotEmpty
        ? info.fileType.trim()
        : attachment.mimeType.trim();

    // Videos and large files stream straight to disk (no full copy in
    // memory, size-aware timeout). Their bytes are not needed here: only
    // images (inline preview) and audio (duration) use them.
    if (ChatService.sendsFromFile(
      mimeType: mimeType,
      sizeBytes: info.sizeBytes > 0 ? info.sizeBytes : attachment.sizeBytes,
    )) {
      final localPath = await _downloadAssetFileToCache(
        assetId: assetId,
        fileName: fileName,
        mimeType: mimeType,
        url: info.url,
        expectedBytes: info.sizeBytes > 0
            ? info.sizeBytes
            : attachment.sizeBytes,
      );
      return _DownloadedAttachmentFile(
        info: WorkspaceAssetDownload(
          assetId: assetId,
          url: info.url,
          fileName: fileName,
          fileType: mimeType,
          sizeBytes: await File(localPath).length(),
        ),
        bytes: Uint8List(0),
        localPath: localPath,
      );
    }

    final bytes = await _service.fetchPresignedBytes(info.url);

    if (bytes.isEmpty) {
      throw ChatServiceException('Downloaded file is empty.');
    }

    final sizeBytes = info.sizeBytes > 0 ? info.sizeBytes : bytes.length;

    final localPath = await _writeAssetBytesToCache(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      bytes: bytes,
    );

    // Lazy duration policy (see parseM4aDuration's doc comment in
    // chat_models.dart): the backend contract carries no audio duration
    // field, so a voice attachment whose duration is still unknown gets
    // it computed here, the first moment its bytes are actually local —
    // this is what turns a permanent 0:00 on another user's voice note
    // into a real duration once it has been opened/downloaded at least
    // once, and persists it so future reloads show it immediately.
    if (attachment.duration == null &&
        (message.kind == ChatMessageKind.voice ||
            _metadataLooksAudio(mimeType, fileName))) {
      Duration? computedDuration;

      try {
        computedDuration = parseM4aDuration(bytes);
      } catch (e) {
        debugPrint('CHAT_DIAG: local duration parse failed: $e');
      }

      if (computedDuration != null) {
        try {
          await _service.messagesDao.updateMessageDuration(
            message.localId,
            computedDuration.inMilliseconds,
          );
        } catch (e) {
          debugPrint('CHAT_DIAG: persisting computed duration failed: $e');
        }

        if (mounted) {
          final index = _messages.indexWhere(
            (item) => item.localId == message.localId,
          );

          if (index != -1) {
            final current = _messages[index];
            final currentAttachment = current.attachment;

            if (currentAttachment != null) {
              setState(() {
                final updatedMessages = List<ChatMessage>.from(_messages);
                updatedMessages[index] = current.copyWith(
                  attachment: currentAttachment.copyWith(
                    duration: computedDuration,
                  ),
                );
                _messages = _prepareMessages(updatedMessages);
              });
            }
          }
        }
      }
    }

    return _DownloadedAttachmentFile(
      info: WorkspaceAssetDownload(
        assetId: assetId,
        url: info.url,
        fileName: fileName,
        fileType: mimeType,
        sizeBytes: sizeBytes,
      ),
      bytes: bytes,
      localPath: localPath,
    );
  }

  Future<String> _writeAssetBytesToCache({
    required String assetId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required List<int> bytes,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final assetDir = Directory('${dir.path}/chat_assets');

    if (!await assetDir.exists()) {
      await assetDir.create(recursive: true);
    }

    final safeName = _safeStoredFileName(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
    );

    final file = File('${assetDir.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);

    await _service.assetCacheDao.upsertAssetMetadata(
      AssetCacheRow(
        assetId: assetId,
        fileName: fileName.trim().isEmpty ? null : fileName.trim(),
        mimeType: mimeType.trim().isEmpty ? null : mimeType.trim(),
        sizeBytes: sizeBytes > 0 ? sizeBytes : bytes.length,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );

    await _service.assetCacheDao.markDownloaded(assetId, file.path);

    return file.path;
  }

  /// Streams a presigned download into the chat_assets cache and records it.
  Future<String> _downloadAssetFileToCache({
    required String assetId,
    required String fileName,
    required String mimeType,
    required String url,
    required int expectedBytes,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final assetDir = Directory('${dir.path}/chat_assets');
    if (!await assetDir.exists()) {
      await assetDir.create(recursive: true);
    }
    final file = File(
      '${assetDir.path}/${_safeStoredFileName(assetId: assetId, fileName: fileName, mimeType: mimeType)}',
    );
    final int written;
    try {
      written = await _service.downloadPresignedToFile(
        url: url,
        target: file,
        expectedBytes: expectedBytes,
        onProgress: (received, total) {
          if (mounted) _downloadProgress.update(assetId, received, total);
        },
      );
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message);
    } finally {
      if (mounted) _downloadProgress.finish(assetId);
    }
    return _registerCachedAssetFile(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: expectedBytes > 0 ? expectedBytes : written,
      path: file.path,
    );
  }

  /// Records an already-written local file (the sender's own copy of a
  /// streamed upload) as the cached file of [assetId], instead of writing a
  /// second copy of a possibly large file.
  Future<String> _registerCachedAssetFile({
    required String assetId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required String path,
  }) async {
    await _service.assetCacheDao.upsertAssetMetadata(
      AssetCacheRow(
        assetId: assetId,
        fileName: fileName.trim().isEmpty ? null : fileName.trim(),
        mimeType: mimeType.trim().isEmpty ? null : mimeType.trim(),
        sizeBytes: sizeBytes,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    await _service.assetCacheDao.markDownloaded(assetId, path);
    return path;
  }

  String _safeStoredFileName({
    required String assetId,
    required String fileName,
    required String mimeType,
  }) {
    final cleanAssetId = assetId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    var cleanName = fileName.trim();
    if (cleanName.isEmpty || cleanName == assetId) {
      cleanName = cleanAssetId;
    }

    cleanName = cleanName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    final hasExtension =
        cleanName.contains('.') && !cleanName.trim().endsWith('.');

    if (!hasExtension) {
      final ext = _extensionForMime(mimeType);
      if (ext.isNotEmpty) {
        cleanName = '$cleanName.$ext';
      }
    }

    if (cleanName.startsWith(cleanAssetId)) {
      return cleanName;
    }

    return '${cleanAssetId}_$cleanName';
  }

  String _extensionForMime(String mimeType) {
    final mime = mimeType.toLowerCase().trim();

    switch (mime) {
      case 'image/jpeg':
        return 'jpg';
      case 'image/png':
        return 'png';
      case 'image/gif':
        return 'gif';
      case 'image/webp':
        return 'webp';
      case 'application/pdf':
        return 'pdf';
      case 'audio/mp4':
      case 'audio/m4a':
      case 'audio/x-m4a':
        return 'm4a';
      case 'audio/mpeg':
        return 'mp3';
      case 'audio/wav':
      case 'audio/x-wav':
        return 'wav';
      case 'audio/ogg':
        return 'ogg';
      case 'audio/opus':
        return 'opus';
      case 'audio/aac':
        return 'aac';
      case 'audio/flac':
        return 'flac';
      default:
        return '';
    }
  }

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
      setState(() {
        _messages = _prepareMessages([..._messages, incoming]);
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

  Future<void> _resolveSenderName(ChatMessage message) async {
    if (message.senderName.isNotEmpty || message.senderId.isEmpty) return;

    final names = await _service.getUserNamesBatch([message.senderId]);
    final name = names[message.senderId];

    if (!mounted || name == null || name.trim().isEmpty) return;

    setState(() {
      _messages = _prepareMessages(
        _messages
            .map(
              (item) => item.senderId == message.senderId
                  ? item.copyWith(senderName: name)
                  : item,
            )
            .toList(),
      );
    });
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
      final updated = ChatConversation.fromJson(frame);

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

  /// The highest message already reported as read from this screen.
  int _ackedReadSeq = 0;
  Timer? _readAckTimer;

  /// False until the privacy setting is known and the chat has opened at
  /// its first unread message.
  bool _mayAckRead = false;
  bool _screenOnTop = true;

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

  String? get _currentHighlightedLocalId =>
      _isSearchActive ? _search.selected?.localId : _externalHit?.hit.localId;

  int get _pendingOfflineCount {
    final now = DateTime.now();
    final unsent = _messages.where((message) {
      return (message.status == ChatMessageStatus.pending ||
              message.status == ChatMessageStatus.failed) &&
          message.isMe &&
          message.seqId == null &&
          message.isEligibleForRetry(now: now);
    }).toList();
    // One failed message already has its own Retry under it.
    if (unsent.length == 1 &&
        unsent.single.status == ChatMessageStatus.failed) {
      return 0;
    }
    return unsent.length;
  }

  String _newClientLabel(String prefix) {
    _localMessageCounter++;
    return 'local#$prefix${_localMessageCounter.toString().padLeft(4, '0')}';
  }

  /// Automatic scrolls to the newest message still running (or about to
  /// start). Rows the list only passes through on the way are built, but
  /// must not each download their photo: see [_requestInlineImage].
  int _autoScrolls = 0;
  final Map<String, String> _deferredInlineImages = {};

  /// Messages just sent from here whose row has not been built yet: that
  /// first build plays the entrance (see [MessageEntrance]).
  final Set<String> _entering = {};
  DateTime? _lastSendTick;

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
        limit: pageSize,
      );
      if (!mounted || version != _windowVersion) return;
      setState(() {
        _messages = _prepareMessages(_mergeOlder(page.messages, _messages));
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
        (_isSearchActive && _search.query.isNotEmpty)) {
      return;
    }
    _scrollToBottom();
  }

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

  void _resultsChanged() {
    if (!mounted) return;
    if (_search.accountReset) {
      _externalHit = null;
      _revealedId = null;
      _searchController.clear();
    }
    if (_search.query.isEmpty && _searchController.text.trim().isNotEmpty) {
      _searchController.clear();
    }
    final hit = _search.selected;
    setState(() {});
    if (hit == null) {
      _searchRevealSeq++;
      _revealing = false;
      _revealedId = null;
    } else if (hit.localId != _revealedId && !_search.loading) {
      unawaited(_revealHit((hit: hit, query: _search.query)));
    }
  }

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
          before: pageSize ~/ 2,
          after: pageSize ~/ 2,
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
        before: newer ? 0 : pageSize,
        after: newer ? pageSize : 0,
      );
      if (!mounted || version != _windowVersion || page == null) return;
      final more = page.messages
          .where((m) => m.localId != edge.localId)
          .toList();
      setState(() {
        _messages = _prepareMessages(_mergeOlder(more, _messages));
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

  /// Sticker panel → sends the chosen sticker as an image attachment named
  /// `sticker_<time>.png` through the normal upload flow (no API change).
  Future<void> _openStickers() async {
    if (_isRecording) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final item = await showStickerPicker(
      context,
      composer: _messageController,
      onSendText: _sendTextMessage,
    );
    if (item == null || !mounted) return;
    await _sendSticker(item);
  }

  Future<void> _sendSticker(StickerItem item) async {
    try {
      final bytes = await item.loadBytes();
      if (bytes.isEmpty) throw StateError('empty sticker');
      await _sendAssetMessage(
        bytes: bytes,
        reply: _replyingTo,
        fileName: newStickerFileName(),
        mimeType: 'image/png',
        kind: ChatMessageKind.attachment,
      );
    } catch (e) {
      debugPrint('STICKERS: send failed: $e');
      _showSnackBar(currentL10n().couldNotSendTheSticker);
    }
  }

  /// "Make sticker" on a photo message: opens the editor with that photo.
  Future<void> _makeStickerFrom(ChatMessage message) async {
    final bytes = _inlineImageFor(message);
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar(context.l10n.openThePhotoFirstThenTry);
      return;
    }
    final result = await StickerCreatorScreen.open(
      context,
      initialImage: bytes,
    );
    if (result == null || !mounted) return;
    if (result.send) {
      await _sendSticker(result.item);
    } else {
      _showSnackBar(context.l10n.savedToMyStickers);
    }
  }

  /// "Add to favourites" on a sticker message: keeps a copy of that sticker
  /// in the picker's Favourites tab (on this device only).
  // ---------------------------------------------------------------------
  // Group sender photo: view profile / message them directly
  // ---------------------------------------------------------------------

  /// The group member behind [message]'s sender (or one built from the
  /// message when the member list doesn't have them).
  ChatMember _memberForSender(ChatMessage message) {
    final id = message.senderId.trim();
    for (final m in _chat.members) {
      if (m.userId.trim() == id) return m;
    }
    return ChatMember(
      userId: id,
      username: message.senderUsername,
      displayName: message.senderName,
      avatarUrl: message.senderAvatar,
      role: ConversationRole.member,
    );
  }

  String _memberName(ChatMember member) {
    final display = member.displayName.trim();
    if (display.isNotEmpty) return display;
    final username = member.username.trim();
    if (username.isNotEmpty) return username;
    return context.l10n.conversation;
  }

  /// Tap on a sender's photo in a group: View profile / Message them.
  Future<void> _openSenderOptions(ChatMessage message) async {
    if (message.isMe || message.senderId.trim().isEmpty) return;
    final member = _memberForSender(message);
    final name = _memberName(member);
    final existing = ChatService.findDirectConversationWith(
      await _service.getCachedConversations(),
      member.userId,
    );
    if (!mounted) return;
    final username = member.username.trim();
    final choice = await showNexusActionSheet<String>(
      context,
      title: name,
      subtitle: username.isEmpty ? null : '@$username',
      actions: [
        NexusSheetAction(
          value: 'profile',
          icon: Icons.person_outline_rounded,
          label: context.l10n.viewProfile,
          tone: NexusTone.slate,
        ),
        NexusSheetAction(
          value: 'message',
          icon: Icons.chat_bubble_outline_rounded,
          label: context.l10n.messagePerson(name),
          caption: existing != null
              ? context.l10n.openYourChat
              : context.l10n.startPrivateChat,
          tone: NexusTone.maroon,
        ),
      ],
    );
    if (!mounted) return;
    if (choice == 'profile') {
      await _showMemberProfile(member, name);
    } else if (choice == 'message') {
      await _openDirectChatWith(member, name);
    }
  }

  /// A member's profile: photo, name, @username, and their bio / email as
  /// the server shares them (same cache and privacy rules as Contact Info).
  Future<void> _showMemberProfile(ChatMember member, String name) async {
    final details = _service
        .enrichMembers([member])
        .then((list) => list.isEmpty ? member : list.first);
    final photo = UserAvatarCache.instance.cachedPhotoFor(member.userId);
    final message = await showNexusSheet<bool>(
      context,
      builder: (sheetContext) {
        final p = NexusScope.of(sheetContext);
        final username = member.username.trim();
        Widget row(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: p.ink3),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: NexusText.cap(p)),
                    const SizedBox(height: 2),
                    Text(value, style: NexusText.body(p)),
                  ],
                ),
              ),
            ],
          ),
        );
        return Column(
          key: const ValueKey('member-profile-sheet'),
          mainAxisSize: MainAxisSize.min,
          children: [
            NexusPersonAvatar(
              initials: nexusInitials(name),
              tone: nexusToneFor(member.userId),
              size: 88,
              image: photo == null || photo.isEmpty
                  ? null
                  : Image.memory(photo, fit: BoxFit.cover),
            ),
            const SizedBox(height: 12),
            ContentText(
              name,
              textAlign: TextAlign.center,
              style: NexusText.big(p, size: 22),
            ),
            if (username.isNotEmpty) ...[
              const SizedBox(height: 2),
              ContentText(
                '@$username',
                textAlign: TextAlign.center,
                style: NexusText.small(p),
              ),
            ],
            const SizedBox(height: 8),
            FutureBuilder<ChatMember>(
              future: details,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                final m = snapshot.data;
                if (m == null) {
                  return row(
                    Icons.info_outline_rounded,
                    context.l10n.bio,
                    context.l10n.notAvailableOffline,
                  );
                }
                final bio = m.bio.trim();
                final email = m.email.trim();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    row(
                      Icons.info_outline_rounded,
                      context.l10n.bio,
                      bio.isEmpty ? context.l10n.noBioYet : bio,
                    ),
                    if (email.isNotEmpty)
                      row(
                        Icons.mail_outline_rounded,
                        context.l10n.email,
                        email,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            NexusButton(
              key: const ValueKey('member-profile-message'),
              label: context.l10n.messagePerson(name),
              leadingIcon: Icons.chat_bubble_outline_rounded,
              onPressed: () => Navigator.pop(sheetContext, true),
            ),
          ],
        );
      },
    );
    if (message == true && mounted) await _openDirectChatWith(member, name);
  }

  /// Opens (or creates) the one-to-one chat with [member] and goes there.
  Future<void> _openDirectChatWith(ChatMember member, String name) =>
      openDirectChat(
        context,
        userId: member.userId,
        name: name,
        username: member.username,
        service: _service,
      );

  Future<void> _toggleFavouriteSticker(ChatMessage message) async {
    final assetId = message.attachment?.assetId.trim() ?? '';
    final bytes =
        (assetId.isNotEmpty ? _inlineImageBytes[assetId] : null) ??
        _inlineImageBytes[message.localId];
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar(context.l10n.theStickerIsStillLoadingTry);
      return;
    }
    try {
      final added = await StickerStore.instance.toggleFavouriteBytes(bytes);
      if (!mounted) return;
      _showSnackBar(
        added
            ? context.l10n.addedToFavourites
            : context.l10n.removedFromFavourites,
      );
    } catch (e) {
      debugPrint('STICKERS: favourite failed: $e');
      _showSnackBar(context.l10n.couldNotUpdateFavourites);
    }
  }

  bool _pickingAttachment = false;

  Future<void> _pickAndSendAttachment() async {
    if (_isRecording || _pickingAttachment) return;
    _pickingAttachment = true;

    PlatformFile? picked;
    File? source;
    List<int>? bytes;
    ChatReplyPreview? reply;
    late String mimeType;
    List<PlatformFile> many = const [];
    var caption = '';
    try {
      // Camera, Gallery or Document first (the paperclip used to open the
      // system file picker straight away, with no camera or gallery).
      final choice = await _chooseAttachmentSource();
      if (!mounted || choice == null) return;
      final pickedList = await _pickAttachment(choice);
      if (!mounted || pickedList.isEmpty) return;
      if (pickedList.length > 1) {
        many = pickedList;
        return; // sent below, after the finally
      }
      picked = pickedList.first;
      mimeType = _mimeForChatFile(picked);
      final path = kIsWeb ? null : picked.path;
      source = path == null || path.isEmpty ? null : File(path);
      final size = source == null
          ? picked.bytes?.length ?? 0
          : await source.length();
      if (!mounted) return;
      if (size <= 0) {
        _showSnackBar(context.l10n.couldNotReadFile);
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      final editable =
          source != null &&
          mimeType.startsWith('image/') &&
          mimeType != 'image/gif';
      if (editable) {
        // Photos get the WhatsApp-style editor (crop, rotate, draw, text);
        // its send button is the confirmation.
        final captionBox = TextEditingController();
        final File? edited;
        try {
          edited = await openChatImageEditor(
            context,
            source,
            caption: captionBox,
          );
          caption = captionBox.text.trim();
        } finally {
          captionBox.dispose();
        }
        if (!mounted || edited == null || _isRecording) return;
        if (edited.path != source.path) {
          source = edited;
          mimeType = 'image/jpeg';
          final base = picked.name.contains('.')
              ? picked.name.substring(0, picked.name.lastIndexOf('.'))
              : picked.name;
          picked = PlatformFile(
            name: '$base.jpg',
            path: edited.path,
            size: await edited.length(),
          );
          if (!mounted) return;
        }
      } else {
        final confirmed = await confirmConversationAttachment(
          context,
          name: picked.name,
          mimeType: mimeType,
          size: size,
          source: source,
          bytes: picked.bytes,
        );
        if (!mounted || !confirmed || _isRecording) return;
      }
      // Confirmed: from here on, leaving the chat must not drop it.
      reply = _replyingTo;
      final sendSize = source == null ? size : await source.length();
      if (source == null ||
          !ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: sendSize)) {
        bytes = picked.bytes ?? await source!.readAsBytes();
      }
    } catch (error) {
      debugPrint('CHAT: Could not prepare attachment: ${error.runtimeType}');
      if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
      return;
    } finally {
      _pickingAttachment = false;
      if (many.isNotEmpty && mounted) unawaited(_sendManyAttachments(many));
    }

    await _sendAssetMessage(
      bytes: bytes,
      sourceFile: bytes == null ? source : null,
      fileName: picked.name,
      mimeType: mimeType,
      kind: _metadataLooksAudio(mimeType, picked.name)
          ? ChatMessageKind.voice
          : ChatMessageKind.attachment,
      localPreviewPath: source?.path,
      reply: reply,
      caption: caption,
    );
  }

  Future<AttachmentSource?> _chooseAttachmentSource() {
    final l10n = context.l10n;
    return showNexusActionSheet<AttachmentSource>(
      context,
      title: l10n.attachTitle,
      actions: [
        NexusSheetAction(
          value: AttachmentSource.camera,
          icon: Icons.photo_camera_outlined,
          label: l10n.attachCamera,
          caption: l10n.attachCameraCaption,
          tone: NexusTone.maroon,
        ),
        NexusSheetAction(
          value: AttachmentSource.gallery,
          icon: Icons.photo_library_outlined,
          label: l10n.attachGallery,
          caption: l10n.attachGalleryCaption,
          tone: NexusTone.blue,
        ),
        NexusSheetAction(
          value: AttachmentSource.document,
          icon: Icons.description_outlined,
          label: l10n.attachDocument,
          caption: l10n.attachDocumentCaption,
          tone: NexusTone.amber,
        ),
      ],
    );
  }

  /// The chosen files as [PlatformFile]s (path + name + size), so every
  /// source goes through the same confirm-and-send flow. The gallery takes
  /// up to [maxPickedAtOnce] photos and videos at once.
  Future<List<PlatformFile>> _pickAttachment(AttachmentSource source) async {
    switch (source) {
      case AttachmentSource.document:
        final result = await FilePicker.platform.pickFiles(withData: kIsWeb);
        if (result == null || result.files.isEmpty) return const [];
        return [result.files.first];
      case AttachmentSource.camera:
      case AttachmentSource.gallery:
        final picker = ImagePicker();
        final List<XFile> files;
        try {
          if (source == AttachmentSource.camera) {
            final shot = await picker.pickImage(
              source: ImageSource.camera,
              imageQuality: 85,
            );
            files = shot == null ? const [] : [shot];
          } else {
            files = await picker.pickMultipleMedia(
              imageQuality: 85,
              limit: maxPickedAtOnce,
            );
          }
        } catch (e) {
          debugPrint('CHAT: picker failed: ${e.runtimeType}');
          if (mounted && source == AttachmentSource.camera) {
            _showSnackBar(context.l10n.couldNotOpenCamera);
          }
          return const [];
        }
        if (files.length > maxPickedAtOnce && mounted) {
          _showSnackBar(context.l10n.keptFirstN(maxPickedAtOnce));
        }
        return [
          for (final file in files.take(maxPickedAtOnce))
            PlatformFile(
              path: file.path,
              name: file.name,
              size: await file.length(),
            ),
        ];
    }
  }

  /// Several photos / videos from the gallery: the review screen, then each
  /// is sent in the order shown (the reply, if any, goes with the first).
  Future<void> _sendManyAttachments(List<PlatformFile> files) async {
    FocusManager.instance.primaryFocus?.unfocus();
    // Review first (as WhatsApp does): swipe through them, edit any photo
    // with the same editor as a single photo, drop some, then send all.
    final reviewed = await openChatPhotoReview(context, files);
    if (reviewed == null || reviewed.isEmpty || !mounted || _isRecording) {
      return;
    }
    final captions = [for (final r in reviewed) r.caption];
    files = [for (final r in reviewed) r.file];
    final reply = _replyingTo;
    var first = true;
    Future<void>? previous;
    // Every photo is saved as its own message before this returns, open
    // chat or not: leaving must not drop the ones still waiting.
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      try {
        final mimeType = _mimeForChatFile(file);
        final path = kIsWeb ? null : file.path;
        final source = path == null || path.isEmpty ? null : File(path);
        final size = source == null
            ? file.bytes?.length ?? 0
            : await source.length();
        if (size <= 0) continue;
        List<int>? bytes;
        if (source == null ||
            !ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: size)) {
          bytes = file.bytes ?? await source!.readAsBytes();
        }
        final sending = await _sendAssetMessage(
          bytes: bytes,
          sourceFile: bytes == null ? source : null,
          fileName: file.name,
          mimeType: mimeType,
          kind: ChatMessageKind.attachment,
          localPreviewPath: source?.path,
          reply: first ? reply : null,
          caption: captions[i],
          after: previous,
        );
        if (sending == null) continue;
        previous = sending.done;
        first = false;
      } catch (error) {
        debugPrint(
          'CHAT: Could not send one of the picked files: '
          '${error.runtimeType}',
        );
        if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
      }
    }
  }

  String _mimeForChatFile(PlatformFile file) {
    final fromWorkspace = WorkspaceService.mimeFor(file.name, file.extension);

    if (fromWorkspace != 'application/octet-stream') {
      return fromWorkspace;
    }

    final ext =
        (file.extension ??
                (file.name.contains('.') ? file.name.split('.').last : ''))
            .toLowerCase()
            .trim();

    switch (ext) {
      case 'm4a':
        return 'audio/mp4';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'aac':
        return 'audio/aac';
      case 'ogg':
        return 'audio/ogg';
      case 'opus':
        return 'audio/opus';
      case 'flac':
        return 'audio/flac';
      default:
        return fromWorkspace;
    }
  }

  /// Sends an attachment from [bytes] (images, audio, small files) or from
  /// [sourceFile] (videos and large files: copied and streamed, never held
  /// in memory). Exactly one of the two is given.
  ///
  /// Returns once the message is saved and shown; [AttachmentOutbox] then
  /// uploads and sends it, once [after] is done, even if this chat closes.
  /// `done` ends with that send. Null when the file could not be read.
  Future<({Future<void> done})?> _sendAssetMessage({
    List<int>? bytes,
    File? sourceFile,
    required String fileName,
    required String mimeType,
    required ChatMessageKind kind,
    required ChatReplyPreview? reply,
    Duration? duration,
    Uint8List? voiceWaveform,
    String? localPreviewPath,
    String caption = '',
    Future<void>? after,
  }) async {
    assert((bytes == null) != (sourceFile == null));
    final localId = newLocalUuid();

    final mime = mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : mimeType.trim();

    final resolvedKind =
        kind == ChatMessageKind.voice || _metadataLooksAudio(mime, fileName)
        ? ChatMessageKind.voice
        : ChatMessageKind.attachment;

    final int sizeBytes;
    try {
      sizeBytes = bytes?.length ?? await sourceFile!.length();
    } on FileSystemException {
      _showSnackBar(currentL10n().couldNotReadTheFile);
      return null;
    }
    if (sizeBytes <= 0) {
      _showSnackBar(currentL10n().couldNotReadTheFile);
      return null;
    }

    // Persist file into app documents storage before upload
    final appDir = await getApplicationDocumentsDirectory();
    final mediaDir = Directory('${appDir.path}/chat_assets');
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }

    final safeFileName = _safeStoredFileName(
      assetId: localId,
      fileName: fileName,
      mimeType: mime,
    );
    final persistentFile = File('${mediaDir.path}/$safeFileName');

    if (localPreviewPath != null &&
        localPreviewPath.trim().isNotEmpty &&
        File(localPreviewPath.trim()).existsSync() &&
        persistentFile.path == localPreviewPath.trim()) {
      // Already at target persistent path
    } else if (bytes != null) {
      await persistentFile.writeAsBytes(bytes, flush: true);
    } else {
      // Disk-to-disk copy: the picked file is kept for retries and as the
      // sender's local copy, without passing through memory.
      try {
        await sourceFile!.copy(persistentFile.path);
      } on FileSystemException {
        _showSnackBar(currentL10n().couldNotReadTheFile);
        return null;
      }
    }

    final localMarker = 'local_file:${persistentFile.path}';
    // A photo's caption is the message text (the backend treats an asset
    // message's text as its caption); with none, the file name as before.
    final textContent = caption.trim().isNotEmpty
        ? caption.trim()
        : fileName.trim().isNotEmpty
        ? fileName.trim()
        : currentL10n().attachment;

    // Persist to SQLite as PENDING before upload
    final pendingRow = MessageRow(
      localId: localId,
      conversationId: _chat.id,
      senderId: _currentUserId,
      text: textContent,
      assetId: localMarker,
      replyToSeqId: reply?.seqId,
      durationMs: duration?.inMilliseconds,
      voiceWaveform: voiceWaveform,
      status: 'PENDING',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _service.attachments.saveDetails(
      localAssetId: localMarker,
      fileName: fileName,
      mimeType: mime,
      sizeBytes: sizeBytes,
    );
    await _service.messagesDao.insertPendingMessage(pendingRow);

    final imageDimensions = mime.startsWith('image/')
        ? await readImageDimensions(
            bytes != null
                ? Uint8List.fromList(bytes)
                : await persistentFile.readAsBytes(),
          )
        : null;
    if (!mounted) {
      return (done: _service.attachments.send(localId, after: after));
    }
    final pendingAttachment = ChatAttachment(
      pixelWidth: imageDimensions?.width,
      pixelHeight: imageDimensions?.height,
      assetId: localMarker,
      fileName: fileName,
      mimeType: mime,
      sizeBytes: sizeBytes,
      uploadProgress: 0,
      uploadState: ChatUploadState.uploading,
      duration: duration,
    );

    if (bytes != null && _attachmentLooksImage(pendingAttachment)) {
      _inlineImageBytes[localId] = Uint8List.fromList(bytes);
    }

    final pending = ChatMessage(
      localId: localId,
      clientLabel: _newClientLabel(
        resolvedKind == ChatMessageKind.voice ? 'voice_' : 'file_',
      ),
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: '',
      isMe: true,
      kind: resolvedKind,
      text: textContent,
      attachment: pendingAttachment,
      voiceWaveform: voiceWaveform,
      replyTo: reply,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    _entering.add(localId);
    setState(() {
      _messages = _prepareMessages([..._messages, pending]);
      if (identical(_replyingTo, reply)) _replyingTo = null;
    });
    _rescheduleRetryTimer();

    _scrollAfterSend();
    if (resolvedKind == ChatMessageKind.voice) {
      unawaited(
        _decodeLocalPreview(pending, persistentFile.path, isVideo: false),
      );
    }

    return (done: _service.attachments.send(localId, after: after));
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

  /// Finds a local copy of a photo or video: the file it was sent from, the
  /// asset cache, or the existing conversation download flow (no new API
  /// calls). Returns null when it cannot be had.
  Future<File?> _resolveMediaFile(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return null;
    }
    final attachment = message.attachment;
    if (attachment == null) return null;
    final assetId = attachment.assetId.trim();

    Future<File?> usable(String? path) async {
      if (path == null || path.trim().isEmpty) return null;
      final f = File(path.trim());
      return await f.exists() && await f.length() > 0 ? f : null;
    }

    try {
      if (assetId.startsWith('local_file:')) {
        return await usable(assetId.replaceFirst('local_file:', ''));
      }
      if (assetId.isEmpty) return null;

      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      final cachedFile = await usable(cached?.localPath);
      if (cachedFile != null) return cachedFile;

      final downloaded = await _downloadAttachmentFile(message);
      if (_attachmentLooksImage(attachment) && mounted) {
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (mounted) {
          setState(() => _keepInlineImage(assetId, downloaded.bytes));
        }
      } else if (hasVideoMessageAttachment(message)) {
        unawaited(
          _decodeLocalPreview(message, downloaded.localPath, isVideo: true),
        );
      }
      return await usable(downloaded.localPath);
    } catch (_) {
      try {
        if (assetId.isNotEmpty && !assetId.startsWith('local_file:')) {
          await _service.assetCacheDao.markFailed(assetId);
        }
      } catch (_) {}
      return null;
    }
  }

  /// Opens photos and videos inside the chat, WhatsApp style: swipe through
  /// every photo and video of this conversation, zoom, save to the phone.
  Future<void> _openMediaViewer(ChatMessage message) async {
    if (!isViewableChatMedia(message)) return;
    final items = [
      for (final m in _messages)
        if (isViewableChatMedia(m)) m,
    ];
    await openChatMediaViewer(
      context,
      items: items,
      initial: message,
      isGroup: _chat.isGroup,
      downloadProgress: _downloadProgress,
      resolveFile: _resolveMediaFile,
      previewBytes: _inlineImageFor,
      actions: ChatMediaActions(
        onEdit: (m, file) => unawaited(_editAndSendPhoto(m, file)),
        onForward: (m) => unawaited(_forwardMessages([m])),
        onDelete: _confirmMediaDeletion,
      ),
    );
  }

  /// WhatsApp's "Info": who received and read one of your messages, from
  /// the receipts the chat already stores (no new server calls).
  Future<void> _openMessageInfo(ChatMessage message) async {
    final seqId = message.seqId;
    if (!message.isMe || seqId == null || message.isDeleted) return;
    _messageFocusNode.unfocus();
    final conversationId = _chat.id;
    final others = [
      for (final m in _chat.members)
        if (m.userId.trim().isNotEmpty && m.userId != _currentUserId) m,
    ];
    final assetId = message.attachment?.assetId.trim() ?? '';
    final themeColors = chatBubbleThemeColors(ChatThemeStore.selected.value);
    final voice = !message.isDeleted &&
        (message.kind == ChatMessageKind.voice ||
            (message.attachment?.isVoice ?? false));
    await Navigator.of(context).push(
      ChatRoute(
        builder: (_) => MessageInfoScreen(
          message: message,
          isGroup: _chat.isGroup,
          members: others,
          photos: Map.of(_senderPhotos),
          readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
          loadReceipts: () =>
              _service.getMessageReceipts(conversationId, seqId),
          changes: _service.frames
              .where((f) {
                final type = '${f['type'] ?? ''}'.toUpperCase();
                return (type == 'MESSAGE_READ' ||
                        type == 'MESSAGE_DELIVERED' ||
                        type == 'CONVERSATION_SYNCED') &&
                    '${f['conversation_id'] ?? f['conversationId'] ?? ''}' ==
                        conversationId;
              })
              .map((_) {}),
          previewPlays: voice,
          preview: ValueListenableBuilder(
            valueListenable: _voiceState,
            builder: (context, playing, _) => ConversationMessageBubble(
            message: message,
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
            isGroup: _chat.isGroup,
            inlineImageBytes: _inlineImageFor(message),
            inlineImageFailed: _inlineImageFailedAt.containsKey(assetId),
            inlineImageWaitsForTap: _inlineImageOnTap.contains(assetId),
            themeColors: themeColors,
            voiceWaveform: _cachedVoiceWaveform(message),
            videoThumbnail: _videoThumbnails[message.localId],
            currentUserId: _currentUserId,
            // Plays as in the chat; a long press opens nothing here.
            onSelect: () {},
            onPlayVoice: voice ? _toggleVoicePlayback : null,
            isPlayingVoice: playing.$1 == message.localId && playing.$2,
            isVoicePaused: playing.$1 == message.localId && !playing.$2,
            voicePositionNotifier: playing.$1 == message.localId
                ? _voicePositionNotifier
                : null,
            onSeekVoice: playing.$1 == message.localId ? _seekVoice : null,
            voiceSpeed: playing.$3,
            onVoiceSpeed: playing.$1 == message.localId
                ? _cycleVoiceSpeed
                : null,
          ),
          ),
        ),
      ),
    );
  }

  /// The viewer's pen: edit a copy of the photo, then send it here as a new
  /// photo (the original message stays as it was).
  Future<void> _editAndSendPhoto(ChatMessage message, File file) async {
    final edited = await openChatImageEditor(context, file);
    if (edited == null || !mounted) return;
    final changed = edited.path != file.path;
    final original = message.attachment?.fileName.trim() ?? '';
    final base = original.contains('.')
        ? original.substring(0, original.lastIndexOf('.'))
        : (original.isEmpty ? 'photo' : original);
    final mimeType = changed
        ? 'image/jpeg'
        : (message.attachment?.mimeType.trim().isNotEmpty ?? false)
        ? message.attachment!.mimeType.trim()
        : 'image/jpeg';
    final fileName = changed
        ? '$base.jpg'
        : (original.isEmpty ? 'photo.jpg' : original);
    try {
      final size = await edited.length();
      List<int>? bytes;
      if (!ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: size)) {
        bytes = await edited.readAsBytes();
      }
      if (!mounted) return;
      await _sendAssetMessage(
        bytes: bytes,
        sourceFile: bytes == null ? edited : null,
        fileName: fileName,
        mimeType: mimeType,
        kind: ChatMessageKind.attachment,
        localPreviewPath: edited.path,
        reply: null,
      );
    } catch (_) {
      if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
    }
  }

  /// The viewer's bin: same choices as a long-press delete in the chat.
  void _confirmMediaDeletion(
    BuildContext viewerContext,
    ChatMessage message,
    VoidCallback close,
  ) {
    if (message.canDeleteUnsentMessage) {
      close();
      unawaited(_deleteUnsentMessage(message));
      return;
    }
    if (message.seqId == null) {
      _showSnackBar(context.l10n.messageStillSending);
      return;
    }
    showConversationDeleteChoice(
      viewerContext,
      onDeleteForMe: () {
        close();
        unawaited(_deleteMessageForMe(message));
      },
      onDeleteForEveryone: _canDeleteForEveryone(message)
          ? () {
              close();
              unawaited(_deleteMessage(message));
            }
          : null,
    );
  }

  Future<void> _playVideo(ChatMessage message) => _openMediaViewer(message);

  Future<void> _downloadAttachment(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final attachment = message.attachment;
    if (attachment == null) return;

    // A photo waiting for a tap (Media auto-download) downloads in place,
    // as on WhatsApp; the next tap opens it.
    final waitingId = attachment.assetId.trim();
    if (_inlineImageOnTap.contains(waitingId)) {
      setState(() => _inlineImageOnTap.remove(waitingId));
      await _preloadInlineImages([message], allowDownload: true);
      return;
    }

    if (isViewableChatMedia(message)) {
      await _openMediaViewer(message);
      return;
    }

    final assetId = attachment.assetId.trim();

    if (assetId.startsWith('local_file:')) {
      final path = assetId.replaceFirst('local_file:', '');
      if (path.trim().isNotEmpty) {
        await OpenFilex.open(path);
      }
      return;
    }

    if (assetId.isEmpty) return;

    try {
      final cachedAsset = await _service.assetCacheDao.getAssetCache(assetId);

      if (cachedAsset != null &&
          cachedAsset.localPath != null &&
          cachedAsset.downloadState == 'DOWNLOADED') {
        final localFile = File(cachedAsset.localPath!);

        if (await localFile.exists() && await localFile.length() > 0) {
          if (_attachmentLooksImage(attachment) &&
              !_inlineImageBytes.containsKey(assetId)) {
            final bytes = await localFile.readAsBytes();
            if (mounted) {
              await _rememberImageDimensions(assetId, bytes);
              if (!mounted) return;
              setState(() => _keepInlineImage(assetId, bytes));
            }
          }

          await OpenFilex.open(localFile.path);
          return;
        }
      }

      final downloaded = await _downloadAttachmentFile(message);

      if (_attachmentLooksImage(attachment) && mounted) {
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (!mounted) return;
        setState(() => _keepInlineImage(assetId, downloaded.bytes));
      }

      await OpenFilex.open(downloaded.localPath);
    } catch (e) {
      try {
        await _service.assetCacheDao.markFailed(assetId);
      } catch (_) {}

      _showSnackBar(
        userMessageFor(e, fallback: currentL10n().couldNotOpenTheFile),
      );
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording ||
        _startingRecording ||
        _finishingRecording ||
        _sendingVoice ||
        _selectedMessageIds.isNotEmpty) {
      return;
    }

    _startingRecording = true;
    try {
      final status = await Permission.microphone.request();
      if (!mounted) return;
      if (!status.isGranted) {
        _showSnackBar(context.l10n.microphonePermissionIsRequiredToRecord);
        return;
      }

      if (await phoneCallActive()) {
        if (mounted) _showSnackBar(context.l10n.cannotRecordDuringCall);
        return;
      }

      // A playing note (or the preview) would be recorded too.
      await _stopVoicePlayback();
      final path = await VoiceDraftStore.newRecordingPath();
      if (!mounted) return;

      await _audioRecorder.start(
        RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: 44100,
          // The default (pause) asks for audio focus and silently pauses
          // the recorder when another app starts playing (e.g. a song from
          // the notification shade), while our timer kept counting: the
          // sent message stopped at that point. Media playback must not
          // end a voice message; calls are watched below. On iOS only a
          // call (or an alarm) interrupts, and the recorder reports it.
          audioInterruption: defaultTargetPlatform == TargetPlatform.iOS
              ? AudioInterruptionMode.pause
              : AudioInterruptionMode.none,
        ),
        path: path,
      );
      if (!mounted) return;

      final capture = VoiceWaveformCapture();
      _recordingWaveform = capture;
      _recordingLevels.value = const [];
      _recordingAmplitude = _audioRecorder
          .onAmplitudeChanged(const Duration(milliseconds: 70))
          .listen(
            (amplitude) {
              if (!mounted || !identical(_recordingWaveform, capture)) return;
              final levels = capture.addDecibels(amplitude.current);
              if (levels != null) _recordingLevels.value = levels;
            },
            onError: (Object error) {
              debugPrint(
                'CHAT: Microphone levels unavailable: ${error.runtimeType}',
              );
            },
          );

      unawaited(_recordingState?.cancel());
      _recordingState = _audioRecorder.onStateChanged().listen((state) {
        if (!mounted ||
            !identical(_recordingWaveform, capture) ||
            !isRecordingInterruption(
              state,
              recording: _isRecording,
              finishing: _finishingRecording,
            )) {
          return;
        }
        debugPrint('CHAT: Voice recording interrupted ($state)');
        unawaited(_pauseVoiceRecording(byItself: true));
      });

      _recordingTimer?.cancel();
      setState(() {
        _recordingPath = path;
        _recordingDuration = Duration.zero;
        _pausedByItself = false;
        _isRecording = true;
      });

      _recordingClock
        ..reset()
        ..start();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordingDuration += const Duration(seconds: 1));
        unawaited(_pauseForCall());
      });
      // Left while the microphone was starting.
      final state = WidgetsBinding.instance.lifecycleState;
      if (!_screenOnTop ||
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        _pauseForLeaving();
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: start recording failed: $e');
      _showSnackBar(context.l10n.couldNotStartVoiceRecording);
    } finally {
      _startingRecording = false;
    }
  }

  // Pausing finishes the file and keeps it as the chat's voice draft
  // (VoiceDraftStore); continuing records another part, joined to it at the
  // next pause. So a paused message can always be played, and is still there
  // after leaving the chat, a call, or closing the app.

  static const _voiceDraftPlayId = 'voice-draft';

  VoiceDraft? get _voiceDraft => VoiceDraftStore.of(_chat.id);

  void _voiceDraftChanged() {
    if (mounted) setState(() {});
  }

  /// Ends the running recording and adds it to the draft. Uses nothing of
  /// the screen after its first await: it also runs when the chat closes.
  Future<bool> _keepRecording() async {
    _recordingClock.stop();
    _recordingTimer?.cancel();
    final counted = _recordingClock.elapsed;
    final recorded = counted > _recordingDuration
        ? counted
        : _recordingDuration;
    final capture = _recordingWaveform;
    _recordingWaveform = null;
    unawaited(_recordingAmplitude?.cancel());
    unawaited(_recordingState?.cancel());
    final started = _recordingPath;
    final conversationId = _chat.id;
    final service = _service;

    final path = await _audioRecorder.stop() ?? started;
    if (path == null) return false;
    final waveform =
        decodeVoiceWaveform(capture?.finish()) ??
        await localChatVoiceWaveform(path) ??
        decodeVoiceWaveform(capture?.finish(minimumSamples: 1));
    return VoiceDraftStore.add(
      await service.getCurrentUserId() ?? '',
      conversationId,
      path: path,
      recorded: recorded,
      waveform: waveform,
    );
  }

  /// False when nothing was recording, or the part could not be kept.
  Future<bool> _pauseVoiceRecording({bool byItself = false}) async {
    if (!_isRecording || _finishingRecording) return false;
    _finishingRecording = true;
    var kept = false;
    var failure = currentL10n().theVoiceRecordingIsEmptyIf;
    try {
      kept = await _keepRecording();
    } catch (error) {
      debugPrint('CHAT: Could not stop the recorder: ${error.runtimeType}');
      failure = currentL10n().couldNotFinishVoiceRecording;
    } finally {
      _finishingRecording = false;
      _recordingEnded();
    }
    if (mounted) {
      setState(() => _pausedByItself = byItself);
      if (!kept) _showSnackBar(failure);
    }
    return kept;
  }

  void _recordingEnded() {
    _recordingAmplitude = null;
    _recordingState = null;
    _recordingPath = null;
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
    });
  }

  /// The chat is no longer on screen: another page, tab or app.
  void _pauseForLeaving() =>
      unawaited(_pauseVoiceRecording(byItself: true));

  Future<void> _pauseForCall() async {
    if (await phoneCallActive()) await _pauseVoiceRecording(byItself: true);
  }

  /// Deletes the whole voice message: what is being recorded and the draft.
  Future<void> _cancelVoiceRecording() async {
    if (_finishingRecording || _sendingVoice) return;
    if (_isRecording) {
      _finishingRecording = true;
      _recordingClock.stop();
      _recordingTimer?.cancel();
      _recordingWaveform = null;
      unawaited(_recordingAmplitude?.cancel());
      unawaited(_recordingState?.cancel());
      try {
        await _audioRecorder.cancel(); // also deletes the file
      } catch (error) {
        debugPrint('CHAT: Could not cancel recording: ${error.runtimeType}');
      } finally {
        _finishingRecording = false;
        _recordingEnded();
      }
    }
    if (_playingVoiceMessageLocalId == _voiceDraftPlayId) {
      await _stopVoicePlayback();
    }
    await VoiceDraftStore.forget(_chat.id);
    if (mounted) _showSnackBar(context.l10n.voiceRecordingDiscarded);
  }

  Future<void> _sendVoiceRecording() async {
    if (_sendingVoice) return;
    final reply = _replyingTo;
    setState(() => _sendingVoice = true);
    try {
      if (_isRecording && !await _pauseVoiceRecording()) return;
      if (_playingVoiceMessageLocalId == _voiceDraftPlayId) {
        await _stopVoicePlayback();
      }
      final draft = _voiceDraft;
      if (draft == null || !mounted) return;

      final bytes = await File(draft.path).readAsBytes();
      final duration = voiceNoteDuration(
        fromFile: parseM4aDuration(bytes),
        recorded: draft.duration,
      );
      final waveform = encodeVoiceWaveform(draft.waveform);
      final sent = await _sendAssetMessage(
        bytes: bytes,
        reply: reply,
        // The length travels in the name: the other phone shows it at once.
        fileName: voiceNoteFileName(
          DateTime.now(),
          duration,
          waveform: waveform,
        ),
        mimeType: 'audio/mp4',
        kind: ChatMessageKind.voice,
        duration: duration,
        voiceWaveform: waveform,
      );
      // It is a message now, with its own copy of the file.
      if (sent != null) await VoiceDraftStore.forget(_chat.id);
    } catch (e) {
      _showSnackBar(
        userMessageFor(e, fallback: currentL10n().couldNotSendTheVoiceMessage),
      );
    } finally {
      _sendingVoice = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stopVoicePlayback() async {
    if (_playingVoiceMessageLocalId == null) return;
    await _audioPlayer.stop();
    if (!mounted) return;
    _voicePositionNotifier.value = Duration.zero;
    setState(() {
      _playingVoiceMessageLocalId = null;
      _isVoicePlaying = false;
    });
  }

  /// Listening to the draft before sending it.
  Future<void> _toggleVoiceDraft() async {
    final draft = _voiceDraft;
    if (draft == null) return;
    final started = _playingVoiceMessageLocalId == _voiceDraftPlayId;
    final play = !(started && _isVoicePlaying);
    try {
      if (!started) await _stopVoicePlayback();
      if (!mounted) return;
      setState(() {
        _playingVoiceMessageLocalId = _voiceDraftPlayId;
        _isVoicePlaying = play;
      });
      if (!play) {
        await _audioPlayer.pause();
      } else if (started) {
        await _audioPlayer.resume();
      } else {
        await _audioPlayer.play(DeviceFileSource(draft.path));
        // The preview has no speed button.
        if (_audioPlayer.playbackRate != 1) {
          await _audioPlayer.setPlaybackRate(1);
        }
      }
    } catch (e) {
      _showVoicePlaybackFailure(e);
      if (mounted) await _stopVoicePlayback();
    }
  }

  Future<void> _toggleVoicePlayback(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final attachment = message.attachment;

    if (attachment == null) return;

    debugPrint(
      'CHAT_DIAG: voice playback toggle: localId=${message.localId} assetId=${attachment.assetId}',
    );

    if (_playingVoiceMessageLocalId == message.localId) {
      if (_isVoicePlaying) {
        await _audioPlayer.pause();
        if (mounted) {
          setState(() => _isVoicePlaying = false);
        }
      } else {
        await _audioPlayer.resume();
        // Keep the chosen speed after a pause (WhatsApp keeps it too).
        await _applyVoiceSpeed();
        if (mounted) {
          setState(() => _isVoicePlaying = true);
        }
      }
      return;
    }

    await _audioPlayer.stop();
    _voicePositionNotifier.value = Duration.zero;

    if (!mounted) return;

    setState(() {
      _playingVoiceMessageLocalId = message.localId;
      _isVoicePlaying = true;
    });

    final assetId = attachment.assetId.trim();

    if (assetId.startsWith('local_file:')) {
      final path = assetId.replaceFirst('local_file:', '');

      try {
        await _playDeviceAudioFile(message, path);
      } catch (e) {
        _showVoicePlaybackFailure(e);
        if (mounted) {
          _voicePositionNotifier.value = Duration.zero;
          setState(() {
            _playingVoiceMessageLocalId = null;
            _isVoicePlaying = false;
          });
        }
      }
      return;
    }

    if (assetId.isEmpty) {
      _voicePositionNotifier.value = Duration.zero;
      setState(() {
        _playingVoiceMessageLocalId = null;
        _isVoicePlaying = false;
      });
      _showSnackBar(context.l10n.voiceMessageIsStillPreparing);
      return;
    }

    try {
      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      final cachedPath = cached?.localPath;

      if (cachedPath != null && cachedPath.trim().isNotEmpty) {
        final file = File(cachedPath);

        if (await file.exists() && await file.length() > 0) {
          if (attachment.duration == null) {
            try {
              final bytes = await file.readAsBytes();
              final computed = parseM4aDuration(bytes);
              if (computed != null) {
                unawaited(
                  _service.messagesDao.updateMessageDuration(
                    message.localId,
                    computed.inMilliseconds,
                  ),
                );
                if (mounted) {
                  final index = _messages.indexWhere(
                    (item) => item.localId == message.localId,
                  );
                  if (index != -1) {
                    final current = _messages[index];
                    final currentAttachment = current.attachment;
                    if (currentAttachment != null) {
                      setState(() {
                        final updatedMessages = List<ChatMessage>.from(
                          _messages,
                        );
                        updatedMessages[index] = current.copyWith(
                          attachment: currentAttachment.copyWith(
                            duration: computed,
                          ),
                        );
                        _messages = _prepareMessages(updatedMessages);
                      });
                    }
                  }
                }
              }
            } catch (e) {
              debugPrint('CHAT_DIAG: playback duration parse failed: $e');
            }
          }

          await _playDeviceAudioFile(message, file.path);
          return;
        }
      }

      final downloaded = await _downloadAttachmentFile(message);
      await _playDeviceAudioFile(message, downloaded.localPath);
    } catch (e) {
      _showVoicePlaybackFailure(e);
      if (mounted) {
        _voicePositionNotifier.value = Duration.zero;
        setState(() {
          _playingVoiceMessageLocalId = null;
          _isVoicePlaying = false;
        });
      }
    }
  }

  Future<void> _seekVoice(Duration position) async {
    if (_playingVoiceMessageLocalId == null) return;
    _voicePositionNotifier.value = position;
    await _audioPlayer.seek(position);
  }

  Future<void> _playDeviceAudioFile(ChatMessage message, String path) async {
    unawaited(_decodeLocalPreview(message, path, isVideo: false));
    final file = File(path);

    if (!await file.exists()) {
      throw FileSystemException('Voice file does not exist.', path);
    }

    final length = await file.length();

    if (length <= 0) {
      throw FileSystemException('Voice file is empty.', path);
    }

    debugPrint('CHAT_DIAG: voice playback started: path=$path length=$length');
    await _audioPlayer.setVolume(1.0);
    await _audioPlayer.play(DeviceFileSource(file.path));
    await _applyVoiceSpeed();
  }

  /// Applies [_voiceSpeed] to the playing note. Only while it plays: on
  /// some Android versions setting the rate of a paused player starts it.
  Future<void> _applyVoiceSpeed() async {
    if (_voiceSpeed == 1.0 && _audioPlayer.playbackRate == 1.0) return;
    try {
      await _audioPlayer.setPlaybackRate(_voiceSpeed);
    } catch (_) {}
  }

  /// WhatsApp speeds: 1x → 1.5x → 2x → 1x. Kept for the next notes too.
  /// While paused it is only remembered, and applied on resume.
  void _cycleVoiceSpeed() {
    final next = _voiceSpeed == 1.0
        ? 1.5
        : _voiceSpeed == 1.5
        ? 2.0
        : 1.0;
    setState(() => _voiceSpeed = next);
    if (_isVoicePlaying) unawaited(_applyVoiceSpeed());
  }

  // ---------------------------------------------------------------------------
  // Scroll helpers (jump-to-latest button + floating day pill)
  // ---------------------------------------------------------------------------

  /// Whether the user is at (or close to) the newest message. Unknown
  /// (no list yet) counts as yes, so a first load lands at the bottom.
  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.pixels - position.minScrollExtent < 160;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _scheduleReadAck();
    final position = _scrollController.position;
    final distance = position.pixels - position.minScrollExtent;
    final nearBottom = distance < 160;
    final showJump = _hasNewer || distance > 320;
    if (_hasNewer && nearBottom) unawaited(_extendWindow(true));

    // Near the top of what is loaded: fetch the next older page before the
    // user reaches it.
    if (_hasOlder &&
        _olderInFlight == null &&
        position.maxScrollExtent - position.pixels <
            position.viewportDimension) {
      unawaited(_loadOlderPage());
    }

    if (nearBottom && _awayFromBottomAt != null) {
      _awayFromBottomAt = null;
    } else if (!nearBottom && _awayFromBottomAt == null) {
      _awayFromBottomAt = DateTime.now();
    }

    if (showJump != _showJumpToLatest) {
      setState(() => _showJumpToLatest = showJump);
    }
    // The rows still have their old places here: looked at once they moved.
    if (!_stickyCheckPending) {
      _stickyCheckPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _stickyCheckPending = false;
        if (mounted) _updateStickyDay();
      });
    }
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

  void _showVoicePlaybackFailure(Object error) {
    debugPrint('CHAT_DIAG: voice playback failed: $error');

    _showSnackBar(context.l10n.couldNotPlayVoiceMessageIf);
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

  Future<void> _openConversationManagement() async {
    if (_isOpeningManagement) return;
    _isOpeningManagement = true;

    try {
      final deleted = await Navigator.push(
        context,
        nexusPushRoute(
          (context) => ConversationManagementScreen(
            chat: _chat,
            currentUserRole: _myRole(),
            service: _service,
          ),
        ),
      );

      if (!mounted) return;

      if (deleted == true) {
        _leaveDeletedChat();
        return;
      }
      if (deleted == ConversationManagementScreen.openSearch) _openSearch();

      try {
        final updated = await _service.getConversation(_chat.id);

        if (!mounted) return;

        setState(() => _chat = updated);

        _resolveHeaderName();
        _loadHeaderPhoto();
      } catch (_) {}
    } finally {
      if (mounted) {
        _isOpeningManagement = false;
      }
    }
  }

  /// This conversation no longer exists: closes the side pane or removes the
  /// page, even with a selection or search open (Back closes those first).
  void _leaveDeletedChat() {
    _chatDeleted = true;
    final close = widget.onClose;
    if (close != null) {
      close();
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || route.isFirst) return;
    final navigator = Navigator.of(context);
    // Menus and dialogs opened over the chat go with it.
    navigator.popUntil((r) => r is! PopupRoute);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      // Its info page is on top and closes itself.
      navigator.removeRoute(route);
    }
  }

  ConversationRole _myRole() {
    for (final member in _chat.members) {
      if (member.userId == _currentUserId) return member.role;
    }

    return ConversationRole.member;
  }

  // ── Typing ──────────────────────────────────────────────────────────────

  String _lastComposerText = '';

  // ── Draft ───────────────────────────────────────────────────────────────

  String _draftAccount = '';
  Timer? _draftTimer;

  /// Whether the box changed since it opened: until then there is nothing
  /// to save (and a draft still loading must not be erased).
  bool _draftTouched = false;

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

  void _onComposerTextChanged() {
    final text = _messageController.text;
    if (text == _lastComposerText) return; // cursor moves only
    _lastComposerText = text;
    _draftTouched = true;
    _draftTimer?.cancel();
    if (text.isEmpty) {
      _saveDraft(); // sent or erased
    } else {
      _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
    }
    if (text.trim().isEmpty) {
      _service.stopTyping(_chat.id);
    } else {
      _service.notifyTyping(_chat.id);
    }
  }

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

  String _userName(String userId) {
    final member = _chat.members.where((m) => m.userId == userId).firstOrNull;
    if (member != null) {
      final name = _memberName(member).trim();
      if (name.isNotEmpty) return name;
    }
    final sender = _messages
        .where((m) => m.senderId == userId && m.senderName.trim().isNotEmpty)
        .lastOrNull;
    return sender?.senderName.trim() ?? context.l10n.unknownSender;
  }

  // ── Reactions ───────────────────────────────────────────────────────────

  final LayerLink _reactionLink = LayerLink();
  bool _reactionBarBelow = false;

  /// The list's margin on the end side, where my messages are.
  static const double _listEnd = 14;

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
          final start = target.isMe ? _listEnd : 0.0;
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

  // ── Forward ─────────────────────────────────────────────────────────────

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

  void _showSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!mounted) return;
    showNexusSnack(
      context,
      message,
      // Above the message box, so it never hides what is being typed. The
      // snack bar already clears the system bar that the box's height includes.
      bottomOffset: max(
        0.0,
        _composerHeight - MediaQuery.paddingOf(context).bottom - 8,
      ),
      duration: duration,
    );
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

  Uint8List? _inlineImageFor(ChatMessage message) {
    final assetId = message.attachment?.assetId.trim() ?? '';
    if (assetId.isNotEmpty) {
      return _inlineImageBytes[assetId] ??
          ChatMediaMemory.get(_currentUserId, assetId) ??
          _inlineImageBytes[message.localId];
    }
    return _inlineImageBytes[message.localId];
  }

  double _headerHeight = 70;
  double _composerHeight = 60;

  void _setComposerHeight(double height) {
    final difference = height - _composerHeight;
    if (difference == 0) return;
    final position = _scrollController.hasClients
        ? _scrollController.position
        : null;
    final offset = position?.pixels ?? 0;
    setState(() => _composerHeight = height);
    if (position == null || offset <= 0 || position.isScrollingNotifier.value) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          _scrollController.position != position ||
          position.isScrollingNotifier.value ||
          position.pixels != offset) {
        return;
      }
      position.jumpTo(
        (offset + difference).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final matches = _search.hits;
    final activeIndex = _search.index;
    final safeMatchIndex = activeIndex < 0 ? 0 : activeIndex;

    final selecting = _selectedMessageIds.isNotEmpty;
    return PopScope(
      canPop: !selecting && !_isSearchActive,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selectedMessageIds.isNotEmpty) {
          _clearMessageSelection();
        } else if (_isSearchActive) {
          _closeSearch();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: NexusBackdrop(
          child: Builder(
            builder: (context) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  _buildMessagesArea(),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: NexusChromeSize(
                      onHeightChanged: (height) {
                        if (_headerHeight != height) {
                          setState(() => _headerHeight = height);
                        }
                      },
                      // Solid bar with a hairline: messages scroll under it
                      // instead of showing through a fade.
                      child: DecoratedBox(
                        key: const ValueKey('chat-header-bar'),
                        decoration: BoxDecoration(
                          color: NexusScope.of(context).ground,
                          border: Border(
                            bottom: BorderSide(
                              color: NexusScope.of(context).glassBorder,
                            ),
                          ),
                        ),
                        child: SafeArea(
                          bottom: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Search takes the header's place: one row,
                              // one back arrow.
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                child: _isSearchActive && !selecting
                                    ? ConversationSearchBar(
                                        key: const ValueKey(
                                          'conversation-search',
                                        ),
                                        controller: _searchController,
                                        focusNode: _searchFocusNode,
                                        onChanged: _onSearchChanged,
                                        onClose: _closeSearch,
                                        // Disabled at either end: no wrap-around.
                                        onPrevious:
                                            canStepToOlderMatch(
                                              activeIndex,
                                              matches.length,
                                            )
                                            ? () => _moveSearchResult(-1)
                                            : null,
                                        onNext:
                                            canStepToNewerMatch(
                                              activeIndex,
                                              matches.length,
                                            )
                                            ? () => _moveSearchResult(1)
                                            : null,
                                        loading: _search.loading,
                                        onRetry: _search.failed
                                            ? _search.retry
                                            : null,
                                        matchCount: matches.length,
                                        currentMatchIndex: safeMatchIndex,
                                      )
                                    : KeyedSubtree(
                                        key: const ValueKey('chat-header'),
                                        child: _buildHeader(context),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_reactionTarget case final target?)
                    _anchoredReactionBar(context, target),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: NexusChromeSize(
                      onHeightChanged: _setComposerHeight,
                      // Solid with a hairline, like the header: no faded
                      // messages behind the message box.
                      child: DecoratedBox(
                        key: const ValueKey('chat-composer-bar'),
                        decoration: BoxDecoration(
                          color: NexusScope.of(context).ground,
                          border: Border(
                            top: BorderSide(
                              color: NexusScope.of(context).glassBorder,
                            ),
                          ),
                        ),
                        child: ExcludeFocus(
                          excluding: selecting,
                          child: IgnorePointer(
                            ignoring: selecting,
                            child: ExcludeSemantics(
                              excluding: selecting,
                              child: Opacity(
                                opacity: selecting ? .55 : 1,
                                child: ConversationComposer(
                                  controller: _messageController,
                                  focusNode: _messageFocusNode,
                                  replyingTo: _replyingTo,
                                  editing: _editing != null,
                                  editingText: _editing?.text ?? '',
                                  onCancelEdit: _endEdit,
                                  pendingOfflineCount: _pendingOfflineCount,
                                  isRecording: _isRecording,
                                  recordingDuration:
                                      _recordingDuration +
                                      (_voiceDraft?.duration ?? Duration.zero),
                                  voiceDraft: _sendingVoice ? null : _voiceDraft,
                                  voiceDraftPausedByItself: _pausedByItself,
                                  voiceDraftPlaying:
                                      _isVoicePlaying &&
                                      _playingVoiceMessageLocalId ==
                                          _voiceDraftPlayId,
                                  voiceDraftPosition:
                                      _playingVoiceMessageLocalId ==
                                          _voiceDraftPlayId
                                      ? _voicePositionNotifier
                                      : null,
                                  onPlayVoiceDraft: _toggleVoiceDraft,
                                  onPauseVoiceRecording: _pauseVoiceRecording,
                                  recordingLevels: _recordingLevels,
                                  onSendText: _sendTextMessage,
                                  onCancelReply: _cancelReply,
                                  onOpenReply: () {
                                    final reply = _replyingTo;
                                    if (reply != null) {
                                      unawaited(_jumpToRepliedMessage(reply));
                                    }
                                  },
                                  onRetryAll: _retryAllPending,
                                  onAttachmentPressed: _pickAndSendAttachment,
                                  onStickerPressed: _openStickers,
                                  onStartVoiceRecording: _startRecording,
                                  onCancelVoiceRecording: _cancelVoiceRecording,
                                  onSendVoiceRecording: _sendVoiceRecording,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // Measured, not the screen's width: on a wide screen the list is beside it.
  Widget _buildHeader(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _buildHeaderFor(context, constraints.maxWidth),
  );

  Widget _buildHeaderFor(BuildContext context, double width) {
    final p = NexusScope.of(context);
    final selecting = _selectedMessageIds.isNotEmpty;
    final actions = selecting
        ? _selectionActions(context, p, roomForCopy: width >= 356)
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
      return Padding(
        padding: EdgeInsets.only(top: _headerHeight, bottom: _composerHeight),
        child: _buildEmptyConversation(p),
      );
    }

    final highlightedLocalId = _currentHighlightedLocalId;
    final unseen = _unseenCount;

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
                  onSelect: () => _toggleMessageSelection(message),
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

              // The long-pressed message anchors the emoji bar.
              if (_reactionTarget?.localId == message.localId) {
                bubble = CompositedTransformTarget(
                  link: _reactionLink,
                  child: bubble,
                );
              }

              bubble = MessageEntrance(
                play: _entering.remove(message.localId),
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
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(14, 0, 14, _composerHeight + 6),
                  sliver: SliverToBoxAdapter(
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
                  padding: const EdgeInsetsDirectional.only(end: _listEnd),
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
                SliverToBoxAdapter(child: SizedBox(height: _headerHeight + 6)),
              ],
            );
          },
        ),
        // floating day pill while scrolling
        Positioned(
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
        // jump to the newest message
        Positioned(
          // The 44 circle sits in the middle of its 48 touch area.
          right: 12,
          bottom: _composerHeight + 10,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            scale: _showJumpToLatest ? 1 : 0,
            child: _jumpButton(p, unseen),
          ),
        ),
      ],
    );
  }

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

  late final Listenable _headerStatus = Listenable.merge([
    _service.connectionState,
    _service.typingTracker.typing,
  ]);

  /// Why messages are waiting, under the chat's name; null when connected.
  String? _connectionLabel(ChatConnectionState state) => switch (state) {
    ChatConnectionState.connecting ||
    ChatConnectionState.reconnecting => context.l10n.chatConnecting,
    ChatConnectionState.offline => context.l10n.chatWaitingForNetwork,
    ChatConnectionState.connected ||
    ChatConnectionState.disconnected ||
    ChatConnectionState.authRequired => null,
  };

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
}

class _DownloadedAttachmentFile {
  final WorkspaceAssetDownload info;
  final Uint8List bytes;
  final String localPath;

  const _DownloadedAttachmentFile({
    required this.info,
    required this.bytes,
    required this.localPath,
  });
}

bool _metadataLooksAudio(String mimeType, String fileName) {
  final mime = mimeType.toLowerCase().trim();
  final ext = _extensionOf(fileName);

  if (mime.startsWith('audio/')) return true;
  if (mime.contains('voice')) return true;

  return const {
    'm4a',
    'mp3',
    'wav',
    'aac',
    'ogg',
    'opus',
    'flac',
    'amr',
  }.contains(ext);
}

bool _attachmentLooksAudio(ChatAttachment attachment) {
  return _metadataLooksAudio(attachment.mimeType, attachment.fileName);
}

bool _attachmentLooksImage(ChatAttachment attachment) {
  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  if (mime.startsWith('image/')) return true;

  return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext);
}

String _extensionOf(String fileName) {
  final text = fileName.trim().toLowerCase();

  if (!text.contains('.')) return '';

  final ext = text.split('.').last.trim();

  if (ext.contains('/') || ext.contains('\\')) return '';

  return ext;
}

/// Where a chat attachment comes from (the paperclip chooser).
enum AttachmentSource { camera, gallery, document }

/// Whether a recorder [state] change means the recording was cut short by
/// the system (not by our own pause / send / cancel): the recorder paused or
/// stopped while the composer still shows it as recording.
@visibleForTesting
bool isRecordingInterruption(
  RecordState state, {
  required bool recording,
  required bool finishing,
}) {
  if (!recording || finishing) return false;
  return state == RecordState.pause || state == RecordState.stop;
}
