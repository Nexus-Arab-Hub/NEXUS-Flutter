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
import '../services/chat_recent_messages.dart';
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
import '../widgets/message_text_style.dart';
import '../widgets/selection_reaction_bar.dart';
import '../widgets/keyboard_panel.dart';
import '../widgets/message_entrance.dart';
import '../widgets/message_menu.dart';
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
import '../utils/open_file.dart';
import '../utils/video_details.dart';
import '../utils/attachment_picker.dart' show maxPickedAtOnce;
import 'chat_photo_review_screen.dart';
import '../widgets/typing_indicator.dart';

part 'chat_detail/attachments.dart';
part 'chat_detail/downloads.dart';
part 'chat_detail/history.dart';
part 'chat_detail/live_updates.dart';
part 'chat_detail/media_previews.dart';
part 'chat_detail/people.dart';
part 'chat_detail/reactions.dart';
part 'chat_detail/scrolling.dart';
part 'chat_detail/search.dart';
part 'chat_detail/selection.dart';
part 'chat_detail/sending.dart';
part 'chat_detail/view.dart';
part 'chat_detail/voice.dart';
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

  final TextEditingController _messageController = MessageTextController();
  final TextEditingController _searchController = TextEditingController();

  final FocusNode _messageFocusNode = FocusNode();

  /// The sticker and emoji panel is in the keyboard's place.
  final ValueNotifier<bool> _panelOpen = ValueNotifier(false);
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

  /// [_messages] are still what the chat showed last time: the phone's copy
  /// is being read and takes their place.
  bool _fromMemory = false;
  final int _memorySession = ChatRecentMessages.session;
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
  Duration get _recordingDuration => _recordingTime.value;
  set _recordingDuration(Duration value) => _recordingTime.value = value;

  // Small things that change while a chat is used. Each redraws only what
  // shows it: setState here would redraw every message on screen.
  final ValueNotifier<Duration> _recordingTime = ValueNotifier(Duration.zero);
  final ValueNotifier<double> _headerSize = ValueNotifier(70);
  final ValueNotifier<double> _composerSize = ValueNotifier(60);
  final ValueNotifier<bool> _jumpShown = ValueNotifier(false);
  final ValueNotifier<({String? day, bool visible})> _sticky = ValueNotifier((
    day: null,
    visible: false,
  ));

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
  bool get _showJumpToLatest => _jumpShown.value;
  set _showJumpToLatest(bool value) => _jumpShown.value = value;

  /// When the user scrolled away from the bottom; messages from others
  /// newer than this are counted on the jump button.
  DateTime? _awayFromBottomAt;

  /// Floating day pill ("Today", "Yesterday"…) while scrolling.
  String? get _stickyDay => _sticky.value.day;
  bool get _stickyVisible => _sticky.value.visible;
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
    _panelOpen.addListener(_panelToggled);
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
      _showRecentMessages();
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
    _updateScreenOnTop();
  }

  void _panelToggled() {
    if (mounted) setState(() {});
  }

  void _updateScreenOnTop() {
    // False under another screen (a photo, a sheet) or on a hidden tab. The
    // menu beside a message leaves the chat in view: a voice note plays on.
    _screenOnTop =
        ((ModalRoute.isCurrentOf(context) ?? true) || _messageMenuOpen) &&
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
    _keepRecentMessages();
    _readAckTimer?.cancel();
    _service.stopTyping(_chat.id);
    _messageController.dispose();
    _searchController.dispose();
    _messageFocusNode.dispose();
    _panelOpen.dispose();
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
    _recordingTime.dispose();
    _headerSize.dispose();
    _composerSize.dispose();
    _jumpShown.dispose();
    _sticky.dispose();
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

  /// Photos (by asset) that wait for a tap instead of downloading on this
  /// connection; see Profile > Media auto-download.
  final Set<String> _inlineImageOnTap = {};

  /// Videos and documents already looked at for auto-download, by asset,
  /// so a row built again doesn't start a second check.
  final Set<String> _autoDownloadChecked = {};

  /// Settings or the connection changed: rows decide again, so photos
  /// waiting for a tap load once Wi-Fi is back.
  void _autoDownloadRulesChanged() {
    if (!mounted) return;
    setState(() {
      _inlineImageOnTap.clear();
      _autoDownloadChecked.clear();
    });
  }

  /// Downloads in progress, by asset: a second request for the same file
  /// (tapping play while a voice note preloads) waits for the first one
  /// instead of downloading it again.
  final Map<String, Future<_DownloadedAttachmentFile>> _downloads = {};

  /// How far each streamed download (videos, large files) has got, for
  /// the video's bubble and the full-screen viewer.
  final ChatDownloadProgress _downloadProgress = ChatDownloadProgress();

  /// The highest message already reported as read from this screen.
  int _ackedReadSeq = 0;
  Timer? _readAckTimer;

  /// False until the privacy setting is known and the chat has opened at
  /// its first unread message.
  bool _mayAckRead = false;
  bool _screenOnTop = true;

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

  /// Automatic scrolls to the newest message still running (or about to
  /// start). Rows the list only passes through on the way are built, but
  /// must not each download their photo: see [_requestInlineImage].
  int _autoScrolls = 0;
  final Map<String, String> _deferredInlineImages = {};

  /// Messages just sent from here, or received at the end of the chat,
  /// whose row has not been built yet: that first build plays the entrance
  /// (see [MessageEntrance]).
  final Set<String> _entering = {};

  /// Since the last received message came in: of several arriving together
  /// only the first moves, the others are simply there.
  final Stopwatch _receivedEntrance = Stopwatch();
  DateTime? _lastSendTick;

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

  bool _pickingAttachment = false;

  static const _voiceDraftPlayId = 'voice-draft';

  void _voiceDraftChanged() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Scroll helpers (jump-to-latest button + floating day pill)
  // ---------------------------------------------------------------------------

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

    _showJumpToLatest = showJump;
    // The rows still have their old places here: looked at once they moved.
    if (!_stickyCheckPending) {
      _stickyCheckPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _stickyCheckPending = false;
        if (mounted) _updateStickyDay();
      });
    }
  }

  // ── Typing ──────────────────────────────────────────────────────────────

  String _lastComposerText = '';

  // ── Draft ───────────────────────────────────────────────────────────────

  String _draftAccount = '';
  Timer? _draftTimer;

  /// Whether the box changed since it opened: until then there is nothing
  /// to save (and a draft still loading must not be erased).
  bool _draftTouched = false;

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

  // ── Reactions ───────────────────────────────────────────────────────────

  /// The menu beside a message is open over the chat.
  bool _messageMenuOpen = false;

  /// The list's margin on the end side, where my messages are.
  static const double _listEnd = 14;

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

  double get _headerHeight => _headerSize.value;
  double get _composerHeight => _composerSize.value;

  void _setComposerHeight(double height) {
    final difference = height - _composerHeight;
    if (difference == 0) return;
    final position = _scrollController.hasClients
        ? _scrollController.position
        : null;
    final offset = position?.pixels ?? 0;
    _composerSize.value = height;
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
      canPop: !selecting && !_isSearchActive && !_panelOpen.value,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selectedMessageIds.isNotEmpty) {
          _clearMessageSelection();
        } else if (_isSearchActive) {
          _closeSearch();
        } else {
          _panelOpen.value = false;
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: NexusBackdrop(
          child: Builder(
            builder: (context) {
              return KeyboardPanelArea(
                open: _panelOpen,
                focusNode: _messageFocusNode,
                panel: (_) => StickerEmojiPanel(
                  composer: _messageController,
                  onSticker: (item) => unawaited(_sendSticker(item)),
                ),
                child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildMessagesArea(),
                  ?_selectionReactions(context),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: NexusChromeSize(
                      onHeightChanged: (height) => _headerSize.value = height,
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
                                child: ValueListenableBuilder<Duration>(
                                  valueListenable: _recordingTime,
                                  builder: (context, recorded, _) =>
                                      ConversationComposer(
                                        controller: _messageController,
                                        focusNode: _messageFocusNode,
                                        replyingTo: _replyingTo,
                                        editing: _editing != null,
                                        editingText: _editing?.text ?? '',
                                        onCancelEdit: _endEdit,
                                        pendingOfflineCount: _pendingOfflineCount,
                                        isRecording: _isRecording,
                                        recordingDuration:
                                            recorded +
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
                                        onStickerPressed: _toggleStickerPanel,
                                        panelOpen: _panelOpen.value,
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
                  ),
                ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  late final Listenable _headerStatus = Listenable.merge([
    _service.connectionState,
    _service.typingTracker.typing,
  ]);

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
