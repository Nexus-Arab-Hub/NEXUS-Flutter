import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import '../navigation/chat_route.dart';

import '../models/chat_models.dart';
import '../models/text_match.dart';
import '../local_storage/daos/message_search.dart';
import '../services/message_search_controller.dart';
import '../widgets/swipe_actions.dart';
import '../widgets/message_search_row.dart';
import '../services/chat_draft_store.dart';
import '../services/voice_draft_store.dart';
import '../services/chat_list_marks.dart';
import '../services/notification_service.dart';
import '../services/chat_service.dart';
import '../services/people_directory.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart' show PrivacySettingsStore;
import '../widgets/chat_list_item.dart';
import '../widgets/chat_theme.dart';
import '../widgets/conversation_avatar.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'notifications_screen.dart';
import 'chat_detail_screen.dart';
import 'conversation_management.dart';
import 'new_conversation_screen.dart';
import '../navigation/direct_chat_navigation.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';
import '../utils/user_messages.dart';
import '../widgets/typing_indicator.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.service, this.useParentBackdrop = false});

  final bool useParentBackdrop;

  /// Defaults to [ChatService.shared].
  final ChatService? service;

  /// A server refresh on returning to the list is skipped while the last
  /// one is younger than this: live frames keep the list current meanwhile.
  static const Duration refreshAfter = Duration(seconds: 60);

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatService _service = widget.service ?? ChatService.shared;
  late Future<ChatData> _chatDataFuture;
  final Map<String, Uint8List> _photos = {};

  /// One notifier per conversation row holding its avatar photo. A photo
  /// arriving updates only the rows that show it: a setState here rebuilt
  /// (and re-sorted) the whole list once per photo, mid-scroll.
  final Map<String, ValueNotifier<Uint8List?>> _rowPhotos = {};

  /// Created with the photo known now; later changes arrive through
  /// [_publishPhotos] (never set while a row is building).
  ValueNotifier<Uint8List?> _rowPhotoFor(ChatConversation chat) => _rowPhotos
      .putIfAbsent(chat.id, () => ValueNotifier<Uint8List?>(_photoFor(chat)));

  /// Tells the rows showing [userIds] that their photo changed.
  void _publishPhotos(Iterable<String> userIds) {
    if (!mounted) return;
    final changed = userIds.toSet();
    for (final chat in _liveConversations ?? const <ChatConversation>[]) {
      if (!chat.members.any((m) => changed.contains(m.userId))) continue;
      final notifier = _rowPhotos[chat.id];
      if (notifier == null) continue;
      final photo = _photoFor(chat);
      if (!identical(notifier.value, photo)) notifier.value = photo;
    }
  }

  final Set<String> _requestedPhotoChats = {};

  List<ChatConversation>? _liveConversations;
  StreamSubscription<Map<String, dynamic>>? _frameSubscription;
  StreamSubscription<String>? _avatarChangeSubscription;

  int _selectedFilter = 0;

  /// All / Unread / Groups, shown as chips under the search (they used
  /// to hide behind an unlabeled "tune" icon menu, N6).
  List<String> _filterLabels(BuildContext context) => [
    context.l10n.subTabAll,
    context.l10n.filterUnread,
    context.l10n.filterGroups,
  ];

  final TextEditingController _searchController = TextEditingController();

  /// Two panes (list + open conversation): any window from 960 wide, and a
  /// tablet from 720. A phone on its side is as wide as a small tablet but
  /// too short for two panes, so it keeps one.
  static bool _twoPanes(Size window) =>
      window.width >= 960 || (window.width >= 720 && window.shortestSide >= 600);

  /// The list gives way on a tablet, so the conversation keeps more than half.
  static double _listPaneWidth(double window) =>
      (window * .4).clamp(320.0, 380.0);
  bool _wide = false;

  /// The search box's field, focused by a tap anywhere in the box.
  final FocusNode _searchFocus = FocusNode();

  /// The "New chat" button shows its label until the list scrolls down.
  /// A notifier, so scrolling rebuilds the button only, never the list.
  final NexusFabScroll _fabExtended = NexusFabScroll();

  /// The chat whose swipe buttons are open.
  final ValueNotifier<String?> _openRow = ValueNotifier(null);

  /// The conversation open next to the list (two-pane layout only).
  ChatConversation? _openChat;

  /// True while the list shown is the saved (cached) copy because the
  /// server could not be reached.
  bool _offline = false;
  String _searchText = '';

  late final MessageSearchController _results;
  SearchTarget? _paneTarget;
  int _paneRequest = 0;
  bool _paneSearch = false;
  int _opening = 0;

  void _resultsChanged() {
    if (!mounted) return;
    if (_results.accountReset) {
      _opening++;
      _searchController.clear();
      _searchText = '';
      _paneTarget = null;
      _openChat = null;
    }
    setState(() {});
  }

  void _changeSearch(String value) {
    _opening++;
    _searchText = value.trim();
    _results.change(value);
  }

  Future<void> _openHit(MessageHit hit) async {
    final request = ++_opening;
    final target = (hit: hit, query: _results.query);
    try {
      final search = await _service.localSearch();
      final fresh = await search.resolve(target);
      if (!mounted || request != _opening) return;
      final chat = _liveConversations
          ?.where((c) => c.id == hit.conversationId)
          .firstOrNull;
      if (fresh == null || chat == null) {
        _results.refresh();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.searchUnavailable)));
        return;
      }
      _searchFocus.unfocus();
      await _openChatDetails(chat, target: target);
    } catch (_) {
      if (mounted && request == _opening) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotLoadMessages)),
        );
      }
    }
  }

  List<ChatUserSummary> _peopleMatches(List<ChatConversation> shown) {
    final q = _searchText.trim();
    if (q.isEmpty) return const [];
    return PeopleDirectory.filter(PeopleDirectory.instance.cached, q)
        // Someone whose chat is already listed above is not repeated.
        .where(
          (u) => ChatService.findDirectConversationWith(shown, u.id) == null,
        )
        .take(8)
        .toList();
  }

  Future<void> _messagePerson(ChatUserSummary person) async {
    await openDirectChat(
      context,
      userId: person.id,
      name: person.displayName,
      username: person.username,
      service: _service,
    );
    if (mounted) unawaited(_refreshAfterReturn());
  }

  String _currentUserId = '';

  /// Pinning reorders the list and an unread mark changes the filters.
  void _marksChanged() {
    if (mounted) setState(() {});
  }

  bool _isUnread(ChatConversation chat) =>
      chat.hasUnread || ChatListMarks.isMarkedUnread(chat.id);

  /// "🎤 Voice message · 0:05" for a paused one that was not sent.
  String? _voiceDraftLabel(String conversationId) {
    final draft = VoiceDraftStore.of(conversationId);
    return draft == null
        ? null
        : chatMediaPreviewLabel(
            null,
            forceVoice: true,
            duration: draft.duration,
          );
  }

  /// What every row redraws for: the read-receipt setting and drafts.
  final Listenable _rowSettings = Listenable.merge([
    PrivacySettingsStore.notifier,
    ChatDraftStore.drafts,
    VoiceDraftStore.drafts,
  ]);

  @override
  void initState() {
    super.initState();
    unawaited(
      _service.getCurrentUserId().then((id) {
        if (!mounted || id == null) return;
        setState(() => _currentUserId = id);
        unawaited(ChatDraftStore.ensureLoaded(id));
        unawaited(VoiceDraftStore.ensureLoaded(id));
        unawaited(ChatListMarks.ensureLoaded(id));
      }),
    );
    ChatListMarks.marks.addListener(_marksChanged);
    _results = MessageSearchController(_service)..addListener(_resultsChanged);
    _chatDataFuture = _loadChats();
    // The read-receipt setting decides whether a read last message shows
    // blue (read) or grey (delivered). Until it is loaded it counts as off,
    // so without this the list showed read messages grey until a chat was
    // opened. Cached copy first, then the server; the rows listen for it.
    unawaited(PrivacySettingsStore.ensureLoaded());
    _connectForLiveUpdates();
    _avatarChangeSubscription = UserAvatarCache.instance.changes.listen(
      _onAvatarChanged,
    );
  }

  @override
  void dispose() {
    ChatListMarks.marks.removeListener(_marksChanged);
    _frameSubscription?.cancel();
    _avatarChangeSubscription?.cancel();
    _results.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _fabExtended.dispose();
    _openRow.dispose();
    for (final notifier in _rowPhotos.values) {
      notifier.dispose();
    }
    super.dispose();
  }

  /// A peer's profile photo changed or was removed: show the new one.
  Future<void> _onAvatarChanged(String userId) async {
    final shown =
        _photos.containsKey(userId) ||
        (_liveConversations ?? const <ChatConversation>[]).any(
          (c) =>
              c.type == ChatType.direct &&
              c.members.any((m) => m.userId == userId),
        );
    if (!shown) return;
    final photo = await _service.fetchUserAvatarBytes(userId);
    if (!mounted) return;
    if (photo == null || photo.isEmpty) {
      _photos.remove(userId);
    } else {
      _photos[userId] = photo;
    }
    _publishPhotos([userId]);
  }

  Future<void> _connectForLiveUpdates() async {
    // Subscribe first: the frames stream outlives reconnects, so the list
    // keeps receiving live updates even if this first connect fails and the
    // connection manager recovers later.
    await _frameSubscription?.cancel();
    _frameSubscription = _service.frames.listen(_onFrame);
    await _service.ensureConnected();
  }

  /// [force]: always ask the server (Retry, pull-to-refresh, new chat).
  Future<ChatData> _loadChats({bool force = false}) async {
    // Render the local cache immediately (instant start, works offline),
    // then refresh from the server. If the server fetch fails while a
    // cache exists, the cached list itself is the result and no error UI
    // is shown.
    final cached = await _service.getCachedConversations();
    if (cached.isNotEmpty) {
      // Paint the cached list now: the builder would otherwise keep its
      // spinner until the server answers.
      if (mounted) {
        setState(() {
          _liveConversations = List<ChatConversation>.from(cached);
        });
      } else {
        _liveConversations = List<ChatConversation>.from(cached);
      }
      _publishUnreadIndicator();

      // The app shell refreshed the list moments ago (e.g. at start-up):
      // what SQLite holds is that answer, so don't ask again.
      final last = _service.lastChatsFetchAt;
      if (!force &&
          last != null &&
          DateTime.now().difference(last) < ChatScreen.refreshAfter) {
        _offline = false;
        return ChatData(conversations: cached);
      }
    }

    try {
      final data = await _service.fetchChats();
      _offline = false;
      _liveConversations = List<ChatConversation>.from(data.conversations);
      _publishUnreadIndicator();

      // Missed messages are caught up by the connection itself (on every
      // connect and on resume); the user can force it with pull-to-refresh.
      return data;
    } catch (e) {
      if (cached.isNotEmpty) {
        _offline = true;
        debugPrint(
          'CHAT_DIAG: chat list refresh failed — keeping cached list: $e',
        );
        return ChatData(conversations: cached);
      }
      rethrow;
    }
  }

  void _publishUnreadIndicator() {
    final conversations = _liveConversations;
    if (conversations == null) return;

    ChatUnreadIndicator.setHasUnread(
      conversations.any((conversation) => conversation.hasUnread),
    );
  }

  void _onFrame(Map<String, dynamic> frame) {
    final type = _service.frameType(frame);

    switch (type) {
      case 'PUSH_MESSAGE':
        unawaited(_handlePushMessagePreview(frame));
        break;
      case 'MESSAGE_DELETED':
        unawaited(_handleMessageDeletedPreview(frame));
        break;
      case 'CONVERSATION_SYNCED':
      case 'CONVERSATION_READ':
        final convId =
            (frame['conversation_id'] ??
                    frame['conversationId'] ??
                    _service.framePayload(frame)['conversation_id'] ??
                    '')
                .toString();
        if (convId.isNotEmpty) {
          unawaited(_refreshSingleConversationPreview(convId));
        }
        break;
      case 'CONVERSATION_DELETED':
      case 'CONVERSATION_UPDATED':
        unawaited(_refreshUnreadIndicatorFromServer());
        break;
      case 'MESSAGE_READ':
        unawaited(_refreshUnreadIndicatorFromDb());
        // A member read my message (or I read theirs elsewhere): the tick
        // and unread count come from what the service just stored.
        unawaited(_refreshPreviewForFrame(frame));
        break;
      case 'MESSAGE_DELIVERED':
      case 'MESSAGE_EDITED':
        unawaited(_refreshPreviewForFrame(frame));
        break;
      case 'SEND_ACK':
        unawaited(_refreshPreviewForSendAck(frame));
        break;
    }
  }

  /// Frames reach this screen only after their effects are stored, so the
  /// conversation's newest row already carries the new status.
  Future<void> _refreshPreviewForFrame(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);
    final convId =
        (frame['conversation_id'] ??
                frame['conversationId'] ??
                payload['conversation_id'] ??
                payload['conversationId'] ??
                '')
            .toString();
    if (convId.isEmpty) return;
    await _refreshSingleConversationPreview(convId);
  }

  /// SEND_ACK names the message, not the conversation: look it up.
  Future<void> _refreshPreviewForSendAck(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);
    final localId =
        (frame['local_id'] ??
                frame['localId'] ??
                payload['local_id'] ??
                payload['localId'] ??
                '')
            .toString();
    if (localId.isEmpty) return;
    final row = await _service.messagesDao.getMessageByLocalId(localId);
    if (row == null || row.conversationId.isEmpty) return;
    await _refreshSingleConversationPreview(row.conversationId);
  }

  /// DB-driven unread-dot refresh: works without a REST round-trip and
  /// therefore also while the network is down (a REST-only refresh silently
  /// kept a stale dot in that case).
  Future<void> _refreshUnreadIndicatorFromDb() async {
    try {
      final conversations = _liveConversations;
      if (conversations == null) return;

      final counts = await _service.getUnreadCounts([
        for (final chat in conversations) chat.id,
      ]);

      ChatUnreadIndicator.setHasUnread(counts.values.any((count) => count > 0));
    } catch (e) {
      debugPrint('CHAT_DIAG: DB unread indicator refresh failed: $e');
    }
  }

  Future<void> _refreshUnreadIndicatorFromServer() async {
    try {
      final data = await _service.fetchChats();

      if (!mounted) {
        ChatUnreadIndicator.setHasUnread(
          data.conversations.any((conversation) => conversation.hasUnread),
        );
        return;
      }

      setState(() {
        _liveConversations = List<ChatConversation>.from(data.conversations);
      });

      _publishUnreadIndicator();
    } catch (e) {
      debugPrint('CHAT_DIAG: unread indicator refresh failed: $e');
    }
  }

  Future<void> _handlePushMessagePreview(Map<String, dynamic> frame) async {
    final currentUserId = await _service.getCurrentUserId() ?? '';
    final incoming = _service.messageFromWs(
      frame,
      currentUserId: currentUserId,
    );

    if (incoming.conversationId.isEmpty) return;

    final list = _liveConversations;
    if (list != null &&
        !list.any((chat) => chat.id == incoming.conversationId)) {
      final cached = await _service.getCachedConversations();
      final conversation = cached
          .where((chat) => chat.id == incoming.conversationId)
          .firstOrNull;
      if (!mounted || conversation == null) return;
      final current = _liveConversations;
      if (current != null &&
          !current.any((chat) => chat.id == conversation.id)) {
        setState(() => _liveConversations = [conversation, ...current]);
        _publishUnreadIndicator();
      }
      return;
    }

    // Counted from the stored messages: adding one here counted a message
    // that arrived twice, or was read in the open chat, once too many.
    await _refreshSingleConversationPreview(incoming.conversationId);
  }

  Future<void> _handleMessageDeletedPreview(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);
    final convId =
        (frame['conversation_id'] ??
                frame['conversationId'] ??
                payload['conversation_id'] ??
                '')
            .toString();

    if (convId.isEmpty) return;

    await _refreshSingleConversationPreview(convId);
  }

  Future<void> _refreshSingleConversationPreview(String conversationId) async {
    // Indexed newest-row lookup: runs on every incoming message while the
    // list is open, so it must not read the conversation's whole history.
    final row = await _service.messagesDao.getLatestMessageForConversation(
      conversationId,
    );
    final unreadCounts = await _service.getUnreadCounts([conversationId]);
    final currentUserId = await _service.getCurrentUserId() ?? '';

    if (!mounted) return;

    final list = _liveConversations;
    if (list == null) return;
    final index = list.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;

    final current = list[index];
    final unread = unreadCounts[conversationId] ?? 0;
    final ChatConversation next;
    if (row == null) {
      next = current.copyWith(
        lastMessage: '',
        unreadCount: unread,
        lastMessageStatus: null,
      );
    } else {
      final preview = ChatMessage.fromRow(row, currentUserId: '').previewText;
      final timestamp =
          parseServerDateTime(row.createdAt) ??
          parseServerDateTime(row.updatedAt) ??
          current.timestamp;
      next = current.copyWith(
        lastMessage: preview,
        timestamp: timestamp,
        unreadCount: unread,
        lastMessageStatus: ChatConversation.lastMessageStatusFor(
          row,
          currentUserId,
        ),
        lastMessageSenderId: row.senderId,
      );
    }

    // Receipt frames arrive often: redraw only when the row changed.
    final unchanged =
        next.lastMessage == current.lastMessage &&
        next.timestamp == current.timestamp &&
        next.unreadCount == current.unreadCount &&
        next.lastMessageSenderId == current.lastMessageSenderId &&
        next.lastMessageStatus == current.lastMessageStatus;
    if (unchanged) return;

    setState(() => list[index] = next);

    _publishUnreadIndicator();
  }

  void _markConversationReadInList(String conversationId) {
    if (!mounted) return;

    setState(() {
      final list = _liveConversations;
      if (list == null) return;

      final index = list.indexWhere((c) => c.id == conversationId);
      if (index == -1) return;

      list[index] = list[index].copyWith(unreadCount: 0);
    });

    _publishUnreadIndicator();
  }

  Future<void> _prefetchPhotos(List<ChatConversation> conversations) async {
    final currentUserId = await _service.getCurrentUserId() ?? '';

    final userIds = <String>{
      for (final chat in conversations)
        // A group's avatar is a placeholder, never a member photo, so its
        // members' photos are not needed here.
        if (chat.type == ChatType.direct)
          for (final member in chat.members)
            if (member.userId.isNotEmpty &&
                member.userId != currentUserId &&
                !_photos.containsKey(member.userId))
              member.userId,
    };

    // Photos already in memory show in this frame, not after a round trip.
    final inMemory = <String, Uint8List>{
      for (final id in userIds)
        id: ?UserAvatarCache.instance.cachedPhotoFor(id),
    };
    if (inMemory.isNotEmpty && mounted) {
      _photos.addAll(inMemory);
      _publishPhotos(inMemory.keys);
    }

    // All at once: the shared cache answers from memory/disk without the
    // network, and concurrent requests for one user share one call.
    await Future.wait(
      userIds.map((userId) async {
        final bytes = await _service.fetchUserAvatarBytes(userId);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        if (identical(_photos[userId], bytes)) return;
        _photos[userId] = bytes;
        _publishPhotos([userId]);
      }),
    );
  }

  Uint8List? _photoFor(ChatConversation chat) => directChatPhoto(chat, _photos);

  void _retryLoad() {
    setState(() {
      _chatDataFuture = _loadChats(force: true);
    });
  }

  /// Pull-to-refresh: the user asked for everything to be checked, so the
  /// list is refetched and every conversation caught up.
  Future<void> _pullToRefresh() async {
    _retryLoad();
    try {
      await _chatDataFuture;
    } catch (_) {}
    unawaited(_service.syncActiveConversations());
  }

  /// Back from a conversation: the list stays on screen (no spinner, same
  /// scroll position) and is redrawn from SQLite, which already holds what
  /// happened there (messages, reads, deletions). The server is asked again
  /// only when the last refresh is old.
  Future<void> _refreshAfterReturn() async {
    _results.refresh();
    try {
      final local = await _service.getCachedConversations();
      if (!mounted) return;
      if (local.isNotEmpty || _liveConversations != null) {
        setState(() => _liveConversations = List<ChatConversation>.from(local));
        _publishUnreadIndicator();
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: local chat list refresh failed: $e');
    }

    final last = _service.lastChatsFetchAt;
    final stale =
        last == null ||
        DateTime.now().difference(last) >= ChatScreen.refreshAfter;
    if (stale && mounted) unawaited(_refreshUnreadIndicatorFromServer());
  }

  /// "typing…" for a direct chat, who is typing for a group, else null.
  String? _typingLabelFor(ChatConversation chat, List<String> userIds) {
    String nameOf(String id) {
      final member = chat.members.where((m) => m.userId == id).firstOrNull;
      if (member == null) return '';
      return member.displayName.trim().isNotEmpty
          ? member.displayName.trim()
          : member.username.trim();
    }

    return typingText(
      context,
      isGroup: chat.isGroup,
      names: [for (final id in userIds) nameOf(id)],
    );
  }

  /// Long press on a chat: pin, read or unread, info.
  Future<void> _showChatActions(ChatConversation chat) async {
    final l10n = context.l10n;
    final pinned = ChatListMarks.isPinned(chat.id);
    final unread = _isUnread(chat);
    final action = await showNexusActionSheet<Future<void> Function()>(
      context,
      title: chat.name.isEmpty ? l10n.conversation : chat.name,
      actions: [
        NexusSheetAction(
          value: () => ChatListMarks.setPinned(chat.id, !pinned),
          icon: pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
          label: pinned ? l10n.chatUnpin : l10n.chatPin,
        ),
        NexusSheetAction(
          value: () => unread
              ? _markRead(chat)
              : ChatListMarks.setUnread(chat.id, true),
          icon: unread
              ? Icons.mark_chat_read_outlined
              : Icons.mark_chat_unread_outlined,
          label: unread ? l10n.chatMarkRead : l10n.chatMarkUnread,
        ),
        NexusSheetAction(
          value: () => _openChatInfo(chat),
          icon: Icons.info_outline_rounded,
          label: l10n.conversationInfo,
        ),
      ],
    );
    if (mounted) await action?.call();
  }

  /// A swiped row's buttons: the first two actions of the long press.
  List<SwipeAction> _swipeActions(ChatConversation chat) {
    final l10n = context.l10n;
    final pinned = ChatListMarks.isPinned(chat.id);
    final unread = _isUnread(chat);
    return [
      SwipeAction(
        icon: unread
            ? Icons.mark_chat_read_outlined
            : Icons.mark_chat_unread_outlined,
        label: unread ? l10n.swipeRead : l10n.swipeUnread,
        semanticLabel: unread ? l10n.chatMarkRead : l10n.chatMarkUnread,
        onTap: () => unawaited(
          unread ? _markRead(chat) : ChatListMarks.setUnread(chat.id, true),
        ),
      ),
      SwipeAction(
        icon: pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
        label: pinned ? l10n.swipeUnpin : l10n.swipePin,
        semanticLabel: pinned ? l10n.chatUnpin : l10n.chatPin,
        primary: true,
        onTap: () => unawaited(ChatListMarks.setPinned(chat.id, !pinned)),
      ),
    ];
  }

  Future<void> _markRead(ChatConversation chat) async {
    unawaited(ChatListMarks.setUnread(chat.id, false));
    if (!chat.hasUnread) return;
    try {
      await _service.markAllRead(chat.id);
      unawaited(NotificationService.instance.cancelNotification(chat.id));
    } catch (e) {
      debugPrint('CHAT: could not mark as read: ${e.runtimeType}');
      if (mounted) showNexusSnack(context, context.l10n.somethingWentWrong);
    }
  }

  Future<void> _openChatInfo(ChatConversation chat) async {
    final result = await Navigator.push(
      context,
      nexusPushRoute(
        (context) => ConversationManagementScreen(
          chat: chat,
          currentUserRole:
              chat.members
                  .where((m) => m.userId == _currentUserId)
                  .firstOrNull
                  ?.role ??
              ConversationRole.member,
          service: _service,
        ),
      ),
    );
    if (!mounted) return;
    if (result == true && _openChat?.id == chat.id) {
      setState(() => _openChat = null);
    }
    if (result == ConversationManagementScreen.openSearch) {
      return _openChatDetails(chat, startSearch: true);
    }
    unawaited(_refreshAfterReturn());
  }

  Future<void> _openChatDetails(
    ChatConversation chat, {
    SearchTarget? target,
    bool startSearch = false,
  }) async {
    _opening++;
    if (target == null) _markConversationReadInList(chat.id);
    unawaited(ChatListMarks.setUnread(chat.id, false));

    // Desktop: the conversation opens beside the list, which stays put.
    if (_wide) {
      setState(() {
        _openChat = chat;
        _paneTarget = target;
        _paneSearch = startSearch;
        _paneRequest++;
      });
      return;
    }

    await Navigator.push(
      context,
      // Same service as the list, so both always show the same state.
      ChatRoute(
        builder: (context) => ChatDetailScreen(
          chat: chat,
          service: _service,
          searchTarget: target,
          startSearch: startSearch,
        ),
      ),
    );

    if (!mounted) return;

    unawaited(_refreshAfterReturn());
  }

  /// "New chat" opens the people picker straight away (no Direct / Group
  /// question first). A tapped person opens that direct chat; a created
  /// group is announced and opened.
  Future<void> _openNewConversation() async {
    final result = await Navigator.push<Object?>(
      context,
      nexusPushRoute<Object?>((context) => const NewConversationScreen()),
    );
    if (!mounted || result == null) return;

    if (result is NewChatPick) {
      await openDirectChat(
        context,
        userId: result.userId,
        name: result.name,
        username: result.username,
        service: _service,
      );
      if (mounted) unawaited(_refreshAfterReturn());
      return;
    }
    if (result is ChatConversation) {
      _retryLoad();
      if (result.type == ChatType.group) {
        showNexusSnack(context, context.l10n.groupCreated(result.name));
      }
      await _openChatDetails(result);
    }
  }

  List<ChatConversation> _applyFilters(List<ChatConversation> all) {
    var result = all;

    if (_searchText.isNotEmpty) {
      result = result
          .where(
            (c) => containsSearchMatch(c.name, _searchText),
          )
          .toList();
    }

    if (_selectedFilter == 1) {
      result = result.where(_isUnread).toList();
    } else if (_selectedFilter == 2) {
      result = result.where((c) => c.type == ChatType.group).toList();
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    // The extended shell body reports its tab bar as extra bottom padding.
    // The inner Scaffold already accounts for the device's safe area.
    final tabBarInset = math.max(
      0.0,
      MediaQuery.paddingOf(context).bottom -
          MediaQuery.viewPaddingOf(context).bottom,
    );
    final window = MediaQuery.sizeOf(context);
    final wide = _twoPanes(window);
    if (wide != _wide) {
      _wide = wide;
      // Back to one pane: the open chat is no longer on screen.
      if (!wide) _openChat = null;
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        enabled: !widget.useParentBackdrop,
        child: Builder(
          builder: (context) {
            final wide = _wide;
            final list = NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollStartNotification) {
                  _openRow.value = null;
                }
                return _fabExtended.onScroll(notification);
              },
              child: _buildListPane(context, tabBarInset),
            );
            if (!wide) return list;
            final p = NexusScope.of(context);
            final open = _openChat;
            final listWidth = _listPaneWidth(window.width);
            return Row(
              children: [
                SizedBox(
                  width: listWidth,
                  child: _pane(context, listWidth, list, atStart: true),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: ChatColors.barLine(p),
                ),
                Expanded(
                  child: _pane(
                    context,
                    window.width - listWidth - 1,
                    open == null
                      ? _noChatOpen(p)
                      : ChatDetailScreen(
                          key: ValueKey('pane-${open.id}'),
                          chat: open,
                          searchTarget: _paneTarget,
                          searchRequest: _paneRequest,
                          startSearch: _paneSearch,
                          service: _service,
                          onClose: () {
                            setState(() => _openChat = null);
                            unawaited(_refreshAfterReturn());
                          },
                        ),
                    atStart: false,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      // Out of the way of the results while searching.
      floatingActionButton: _wide || _searchText.isNotEmpty
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: 4 + tabBarInset),
              child: ValueListenableBuilder<bool>(
                valueListenable: _fabExtended,
                builder: (context, extended, _) => NexusFab(
                  icon: Icons.edit_outlined,
                  label: context.l10n.newChatFab,
                  semanticLabel: context.l10n.newConversation,
                  onPressed: _openNewConversation,
                  extended: extended,
                ),
              ),
            ),
    );
  }

  /// One of the two panes. What is inside sizes itself (bubbles, photos) by
  /// the pane, not the whole window, and keeps clear of the screen's cut-out
  /// only on its own outer edge.
  Widget _pane(
    BuildContext context,
    double width,
    Widget child, {
    required bool atStart,
  }) {
    final media = MediaQuery.of(context);
    final atLeft =
        atStart == (Directionality.of(context) == TextDirection.ltr);
    return MediaQuery(
      data: media
          .copyWith(size: Size(width, media.size.height))
          .removePadding(removeLeft: !atLeft, removeRight: atLeft),
      child: child,
    );
  }

  /// Right pane before any conversation is picked.
  Widget _noChatOpen(NexusPalette p) {
    return ColoredBox(
      color: ChatColors.canvas(p),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined, size: 40, color: p.ink3),
            const SizedBox(height: 12),
            Text(context.l10n.selectAConversation, style: NexusText.title(p)),
            const SizedBox(height: 6),
            Text(
              context.l10n.selectAConversationBody,
              textAlign: TextAlign.center,
              style: NexusText.small(p),
            ),
            const SizedBox(height: 16),
            NexusButton(
              label: context.l10n.newChatFab,
              leadingIcon: Icons.edit_outlined,
              compact: true,
              onPressed: _openNewConversation,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListPane(BuildContext context, double tabBarInset) {
    return SafeArea(
      bottom: false,
      child: Builder(
        builder: (context) {
          final p = NexusScope.of(context);
          return FutureBuilder<ChatData>(
            future: _chatDataFuture,
            builder: (context, snapshot) {
              final loading =
                  snapshot.connectionState == ConnectionState.waiting &&
                  _liveConversations == null;
              final failed = snapshot.hasError && _liveConversations == null;
              final all =
                  _liveConversations ?? snapshot.data?.conversations ?? [];
              final filtered = List<ChatConversation>.from(_applyFilters(all))
                ..sort((a, b) {
                  final pinned = ChatListMarks.isPinned(a.id);
                  if (pinned != ChatListMarks.isPinned(b.id)) {
                    return pinned ? -1 : 1;
                  }
                  return b.timestamp.compareTo(a.timestamp);
                });
              final searching = _searchText.isNotEmpty;
              final chats = {
                if (searching)
                  for (final c in all) c.id: c,
              };
              final hits = _results.hits
                  .where((h) => chats.containsKey(h.conversationId))
                  .toList();
              // Not when a chat has the name but the filter hides it.
              final nothingFound =
                  searching &&
                  hits.isEmpty &&
                  !_results.loading &&
                  !_results.failed &&
                  !_results.hasMore &&
                  !all.any((c) => containsSearchMatch(c.name, _searchText)) &&
                  _peopleMatches(filtered).isEmpty;
              final unreadTotal = all.fold<int>(
                0,
                (sum, c) => sum + c.unreadCount,
              );
              final people = loading || failed
                  ? const <ChatUserSummary>[]
                  : _peopleMatches(filtered);

              return RefreshIndicator(
                color: p.accent,
                onRefresh: _pullToRefresh,
                child: BackdropGroup(
                  child: CustomScrollView(
                    scrollCacheExtent: const ScrollCacheExtent.pixels(250),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            children: [
                              RiseIn(
                                offsetY: 8,
                                child: _header(p, unreadTotal),
                              ),
                              if (_offline && !failed) ...[
                                const SizedBox(height: 4),
                                _offlineLine(p),
                              ],
                            ],
                          ),
                        ),
                      ),
                      // Comes back as soon as the list is pulled down a
                      // little, from anywhere in it.
                      SliverFloatingHeader(
                        child: ColoredBox(
                          key: const ValueKey('chat-search-and-filters'),
                          color: p.ground,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                            child: Column(
                              children: [
                                RiseIn(
                                  delay: const Duration(milliseconds: 60),
                                  child: _searchRow(p),
                                ),
                                const SizedBox(height: 8),
                                _filterChips(p),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            children: [
                              if (loading)
                                const NexusListSkeleton.chats()
                              else if (failed)
                                NexusErrorCard(
                                  title: context.l10n.couldNotLoadChats,
                                  message: userMessageFor(
                                    snapshot.error!,
                                    fallback: context.l10n.somethingWentWrong,
                                  ),
                                  onRetry: _retryLoad,
                                )
                              else if (searching && filtered.isNotEmpty)
                                NexusSectionHeader(title: context.l10n.tabChats)
                              else if (!searching &&
                                  filtered.isEmpty &&
                                  people.isEmpty)
                                _emptyState(p, hasAny: all.isNotEmpty),
                            ],
                          ),
                        ),
                      ),
                      if (!loading && !failed && filtered.isNotEmpty)
                        SliverPadding(
                          // Rows pad 8 themselves: text lines up at 20.
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          sliver: SliverList.builder(
                            itemCount: filtered.length,
                            findChildIndexCallback: (key) {
                              final index = filtered.indexWhere(
                                (c) => ValueKey(c.id) == key,
                              );
                              return index < 0 ? null : index;
                            },
                            itemBuilder: (context, index) {
                              final chat = filtered[index];
                              if (!searching &&
                                  _requestedPhotoChats.add(chat.id)) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) {
                                    unawaited(_prefetchPhotos([chat]));
                                  }
                                });
                              }
                              // Keyed on the outermost widget, as
                              // findChildIndexCallback expects.
                              return ListenableBuilder(
                                key: ValueKey(chat.id),
                                listenable: _rowSettings,
                                builder: (context, _) =>
                                    ValueListenableBuilder<Uint8List?>(
                                      valueListenable: _rowPhotoFor(chat),
                                      builder: (context, photo, _) =>
                                          ValueListenableBuilder<
                                            Map<String, List<String>>
                                          >(
                                            valueListenable:
                                                _service.typingTracker.typing,
                                            builder: (context, typing, _) =>
                                                SwipeActions(
                                                  id: chat.id,
                                                  openId: _openRow,
                                                  actions: _swipeActions(chat),
                                                  child: ChatListItem(
                                                    chat: chat,
                                                    photo: photo,
                                                    readReceiptsEnabled:
                                                        PrivacySettingsStore
                                                            .readReceiptsEnabled,
                                                    selected:
                                                        _wide &&
                                                        _openChat?.id == chat.id,
                                                    typingLabel: _typingLabelFor(
                                                      chat,
                                                      typing[chat.id] ?? const [],
                                                    ),
                                                    // Not for the chat being
                                                    // written in beside it.
                                                    draft:
                                                        _wide &&
                                                            _openChat?.id ==
                                                                chat.id
                                                        ? null
                                                        : ChatDraftStore
                                                                  .drafts
                                                                  .value[chat
                                                                  .id] ??
                                                              _voiceDraftLabel(
                                                                chat.id,
                                                              ),
                                                    currentUserId: _currentUserId,
                                                    pinned:
                                                        ChatListMarks.isPinned(
                                                          chat.id,
                                                        ),
                                                    markedUnread:
                                                        ChatListMarks
                                                            .isMarkedUnread(
                                                              chat.id,
                                                            ),
                                                    onTap: () =>
                                                        _openChatDetails(chat),
                                                    onLongPress: () =>
                                                        _showChatActions(chat),
                                                  ),
                                                ),
                                          ),
                                    ),
                              );
                            },
                          ),
                        ),
                      if (people.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          sliver: SliverToBoxAdapter(
                            child: _peopleResults(p, people),
                          ),
                        ),
                      if (nothingFound && !loading && !failed)
                        SliverToBoxAdapter(child: _nothingFound(p))
                      else if (searching && !loading && !failed) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                            child: NexusSectionHeader(
                              title: context.l10n.searchMessages,
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: hits.length,
                          itemBuilder: (context, i) {
                            final hit = hits[i];
                            final chat = chats[hit.conversationId]!;
                            return MessageSearchRow(
                              key: ValueKey('hit-${hit.localId}'),
                              hit: hit,
                              chat: chat,
                              photo: directChatPhoto(chat, _photos),
                              onTap: () => _openHit(hit),
                            );
                          },
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: _results.loading
                                ? const LinearProgressIndicator()
                                : _results.failed
                                ? Column(
                                    children: [
                                      Text(
                                        context.l10n.couldNotLoadMessages,
                                        style: NexusText.small(p),
                                      ),
                                      TextButton(
                                        onPressed: _results.retry,
                                        child: Text(context.l10n.retry),
                                      ),
                                    ],
                                  )
                                : _results.hasMore
                                ? TextButton(
                                    onPressed: _results.more,
                                    child: Text(context.l10n.loadMore),
                                  )
                                : hits.isEmpty
                                ? Text(
                                    context.l10n.searchLocalEmpty,
                                    style: NexusText.small(p),
                                    textAlign: TextAlign.center,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ],
                      SliverToBoxAdapter(
                        // Room for the "New chat" button over the last row.
                        child: SizedBox(
                          height:
                              (_wide ? 16 : 88) +
                              MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _header(NexusPalette p, int unreadTotal) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // One word: with large text it shrinks to its line rather
                // than breaking in the middle.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.l10n.tabChats,
                    maxLines: 1,
                    style: AppTypography.asSerif(
                      TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.56,
                        height: 1.15,
                        color: p.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.l10n.unreadMessagesCount(unreadTotal),
                  style: NexusText.small(p),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (_wide) ...[
          IconButton(
            key: const ValueKey('chat-new-header'),
            tooltip: context.l10n.newConversation,
            onPressed: _openNewConversation,
            icon: Icon(Icons.edit_square, color: ChatColors.accent(p)),
          ),
          const SizedBox(width: 4),
        ],
        NexusBadgeIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: context.l10n.notifications,
          onPressed: () => Navigator.push(
            context,
            nexusPushRoute((context) => const NotificationsScreen()),
          ),
        ),
        const SizedBox(width: 10),
        // Same avatar as the Home and Workspaces headers.
        const CurrentUserAvatar(radius: 22),
      ],
    );
  }

  /// One small line under the title: the chats matter more than this.
  Widget _offlineLine(NexusPalette p) {
    final color = nexusToneColors(NexusTone.amber, p).fg;
    return Row(
      key: const ValueKey('chats-offline'),
      children: [
        Icon(Icons.wifi_off_rounded, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            context.l10n.youReOfflineShowingSavedChats,
            style: NexusText.cap(p).copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _searchRow(NexusPalette p) {
    return NexusSearchField(
      controller: _searchController,
      focusNode: _searchFocus,
      hint: context.l10n.searchConversations,
      onChanged: _changeSearch,
    );
  }

  /// Visible filters (recognition over recall). Selected = solid ink chip.
  /// All / Unread / Groups: the same segmented control as the Workspaces
  /// filter, across the full width. Every number is chats with something new.
  Widget _filterChips(NexusPalette p) {
    final all = _liveConversations ?? const <ChatConversation>[];
    return Semantics(
      container: true,
      label: context.l10n.chatFilters,
      child: NexusSegmentedTabs(
        key: const ValueKey('chat-filters'),
        labels: _filterLabels(context),
        counts: [
          // How many chats there are in all helps nobody: no number.
          0,
          all.where(_isUnread).length,
          all.where((c) => c.type == ChatType.group && _isUnread(c)).length,
        ],
        hideZeroCounts: true,
        selected: _selectedFilter,
        onChanged: (index) => setState(() => _selectedFilter = index),
      ),
    );
  }

  final Set<String> _requestedPeople = {};

  Future<void> _loadPeoplePhotos(List<String> userIds) async {
    final photos = await Future.wait([
      for (final id in userIds) _service.fetchUserAvatarBytes(id),
    ]);
    if (!mounted) return;
    final loaded = {
      for (final (i, bytes) in photos.indexed)
        if (bytes != null && bytes.isNotEmpty) userIds[i]: bytes,
    };
    if (loaded.isNotEmpty) setState(() => _photos.addAll(loaded));
  }

  /// "People" under the matching chats: tap (or the chat icon) starts or
  /// opens the direct chat with that person.
  Widget _peopleResults(NexusPalette p, List<ChatUserSummary> people) {
    final wanted = [
      for (final person in people)
        if (!_photos.containsKey(person.id) && _requestedPeople.add(person.id))
          person.id,
    ];
    if (wanted.isNotEmpty) unawaited(_loadPeoplePhotos(wanted));
    return Column(
      key: const ValueKey('chat-search-people'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusSectionHeader(title: context.l10n.peopleInChats),
        const SizedBox(height: 8),
        GlassSurface(
          padding: EdgeInsets.zero,
          shadow: false,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            child: Column(
              children: [
                for (var i = 0; i < people.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 66, color: p.glassBorder),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: ValueKey('chat-search-person-${people[i].id}'),
                      onTap: () => _messagePerson(people[i]),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          12,
                          10,
                          14,
                          10,
                        ),
                        child: Row(
                          children: [
                            NexusPersonAvatar(
                              initials: nexusInitials(people[i].displayName),
                              tone: nexusToneFor(people[i].id),
                              size: 42,
                              image: switch (_photos[people[i].id]) {
                                final photo? => Image.memory(
                                  photo,
                                  fit: BoxFit.cover,
                                  cacheWidth: 126,
                                ),
                                null => null,
                              },
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    people[i].displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NexusText.strong(p),
                                  ),
                                  if (people[i].roleHint.isNotEmpty)
                                    Text(
                                      people[i].roleHint,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NexusText.small(p),
                                    ),
                                ],
                              ),
                            ),
                            Tooltip(
                              message: context.l10n.messagePerson(
                                people[i].displayName,
                              ),
                              child: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 20,
                                color: p.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Empty list: a first-time user is invited to start a chat; a filter
  /// or search with no match offers the way back to everything.
  /// One answer for the whole search: no chat, person or message matched.
  Widget _nothingFound(NexusPalette p) => Padding(
    key: const ValueKey('search-nothing-found'),
    padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
    child: Column(
      children: [
        Icon(Icons.search_off_rounded, size: 32, color: p.ink3),
        const SizedBox(height: 10),
        Text(
          // Isolated: a word of the other direction leaves the quotes alone.
          context.l10n.searchNothingFound('\u2068$_searchText\u2069'),
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: NexusText.title(p),
        ),
        const SizedBox(height: 6),
        Text(
          context.l10n.searchNothingFoundBody,
          textAlign: TextAlign.center,
          style: NexusText.small(p),
        ),
      ],
    ),
  );

  Widget _emptyState(NexusPalette p, {required bool hasAny}) {
    final l10n = context.l10n;
    final filtered = _selectedFilter != 0 || _searchText.isNotEmpty;
    final String title;
    final String body;
    if (!hasAny && !filtered) {
      title = l10n.noChatsYetTitle;
      body = l10n.noChatsYetBody;
    } else if (_selectedFilter == 1 && _searchText.isEmpty) {
      title = l10n.noUnreadChats;
      body = '';
    } else {
      title = l10n.noConversationsFound;
      body = l10n.tryAnotherNameOrStartA;
    }
    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasAny ? Icons.search_off_rounded : Icons.forum_outlined,
              size: 30,
              color: p.ink3,
            ),
            const SizedBox(height: 10),
            ContentText(
              title,
              textAlign: TextAlign.center,
              style: NexusText.title(p),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              ContentText(
                body,
                textAlign: TextAlign.center,
                style: NexusText.small(p),
              ),
            ],
            const SizedBox(height: 16),
            if (filtered)
              NexusButton(
                label: l10n.clearFilters,
                tone: NexusButtonTone.soft,
                compact: true,
                onPressed: () => setState(() {
                  _selectedFilter = 0;
                  _searchController.clear();
                  _changeSearch('');
                }),
              )
            else
              NexusButton(
                label: l10n.startAChat,
                leadingIcon: Icons.edit_outlined,
                compact: true,
                onPressed: _openNewConversation,
              ),
          ],
        ),
      ),
    );
  }
}
