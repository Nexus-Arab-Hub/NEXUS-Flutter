import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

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
  final ChatService _service = ChatService();

  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  final FocusNode _messageFocusNode = FocusNode();
  final FocusNode _searchFocusNode = FocusNode();

  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _messageKeys = {};

  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  StreamSubscription<void>? _playerCompleteSubscription;
  StreamSubscription<Map<String, dynamic>>? _frameSubscription;
  Timer? _mockPlaybackTimer;
  Timer? _recordingTimer;

  List<ChatMessage> _messages = [];
  late ChatConversation _chat;

  String _currentUserId = '';
  final String _currentUsername = '';
  String _currentDisplayName = '';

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

  Uint8List? _headerPhoto;
  List<Uint8List> _headerMemberPhotos = [];

  @override
  void initState() {
    super.initState();
    _chat = widget.chat;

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
    _frameSubscription?.cancel();

    if (_isRecording) {
      _audioRecorder.stop();
    }

    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _service.dispose();

    super.dispose();
  }

  Future<void> _loadMessages() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      _currentUserId = await _service.getCurrentUserId() ?? '';
      if (_currentUserId.isNotEmpty) {
        final info = await _service.getUserPublicInfo(_currentUserId);
        _currentDisplayName = info.name ?? '';
      }

      try {
        _chat = await _service.getConversation(widget.chat.id);
      } catch (_) {
        _chat = widget.chat;
      }

      await _frameSubscription?.cancel();
      _frameSubscription = _service.frames.listen(_onFrame);

      final messages = await _service.fetchConversationMessages(_chat);

      if (!mounted) return;

      setState(() {
        _messages = messages;
        _isLoading = false;
      });

      _ackLatestRead();
      _scrollToBottom();
      _loadHeaderPhotos();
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

  void _onFrame(Map<String, dynamic> frame) {
    final type = (frame['type'] ?? '').toString();

    switch (type) {
      case 'SEND_ACK':
        _onSendAck(frame);
        break;
      case 'PUSH_MESSAGE':
        _onPushMessage(frame);
        break;
      case 'MESSAGE_DELETED':
        _onMessageDeleted(frame);
        break;
      case 'MESSAGE_DELIVERED':
        _onReceipt(frame, ChatMessageStatus.delivered);
        break;
      case 'MESSAGE_READ':
        _onReceipt(frame, ChatMessageStatus.read);
        break;
      case 'CONVERSATION_UPDATED':
        _onConversationUpdated(frame);
        break;
      case 'CONVERSATION_DELETED':
        _service.ackConversationUpdate(
          (frame['conversation_id'] ?? frame['conversationId'] ?? _chat.id)
              .toString(),
        );
        if (mounted) Navigator.maybePop(context);
        break;
      case 'ERROR':
        final message =
            (frame['message'] ?? frame['code'] ?? 'Chat error').toString();
        _showSnackBar(message);
        break;
    }
  }

  void _onSendAck(Map<String, dynamic> frame) {
    final localId = (frame['local_id'] ?? frame['localId'] ?? '').toString();
    final status = (frame['status'] ?? '').toString().toUpperCase();
    final seqId = parseSeqId(frame['seq_id'] ?? frame['seqId']);
    final errorCode = frame['error_code'] ?? frame['errorCode'];
    final failed = status == 'FAILED';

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

    debugPrint(
      '[CHAT_DIAG] ACK match success: local_id=$localId matched index=$index, new_status=${failed ? 'FAILED' : 'SENT'}, seq_id=$seqId',
    );

    setState(() {
      _messages[index] = _messages[index].copyWith(
        status: failed ? ChatMessageStatus.failed : ChatMessageStatus.sent,
        seqId: seqId ?? _messages[index].seqId,
      );
    });
  }

  void _onPushMessage(Map<String, dynamic> frame) {
    final incoming = _service.messageFromWs(
      frame,
      currentUserId: _currentUserId,
    );

    if (incoming.conversationId.isNotEmpty &&
        incoming.conversationId != _chat.id) {
      return;
    }

    final existing = _messages.indexWhere(
      (item) =>
          item.localId == incoming.localId ||
          (incoming.seqId != null && item.seqId == incoming.seqId),
    );

    if (existing != -1) {
      setState(() {
        _messages[existing] = _messages[existing].copyWith(
          seqId: incoming.seqId ?? _messages[existing].seqId,
          status: ChatMessageStatus.sent,
          text: (incoming.text ?? '').isEmpty
              ? _messages[existing].text
              : incoming.text,
        );
      });
    } else {
      setState(() {
        _messages.add(incoming);
      });
      _scrollToBottom();
      _resolveSenderName(incoming);
    }

    final seqId = incoming.seqId;
    if (seqId != null && !incoming.isMe) {
      _service.ackDelivery(conversationId: _chat.id, seqId: seqId);
      _service.ackRead(conversationId: _chat.id, lastReadSeqId: seqId);
    }
  }

  Future<void> _resolveSenderName(ChatMessage message) async {
    if (message.senderName.isNotEmpty || message.senderId.isEmpty) return;
    final names = await _service.getUserNamesBatch([message.senderId]);
    final name = names[message.senderId];
    if (!mounted || name == null || name.trim().isEmpty) return;

    setState(() {
      _messages = _messages
          .map(
            (item) => item.senderId == message.senderId
                ? item.copyWith(senderName: name)
                : item,
          )
          .toList();
    });
  }

  void _onMessageDeleted(Map<String, dynamic> frame) {
    final seqId = parseSeqId(frame['seq_id'] ?? frame['seqId']);
    if (seqId == null) return;

    setState(() {
      _messages = _messages.map((message) {
        if (message.seqId != seqId) return message;
        return message.copyWith(
          isDeleted: true,
          kind: ChatMessageKind.deleted,
          text: '',
        );
      }).toList();
    });

    _service.ackDelete(conversationId: _chat.id, seqId: seqId);
  }

  void _onReceipt(Map<String, dynamic> frame, ChatMessageStatus status) {
    final seqId = parseSeqId(frame['seq_id'] ?? frame['seqId']);
    if (seqId == null) return;

    setState(() {
      _messages = _messages.map((message) {
        if (!message.isMe || message.seqId == null || message.seqId! > seqId) {
          return message;
        }
        if (message.status == ChatMessageStatus.read) return message;
        if (status == ChatMessageStatus.delivered &&
            message.status == ChatMessageStatus.read) {
          return message;
        }
        return message.copyWith(status: status);
      }).toList();
    });
  }

  void _onConversationUpdated(Map<String, dynamic> frame) {
    try {
      final updated = ChatConversation.fromJson(frame);
      if (updated.id.isEmpty || updated.id != _chat.id) {
        _service.ackConversationUpdate(_chat.id);
        return;
      }
      setState(() => _chat = updated);
      _service.ackConversationUpdate(_chat.id);
      _loadHeaderPhotos();
    } catch (_) {
      _service.ackConversationUpdate(_chat.id);
    }
  }

  void _ackLatestRead() {
    var maxSeq = 0;
    for (final message in _messages) {
      final seq = message.seqId;
      if (seq != null && seq > maxSeq) maxSeq = seq;
    }
    if (maxSeq > 0) {
      _service.ackRead(conversationId: _chat.id, lastReadSeqId: maxSeq);
    }
  }

  Future<void> _loadHeaderPhotos() async {
    final ids = _chat.members
        .map((m) => m.userId)
        .where((id) => id.isNotEmpty && id != _currentUserId)
        .toList();

    if (ids.isEmpty) return;

    if (_chat.type == ChatType.direct) {
      final bytes = await _service.fetchUserAvatarBytes(ids.first);
      if (!mounted) return;
      setState(() => _headerPhoto = bytes);
      return;
    }

    final photos = <Uint8List>[];
    for (final id in ids.take(2)) {
      final bytes = await _service.fetchUserAvatarBytes(id);
      if (bytes != null && bytes.isNotEmpty) photos.add(bytes);
    }
    if (!mounted) return;
    setState(() => _headerMemberPhotos = photos);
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
      return message.status == ChatMessageStatus.pending;
    }).length;
  }

  String _newLocalUuid() {
    final random = math.Random.secure();
    final values = List<int>.generate(16, (i) => random.nextInt(256));
    // Set version to 4 (0100 in upper 4 bits)
    values[6] = (values[6] & 0x0f) | 0x40;
    // Set variant to RFC 4122 (10 in upper 2 bits)
    values[8] = (values[8] & 0x3f) | 0x80;

    final hex = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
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

  Future<void> _sendTextMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty) return;

    final reply = _replyingTo;

    final newMessage = ChatMessage(
      localId: _newLocalUuid(),
      clientLabel: _newClientLabel('reply_'),
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text: text,
      replyTo: reply,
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
      setState(() {
        _messages[index] = _messages[index].copyWith(
          status: ChatMessageStatus.failed,
        );
      });
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not send the message.',
      );
    }
  }

  void _addMockAttachmentUpload() {
    if (_isRecording) return;

    _showSnackBar(
      'File messages need an uploaded asset_id. Chat file upload is not wired yet.',
    );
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
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.voice,
      text: '',
      attachment: ChatAttachment(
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
    _showSnackBar(
      'Voice recorded. SEND_MESSAGE with asset_id will be connected after chat file upload is provided.',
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

  Future<void> _retryMessage(ChatMessage message) async {
    final index = _messages.indexWhere(
      (item) => item.localId == message.localId,
    );

    if (index == -1) return;

    if (message.kind != ChatMessageKind.text) {
      _showSnackBar(
        'Voice and files need an uploaded asset_id before they can be sent.',
      );
      return;
    }

    setState(() {
      _messages[index] = message.copyWith(status: ChatMessageStatus.pending);
    });

    debugPrint(
      '[CHAT_DIAG] Retrying SEND_MESSAGE: local_id=${message.localId}, conv_id=${_chat.id}',
    );

    try {
      await _service.sendTextMessage(
        localId: message.localId,
        conversationId: _chat.id,
        text: message.text ?? '',
        repliedToSeqId: message.replyTo?.seqId,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages[index] = _messages[index].copyWith(
          status: ChatMessageStatus.failed,
        );
      });
    }
  }

  Future<void> _retryAllPending() async {
    final failed = _messages
        .where(
          (message) =>
              message.status == ChatMessageStatus.failed &&
              message.kind == ChatMessageKind.text,
        )
        .toList();

    if (failed.isEmpty) return;

    setState(() {
      _messages = _messages.map((message) {
        if (message.status != ChatMessageStatus.failed ||
            message.kind != ChatMessageKind.text) {
          return message;
        }
        return message.copyWith(status: ChatMessageStatus.pending);
      }).toList();
    });

    try {
      await _service.sendBatch(
        failed
            .map(
              (message) => {
                'local_id': message.localId,
                'conversation_id': _chat.id,
                'text': message.text ?? '',
                if (message.replyTo?.seqId != null)
                  'replied_to_seq_id': message.replyTo!.seqId,
              },
            )
            .toList(),
      );
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not retry messages.',
      );
    }
  }

  Future<void> _openConversationManagement() async {
    final deleted = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ConversationManagementScreen(
          chat: _chat,
          currentUserRole: _myRole(),
        ),
      ),
    );

    if (!mounted) return;
    if (deleted == true) {
      Navigator.maybePop(context);
      return;
    }

    try {
      final updated = await _service.getConversation(_chat.id);
      if (!mounted) return;
      setState(() => _chat = updated);
      _loadHeaderPhotos();
    } catch (_) {}
  }

  ConversationRole _myRole() {
    for (final member in _chat.members) {
      if (member.userId == _currentUserId) return member.role;
    }
    return ConversationRole.member;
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
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              onPressed: _openConversationManagement,
              icon: const Icon(
                Icons.info_outline_rounded,
                color: Color(0xFF1A1C1E),
                size: 21,
              ),
              tooltip: 'Conversation information',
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
    final subtitle =
        _chat.type == ChatType.group ? 'Group chat' : 'Direct chat';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _chat.name.isEmpty ? 'Conversation' : _chat.name,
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
          style: const TextStyle(
            color: Color(0xFF556066),
            fontWeight: FontWeight.w500,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderAvatar() {
    if (_chat.type == ChatType.group && _headerMemberPhotos.isNotEmpty) {
      return SizedBox(
        width: 42,
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              child: _buildPhoto(_headerMemberPhotos[0], radius: 18),
            ),
            if (_headerMemberPhotos.length > 1)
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
                  child: _buildPhoto(_headerMemberPhotos[1], radius: 18),
                ),
              ),
          ],
        ),
      );
    }

    return _buildPhoto(_headerPhoto, radius: 18);
  }

  Widget _buildPhoto(Uint8List? bytes, {required double radius}) {
    final size = radius * 2;

    if (bytes != null && bytes.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _avatarFallback(size),
        ),
      );
    }

    return _avatarFallback(size);
  }

  Widget _avatarFallback(double size) {
    return ClipOval(
      child: Image.asset(
        'assets/images/avatar.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              color: Color(0xFFD8E4EB),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person_rounded,
              color: kChatAccentColor,
              size: size / 2,
            ),
          );
        },
      ),
    );
  }
}
