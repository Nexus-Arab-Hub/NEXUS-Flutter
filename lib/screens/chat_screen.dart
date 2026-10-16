import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../widgets/chat_list_item.dart';
import '../widgets/current_user_avatar.dart';
import 'chat_detail_screen.dart';
import 'new_conversation_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ChatService _service = ChatService.shared;
  late Future<ChatData> _chatDataFuture;
  final Map<String, Uint8List> _photos = {};

  List<ChatConversation>? _liveConversations;
  StreamSubscription<Map<String, dynamic>>? _frameSubscription;

  int _selectedFilter = 0;
  final List<String> _filters = ['All', 'Unread', 'Group'];

  final TextEditingController _searchController = TextEditingController();
  String _searchText = '';

  @override
  void initState() {
    super.initState();
    _chatDataFuture = _loadChats();
    _connectForLiveUpdates();
  }

  @override
  void dispose() {
    _frameSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _connectForLiveUpdates() async {
    // Subscribe first: the frames stream outlives reconnects, so the list
    // keeps receiving live updates even if this first connect fails and the
    // connection manager recovers later.
    await _frameSubscription?.cancel();
    _frameSubscription = _service.frames.listen(_onFrame);
    await _service.ensureConnected();
  }

  Future<ChatData> _loadChats() async {
    // Render the local cache immediately (instant start, works offline),
    // then refresh from the server. If the server fetch fails while a
    // cache exists, the cached list itself is the result and no error UI
    // is shown.
    final cached = await _service.getCachedConversations();
    if (cached.isNotEmpty) {
      _liveConversations = List<ChatConversation>.from(cached);
      _publishUnreadIndicator();
    }

    try {
      final data = await _service.fetchChats();
      _liveConversations = List<ChatConversation>.from(data.conversations);
      _publishUnreadIndicator();
      _prefetchPhotos(data.conversations);
      unawaited(_service.syncActiveConversations());
      return data;
    } catch (e) {
      if (cached.isNotEmpty) {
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
        final convId = (frame['conversation_id'] ??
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
        break;
    }
  }

  /// DB-driven unread-dot refresh: works without a REST round-trip and
  /// therefore also while the network is down (a REST-only refresh silently
  /// kept a stale dot in that case).
  Future<void> _refreshUnreadIndicatorFromDb() async {
    try {
      final conversations = _liveConversations;
      if (conversations == null) return;

      final counts = await _service.getUnreadCounts(
        [for (final chat in conversations) chat.id],
      );

      ChatUnreadIndicator.setHasUnread(
        counts.values.any((count) => count > 0),
      );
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
      _prefetchPhotos(data.conversations);
    } catch (e) {
      debugPrint('CHAT_DIAG: unread indicator refresh failed: $e');
    }
  }

  Future<void> _handlePushMessagePreview(Map<String, dynamic> frame) async {
    final currentUserId = await _service.getCurrentUserId() ?? '';
    final incoming = _service.messageFromWs(frame, currentUserId: currentUserId);

    if (incoming.conversationId.isEmpty) return;

    _patchConversationPreview(
      incoming.conversationId,
      previewText: incoming.previewText,
      timestamp: incoming.createdAt,
      incrementUnread: !incoming.isMe,
    );
  }

  Future<void> _handleMessageDeletedPreview(Map<String, dynamic> frame) async {
    final payload = _service.framePayload(frame);
    final convId = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            '')
        .toString();

    if (convId.isEmpty) return;

    await _refreshSingleConversationPreview(convId);
  }

  Future<void> _refreshSingleConversationPreview(String conversationId) async {
    final rows =
        await _service.messagesDao.getLatestMessagesForConversations([
      conversationId,
    ]);

    final row = rows[conversationId];
    final unreadCounts = await _service.getUnreadCounts([conversationId]);

    if (!mounted) return;

    setState(() {
      final list = _liveConversations;
      if (list == null) return;

      final index = list.indexWhere((c) => c.id == conversationId);
      if (index == -1) return;

      final unread = unreadCounts[conversationId] ?? 0;

      if (row == null) {
        list[index] = list[index].copyWith(
          lastMessage: '',
          unreadCount: unread,
        );
        return;
      }

      final preview = ChatMessage.fromRow(row, currentUserId: '').previewText;
      final timestamp = parseServerDateTime(row.createdAt) ??
          parseServerDateTime(row.updatedAt) ??
          list[index].timestamp;

      list[index] = list[index].copyWith(
        lastMessage: preview,
        timestamp: timestamp,
        unreadCount: unread,
      );
    });

    _publishUnreadIndicator();
  }

  void _patchConversationPreview(
    String conversationId, {
    required String previewText,
    required DateTime timestamp,
    bool incrementUnread = false,
  }) {
    if (!mounted) return;

    setState(() {
      final list = _liveConversations;
      if (list == null) return;

      final index = list.indexWhere((c) => c.id == conversationId);
      if (index == -1) return;

      list[index] = list[index].copyWith(
        lastMessage: previewText,
        timestamp: timestamp,
        unreadCount: incrementUnread
            ? list[index].unreadCount + 1
            : list[index].unreadCount,
      );
    });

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

    for (final chat in conversations) {
      for (final member in chat.members) {
        if (member.userId.isEmpty) continue;

        if (chat.type == ChatType.direct && member.userId == currentUserId) {
          continue;
        }

        if (_photos.containsKey(member.userId)) continue;

        final bytes = await _service.fetchUserAvatarBytes(member.userId);

        if (!mounted || bytes == null || bytes.isEmpty) continue;

        setState(() => _photos[member.userId] = bytes);
      }
    }
  }

  Uint8List? _photoFor(ChatConversation chat) {
    for (final member in chat.members) {
      if (!member.isMe && _photos.containsKey(member.userId)) {
        return _photos[member.userId];
      }
    }

    for (final member in chat.members) {
      if (_photos.containsKey(member.userId)) {
        return _photos[member.userId];
      }
    }

    return null;
  }

  void _retryLoad() {
    setState(() {
      _chatDataFuture = _loadChats();
    });
  }

  Future<void> _openChatDetails(ChatConversation chat) async {
    _markConversationReadInList(chat.id);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatDetailScreen(chat: chat),
      ),
    );

    if (!mounted) return;

    _retryLoad();
  }

  Future<void> _openNewConversation() async {
    final created = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const NewConversationScreen(),
      ),
    );

    if (!mounted) return;

    if (created != null) {
      _retryLoad();
    }
  }

  List<ChatConversation> _applyFilters(List<ChatConversation> all) {
    var result = all;

    if (_searchText.isNotEmpty) {
      result = result
          .where(
            (c) =>
                c.name.toLowerCase().contains(_searchText.toLowerCase()) ||
                c.lastMessage
                    .toLowerCase()
                    .contains(_searchText.toLowerCase()),
          )
          .toList();
    }

    if (_selectedFilter == 1) {
      result = result.where((c) => c.hasUnread).toList();
    } else if (_selectedFilter == 2) {
      result = result.where((c) => c.type == ChatType.group).toList();
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16.0, top: 12, bottom: 12),
          child: Image.asset('assets/images/logo.jpeg', fit: BoxFit.contain),
        ),
        title: const Text(
          'Chat',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: Color(0xFF1A1C1E),
            ),
            onPressed: () {},
          ),
          const Padding(
            padding: EdgeInsets.only(right: 16.0, left: 4.0),
            child: CurrentUserAvatar(radius: 18),
          ),
        ],
      ),
      body: FutureBuilder<ChatData>(
        future: _chatDataFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              _liveConversations == null) {
            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFF7D0418),
              ),
            );
          }

          if (snapshot.hasError && _liveConversations == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.wifi_off_rounded,
                      size: 40,
                      color: Color(0xFF8C706F),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.error is ChatServiceException
                          ? (snapshot.error as ChatServiceException).message
                          : 'Something went wrong.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF556066),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _retryLoad,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7D0418),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final all = _liveConversations ?? snapshot.data?.conversations ?? [];

          final filtered = List<ChatConversation>.from(_applyFilters(all))
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD8E4EB),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: Color(0xFF556066),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: (value) {
                                  setState(() => _searchText = value);
                                },
                                decoration: const InputDecoration(
                                  hintText: 'Search conversations...',
                                  hintStyle: TextStyle(
                                    color: Color(0xFF838786),
                                    fontSize: 13,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding:
                                      EdgeInsets.symmetric(vertical: 12),
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: Color(0xFF556066),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 34,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: _filters.length,
                        itemBuilder: (context, index) {
                          final isSelected = _selectedFilter == index;

                          return GestureDetector(
                            onTap: () {
                              setState(() => _selectedFilter = index);
                            },
                            child: Container(
                              margin: const EdgeInsets.only(right: 80),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFF7D0418)
                                    : const Color(0xFFD8E4EB),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _filters[index],
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : const Color.fromARGB(255, 81, 83, 82),
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              if (filtered.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      'No conversations found.',
                      style: TextStyle(color: Color(0xFF838786)),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  sliver: SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final c = filtered[index];

                      return ChatListItem(
                        chat: c,
                        photo: _photoFor(c),
                        onTap: () => _openChatDetails(c),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
      floatingActionButton: Tooltip(
        message: 'New Conversation',
        preferBelow: false,
        child: FloatingActionButton(
          onPressed: _openNewConversation,
          backgroundColor: const Color(0xFF7D0418),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.add_comment_rounded,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}