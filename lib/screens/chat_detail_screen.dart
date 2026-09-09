import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../widgets/conversation_composer.dart';
import '../widgets/conversation_message_bubble.dart';
import '../widgets/conversation_search_bar.dart';
import 'conversation_management.dart';
import 'profile_screen.dart';

class ChatDetailScreen extends StatefulWidget {
  final ChatConversation chat;

  const ChatDetailScreen({
    super.key,
    required this.chat,
  });

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  static const String _currentUserId = MockConversationMessages.currentUserId;
  static const String _currentUsername =
      MockConversationMessages.currentUsername;
  static const String _currentDisplayName =
      MockConversationMessages.currentDisplayName;

  final ChatService _service = LocalChatService();

  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  final FocusNode _messageFocusNode = FocusNode();
  final FocusNode _searchFocusNode = FocusNode();

  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _messageKeys = {};

  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  StreamSubscription<void>? _playerCompleteSubscription;
  Timer? _mockPlaybackTimer;
  Timer? _recordingTimer;

  List<ChatMessage> _messages = [];

  bool _isLoading = true;
  String? _errorMessage;

  bool _isSearchActive = false;
  String _searchText = '';
  int _currentMatchIndex = 0;

  ChatReplyPreview? _replyingTo;

  bool _isRecording = false;
  Duration _recordingDuration = Duration.zero;
  String? _recordingPath;

  String? _playingVoiceMessageLocalId;

  int _localMessageCounter = 0;

  @override
  void initState() {
    super.initState();

    _playerCompleteSubscription = _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() => _playingVoiceMessageLocalId = null);
      }
    });

    _loadMessages();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _searchController.dispose();
    _messageFocusNode.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();

    _mockPlaybackTimer?.cancel();
    _recordingTimer?.cancel();
    _playerCompleteSubscription?.cancel();

    if (_isRecording) {
      _audioRecorder.stop();
    }

    _audioRecorder.dispose();
    _audioPlayer.dispose();

    super.dispose();
  }

  Future<void> _loadMessages() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final messages = await _service.fetchConversationMessages(widget.chat);

      if (!mounted) return;

      setState(() {
        _messages = messages;
        _isLoading = false;
      });

      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = e is ChatServiceException
            ? e.message
            : 'Failed to load conversation messages.';
      });
    }
  }

  List<ChatMessage> get _matchedMessages {
    final query = _searchText.trim();

    if (query.isEmpty) {
      return const [];
    }

    return _messages.where((message) => message.matchesQuery(query)).toList();
  }

  String? get _currentHighlightedLocalId {
    final matches = _matchedMessages;

    if (_searchText.trim().isEmpty || matches.isEmpty) {
      return null;
    }

    final safeIndex = _currentMatchIndex.clamp(0, matches.length - 1).toInt();

    return matches[safeIndex].localId;
  }

  int get _pendingOfflineCount {
    return _messages.where((message) {
      return message.status == ChatMessageStatus.pending ||
          message.status == ChatMessageStatus.failed;
    }).length;
  }

  String _newLocalUuid() {
    _localMessageCounter++;

    final tail = (DateTime.now().microsecondsSinceEpoch + _localMessageCounter)
        .toRadixString(16)
        .padLeft(12, '0');

    return '7d041800-0000-4000-8000-${tail.substring(tail.length - 12)}';
  }

  String _newClientLabel(String prefix) {
    _localMessageCounter++;
    return 'local#$prefix${_localMessageCounter.toString().padLeft(4, '0')}';
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _openSearch() {
    setState(() => _isSearchActive = true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _closeSearch() {
    setState(() {
      _isSearchActive = false;
      _searchText = '';
      _currentMatchIndex = 0;
      _searchController.clear();
    });

    _messageFocusNode.unfocus();
    _searchFocusNode.unfocus();
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchText = value;
      _currentMatchIndex = 0;
    });

    _ensureCurrentSearchMatchVisible();
  }

  void _moveSearchResult(int delta) {
    final matches = _matchedMessages;

    if (matches.isEmpty) return;

    setState(() {
      _currentMatchIndex =
          (_currentMatchIndex + delta + matches.length) % matches.length;
    });

    _ensureCurrentSearchMatchVisible();
  }

  void _ensureCurrentSearchMatchVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final localId = _currentHighlightedLocalId;

      if (localId == null) return;

      final key = _messageKeys[localId];
      final context = key?.currentContext;

      if (context == null) return;

      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.35,
      );
    });
  }

  void _startReply(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    setState(() {
      _replyingTo = ChatReplyPreview.fromMessage(message);
    });

    _messageFocusNode.requestFocus();
  }

  void _cancelReply() {
    setState(() => _replyingTo = null);
  }

  void _sendTextMessage() {
    final text = _messageController.text.trim();

    if (text.isEmpty) return;

    final newMessage = ChatMessage(
      localId: _newLocalUuid(),
      clientLabel: _newClientLabel('reply_'),
      conversationId: widget.chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text: text,
      replyTo: _replyingTo,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    setState(() {
      _messages.add(newMessage);
      _messageController.clear();
      _replyingTo = null;
    });

    _scrollToBottom();
  }

  void _addMockAttachmentUpload() {
    if (_isRecording) return;

    final index = _localMessageCounter + 1;

    final attachmentMessage = ChatMessage(
      localId: _newLocalUuid(),
      clientLabel: _newClientLabel('att_'),
      conversationId: widget.chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.attachment,
      attachment: ChatAttachment(
        assetId: 'pending_upload_mock_$index',
        fileName: 'mock_attachment_$index.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 820000,
        uploadProgress: 0.36,
        uploadState: ChatUploadState.uploading,
      ),
      replyTo: _replyingTo,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    setState(() {
      _messages.add(attachmentMessage);
      _replyingTo = null;
    });

    _scrollToBottom();
  }

  Future<void> _startRecording() async {
    if (_isRecording) return;

    final status = await Permission.microphone.request();

    if (!status.isGranted) {
      _showSnackBar('Microphone permission is required to record voice.');
      return;
    }

    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    try {
      await _audioRecorder.start(
        const RecordConfig(),
        path: path,
      );
    } catch (e) {
      _showSnackBar('Could not start voice recording.');
      return;
    }

    if (!mounted) return;

    _recordingTimer?.cancel();

    setState(() {
      _recordingPath = path;
      _recordingDuration = Duration.zero;
      _isRecording = true;
    });

    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() {
        _recordingDuration += const Duration(seconds: 1);
      });
    });
  }

  Future<void> _cancelVoiceRecording() async {
    if (!_isRecording) return;

    try {
      await _audioRecorder.stop();
    } catch (_) {
      // Ignore recorder stop errors while cancelling.
    }

    if (!mounted) return;

    _recordingTimer?.cancel();

    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
      _recordingPath = null;
    });

    _showSnackBar('Voice recording discarded.');
  }

  Future<void> _sendVoiceRecording() async {
    if (!_isRecording) return;

    final pathBeforeStop = _recordingPath;
    final durationBeforeStop = _recordingDuration;

    String? stoppedPath;

    try {
      stoppedPath = await _audioRecorder.stop();
    } catch (_) {
      _showSnackBar('Could not finish voice recording.');
      return;
    }

    if (!mounted) return;

    _recordingTimer?.cancel();

    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
      _recordingPath = null;
    });

    final finalPath = stoppedPath ?? pathBeforeStop;

    if (finalPath == null || finalPath.trim().isEmpty) {
      _showSnackBar('No voice file was created.');
      return;
    }

    _addRecordedVoiceMessage(
      path: finalPath,
      duration: durationBeforeStop,
    );
  }

  void _addRecordedVoiceMessage({
    required String path,
    required Duration duration,
  }) {
    final safeDuration =
        duration.inSeconds <= 0 ? const Duration(seconds: 1) : duration;

    final voiceMessage = ChatMessage(
      localId: _newLocalUuid(),
      clientLabel: _newClientLabel('voice_'),
      conversationId: widget.chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.voice,
      text: '',
      attachment: ChatAttachment(
        // Local-only placeholder.
        // This is NOT the final backend asset_id.
        // After the Assets Service upload endpoint is provided,
        // this should be replaced by the returned asset_id.
        assetId: 'local_file:$path',
        fileName: path.split('/').last,
        mimeType: 'audio/mp4',
        sizeBytes: 0,
        uploadProgress: 0,
        uploadState: ChatUploadState.uploading,
        duration: safeDuration,
      ),
      replyTo: _replyingTo,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    setState(() {
      _messages.add(voiceMessage);
      _replyingTo = null;
    });

    _scrollToBottom();
    _prepareRecordedVoiceForFutureUpload(voiceMessage, path);
  }

  void _prepareRecordedVoiceForFutureUpload(
    ChatMessage message,
    String localFilePath,
  ) {
    final futureWsFrame = {
      'type': 'SEND_MESSAGE',
      'local_id': message.localId,
      'conversation_id': message.conversationId,
      'text': '',
      'asset_id': '<asset_id_from_assets_service>',
    };

    debugPrint('Voice recording staged locally: $localFilePath');
    debugPrint('Waiting for real Assets Service endpoint before upload.');
    debugPrint('Future WebSocket frame after upload: $futureWsFrame');

    _showSnackBar(
      'Voice recorded. Upload will be connected after the Assets endpoint is provided.',
    );
  }

  Future<void> _toggleVoicePlayback(ChatMessage message) async {
    final attachment = message.attachment;

    if (attachment == null) return;

    if (_playingVoiceMessageLocalId == message.localId) {
      _mockPlaybackTimer?.cancel();
      await _audioPlayer.stop();

      if (mounted) {
        setState(() => _playingVoiceMessageLocalId = null);
      }

      return;
    }

    _mockPlaybackTimer?.cancel();
    await _audioPlayer.stop();

    if (!mounted) return;

    setState(() => _playingVoiceMessageLocalId = message.localId);

    final assetId = attachment.assetId;

    if (assetId.startsWith('local_file:')) {
      final path = assetId.replaceFirst('local_file:', '');

      try {
        await _audioPlayer.play(DeviceFileSource(path));
      } catch (_) {
        if (mounted) {
          setState(() => _playingVoiceMessageLocalId = null);
        }
      }
    } else {
      _mockPlaybackTimer = Timer(
        attachment.duration ?? const Duration(seconds: 2),
        () {
          if (mounted) {
            setState(() => _playingVoiceMessageLocalId = null);
          }
        },
      );
    }
  }

  void _retryMessage(ChatMessage message) {
    final index = _messages.indexWhere(
      (item) => item.localId == message.localId,
    );

    if (index == -1) return;

    final attachment = message.attachment;

    final updatedAttachment = attachment?.copyWith(
      uploadState: attachment.uploadState == ChatUploadState.failed
          ? ChatUploadState.uploading
          : attachment.uploadState,
      uploadProgress: attachment.uploadState == ChatUploadState.failed
          ? 0
          : attachment.uploadProgress,
    );

    setState(() {
      _messages[index] = message.copyWith(
        status: ChatMessageStatus.pending,
        attachment: updatedAttachment,
      );
    });

    if (message.kind == ChatMessageKind.voice) {
      _showSnackBar(
        'Voice retry staged. Real upload will be connected after the Assets endpoint is provided.',
      );
    }
  }

  void _retryAllPending() {
    setState(() {
      _messages = _messages.map((message) {
        if (message.status != ChatMessageStatus.failed) {
          return message;
        }

        final attachment = message.attachment;

        return message.copyWith(
          status: ChatMessageStatus.pending,
          attachment: attachment?.copyWith(
            uploadState: attachment.uploadState == ChatUploadState.failed
                ? ChatUploadState.uploading
                : attachment.uploadState,
            uploadProgress: attachment.uploadState == ChatUploadState.failed
                ? 0
                : attachment.uploadProgress,
          ),
        );
      }).toList();
    });

    _showSnackBar(
      'Failed messages moved back to pending mock state.',
    );
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ProfileScreen(),
      ),
    );
  }

  void _openConversationManagement() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ConversationManagementScreen(
          chat: widget.chat,

          /// Mock role for UI testing.
          ///
          /// Change this value to test role-based UI:
          /// ConversationRole.admin
          /// ConversationRole.moderator
          /// ConversationRole.member
          currentUserRole: ConversationRole.admin,
        ),
      ),
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: kChatAccentColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matchedMessages;

    final safeMatchIndex = matches.isEmpty
        ? 0
        : _currentMatchIndex.clamp(0, matches.length - 1).toInt();

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 58,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: Color(0xFF1A1C1E),
            size: 22,
          ),
          onPressed: () => Navigator.maybePop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            _buildHeaderAvatar(),
            const SizedBox(width: 10),
            Expanded(
              child: _buildHeaderTitle(),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _openSearch,
            icon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF1A1C1E),
              size: 22,
            ),
            tooltip: 'Search conversation',
          ),
          IconButton(
            onPressed: _openConversationManagement,
            icon: const Icon(
              Icons.info_outline_rounded,
              color: Color(0xFF1A1C1E),
              size: 21,
            ),
            tooltip: 'Conversation information',
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14, left: 4),
            child: InkWell(
              onTap: _openProfile,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: kChatAccentColor,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: _isSearchActive
                ? ConversationSearchBar(
                    key: const ValueKey('conversation-search'),
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: _onSearchChanged,
                    onClose: _closeSearch,
                    onPrevious: () => _moveSearchResult(-1),
                    onNext: () => _moveSearchResult(1),
                    matchCount: matches.length,
                    currentMatchIndex: safeMatchIndex,
                  )
                : const SizedBox(
                    key: ValueKey('conversation-search-empty'),
                    height: 0,
                  ),
          ),
          Expanded(
            child: _buildMessagesArea(),
          ),
          ConversationComposer(
            controller: _messageController,
            focusNode: _messageFocusNode,
            replyingTo: _replyingTo,
            pendingOfflineCount: _pendingOfflineCount,
            isRecording: _isRecording,
            recordingDuration: _recordingDuration,
            onSendText: _sendTextMessage,
            onCancelReply: _cancelReply,
            onRetryAll: _retryAllPending,
            onAttachmentPressed: _addMockAttachmentUpload,
            onStartVoiceRecording: _startRecording,
            onCancelVoiceRecording: _cancelVoiceRecording,
            onSendVoiceRecording: _sendVoiceRecording,
          ),
        ],
      ),
    );
  }

  Widget _buildMessagesArea() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: kChatAccentColor,
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.wifi_off_rounded,
                color: Color(0xFF8C706F),
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF556066),
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadMessages,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kChatAccentColor,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_messages.isEmpty) {
      return const Center(
        child: Text(
          'No messages yet.',
          style: TextStyle(
            color: Color(0xFF838786),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }

    final highlightedLocalId = _currentHighlightedLocalId;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final message = _messages[index];

        final key = _messageKeys.putIfAbsent(
          message.localId,
          () => GlobalKey(),
        );

        return Container(
          key: key,
          child: ConversationMessageBubble(
            message: message,
            isHighlighted: highlightedLocalId == message.localId,
            searchQuery: _searchText,
            onDoubleTap: () => _startReply(message),
            onRetry: () => _retryMessage(message),
            onDownloadAttachment: () {},
            onPlayVoice: _toggleVoicePlayback,
            isPlayingVoice: _playingVoiceMessageLocalId == message.localId,
          ),
        );
      },
    );
  }

  Widget _buildHeaderTitle() {
    final subtitle = widget.chat.type == ChatType.group
        ? 'Group chat'
        : widget.chat.isOnline
            ? 'Online'
            : 'Offline';

    final subtitleColor =
        widget.chat.type == ChatType.direct && widget.chat.isOnline
            ? Colors.green.shade800
            : const Color(0xFF556066);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.chat.name.isEmpty ? 'Advanced Algorithms WG' : widget.chat.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: subtitleColor,
            fontWeight: FontWeight.w500,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderAvatar() {
    if (widget.chat.type == ChatType.group &&
        widget.chat.memberAvatars.isNotEmpty) {
      return SizedBox(
        width: 42,
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              child: _buildAvatarImage(
                widget.chat.memberAvatars[0],
                radius: 18,
              ),
            ),
            if (widget.chat.memberAvatars.length > 1)
              Positioned(
                left: 16,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFFAF9FC),
                      width: 2,
                    ),
                  ),
                  child: _buildAvatarImage(
                    widget.chat.memberAvatars[1],
                    radius: 18,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return _buildAvatarImage(widget.chat.avatarUrl, radius: 18);
  }

  Widget _buildAvatarImage(String path, {required double radius}) {
    if (path.trim().isEmpty) {
      return _avatarFallback(radius);
    }

    final size = radius * 2;

    if (path.startsWith('http://') || path.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          path,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return _avatarFallback(radius);
          },
        ),
      );
    }

    return ClipOval(
      child: Image.asset(
        path,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
        errorBuilder: (context, error, stackTrace) {
          return _avatarFallback(radius);
        },
      ),
    );
  }

  Widget _avatarFallback(double radius) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: const BoxDecoration(
        color: Color(0xFFD8E4EB),
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.person_rounded,
        color: kChatAccentColor,
        size: radius,
      ),
    );
  }
}