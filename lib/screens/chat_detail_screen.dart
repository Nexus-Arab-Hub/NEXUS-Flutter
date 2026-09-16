import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../local_storage/models/asset_cache_row.dart';
import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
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
  Timer? _recordingTimer;

  List<ChatMessage> _messages = [];
  late ChatConversation _chat;

  String _currentUserId = '';
  final String _currentUsername = '';
  String _currentDisplayName = '';

  Uint8List? _headerPhoto;
  final Map<String, Uint8List> _senderPhotos = {};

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
    _chat = widget.chat;

    _playerCompleteSubscription = _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() => _playingVoiceMessageLocalId = null);
      }
    });

      _audioPlayer.onPlayerStateChanged.listen((state) {
      debugPrint('VOICE PLAY STATE: $state');
    });
    _audioPlayer.onLog.listen((message) {
      debugPrint('VOICE PLAY LOG: $message');
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      debugPrint('VOICE PLAY COMPLETE');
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
      _isLoading = _messages.isEmpty;
      _errorMessage = null;
    });

    try {
      await PrivacySettingsStore.ensureLoaded();
      _currentUserId = await _service.getCurrentUserId() ?? '';
      if (_currentUserId.isNotEmpty) {
        final info = await _service.getUserPublicInfo(_currentUserId);
        _currentDisplayName = info.name ?? '';
        final myPhoto = await _service.fetchUserAvatarBytes(_currentUserId);
        if (myPhoto != null && myPhoto.isNotEmpty) {
          _senderPhotos[_currentUserId] = myPhoto;
        }
      }

      // Fast initial render from SQLite cache
      final initialCached = await _service.loadCachedMessages(widget.chat.id);
      if (initialCached.isNotEmpty && mounted) {
        setState(() {
          _messages = List<ChatMessage>.from(initialCached);
          _isLoading = false;
        });
        _loadSenderPhotos(initialCached);
        _scrollToBottom();
      }

      try {
        _chat = await _service.getConversation(widget.chat.id);
      } catch (_) {
        _chat = widget.chat;
      }

      await _resolveHeaderName();
      _loadHeaderPhoto();

      await _frameSubscription?.cancel();
      _frameSubscription = _service.frames.listen(_onFrame);

      final messages = await _service.fetchConversationMessages(_chat);
      // Ensure the messages list is mutable for later modifications
      _messages = List<ChatMessage>.from(_messages);

      if (!mounted) return;

      setState(() {
        _messages = List<ChatMessage>.from(messages);
        _isLoading = false;
      });

      _loadSenderPhotos(messages);
      _ackLatestRead();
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

    final bytes = await _service.fetchUserAvatarBytes(userId);
    if (!mounted) return;
    setState(() {
      _headerPhoto = (bytes == null || bytes.isEmpty) ? null : bytes;
    });
  }

  Future<void> _loadSenderPhotos(List<ChatMessage> messages) async {
    final ids = <String>{};
    for (final message in messages) {
      final id = message.senderId.trim();
      if (id.isEmpty || _senderPhotos.containsKey(id)) continue;
      ids.add(id);
    }

    for (final userId in ids) {
      final bytes = await _service.fetchUserAvatarBytes(userId);
      if (!mounted || bytes == null || bytes.isEmpty) continue;
      setState(() => _senderPhotos[userId] = bytes);
    }
  }

  void _onFrame(Map<String, dynamic> frame) {
    final type = (frame['type'] ?? '').toString().toUpperCase();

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
    final payload = _service.framePayload(frame);
    final localId = (frame['local_id'] ??
            frame['localId'] ??
            payload['local_id'] ??
            payload['localId'] ??
            '')
        .toString();
    final status = (frame['status'] ??
            frame['error_code'] ??
            frame['errorCode'] ??
            payload['status'] ??
            payload['error_code'] ??
            payload['errorCode'] ??
            '')
        .toString()
        .toUpperCase();
    final seqId = parseSeqId(
      frame['seq_id'] ?? frame['seqId'] ?? payload['seq_id'] ?? payload['seqId'],
    );
    final errorCode = frame['error_code'] ??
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
    var incomingStatus =
        failed ? ChatMessageStatus.failed : ChatMessageStatus.sent;

    // F1 UI fix: if SEND_ACK provides a seq_id, check watermarks from
    // ChatService to see if MESSAGE_DELIVERED or MESSAGE_READ already
    // arrived for this conversation. If so, advance the in-memory
    // status immediately (mirrors markMessageSent's watermark logic).
    if (!failed && seqId != null) {
      final readWm = _service.getReadWatermark(_chat.id);
      final deliveredWm = _service.getDeliveredWatermark(_chat.id);
      if (readWm != null && seqId <= readWm) {
        incomingStatus = ChatMessageStatus.read;
      } else if (deliveredWm != null && seqId <= deliveredWm) {
        incomingStatus = ChatMessageStatus.delivered;
      }
    }

    final resolvedStatus = mergeChatMessageStatus(current.status, incomingStatus);

    debugPrint(
      '[CHAT_DIAG] ACK match success: local_id=$localId matched index=$index, '
      'ack_status=${incomingStatus.name}, resolved_status=${resolvedStatus.name}, seq_id=$seqId',
    );

    setState(() {
      _messages[index] = current.copyWith(
        status: resolvedStatus,
        seqId: seqId ?? current.seqId,
      );
    });

    // Only surface a failure to the user if the FAILED ack actually took
    // effect. If the message had already advanced past PENDING via other
    // evidence (e.g. a PUSH_MESSAGE echo), the FAILED signal was stale/
    // incorrect and must not be shown as a delivery failure.
    if (failed && resolvedStatus == ChatMessageStatus.failed) {
      final code = (frame['error_code'] ??
              frame['errorCode'] ??
              payload['error_code'] ??
              payload['errorCode'] ??
              '')
          .toString();
      _showSnackBar(
        code.trim().isEmpty
            ? 'Could not send the message.'
            : 'Could not send the message ($code).',
      );
    } else if (failed) {
      debugPrint(
        '[CHAT_DIAG] Ignoring stale SEND_ACK FAILED for local_id=$localId: '
        'message already advanced to ${current.status.name}',
      );
    }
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
      final current = _messages[existing];
      final resolvedStatus =
          mergeChatMessageStatus(current.status, ChatMessageStatus.sent);
      setState(() {
        _messages[existing] = current.copyWith(
          seqId: current.seqId ?? incoming.seqId,
          status: resolvedStatus,
          text: (incoming.text ?? '').isEmpty ? current.text : incoming.text,
        );
      });
    } else {
      setState(() {
        _messages.add(incoming);
      });
      _scrollToBottom();
      _resolveSenderName(incoming);
      _loadSenderPhotos([incoming]);
    }

    // ACK_DELIVERY is now sent centrally from ChatService for every
    // incoming push, regardless of which screen (if any) is open — see
    // ChatService._handleIncomingFrame. This screen only needs to send
    // ACK_READ, since "read" is inherently tied to the message actually
    // being visible on screen right now.
    final seqId = incoming.seqId;
    if (seqId != null && !incoming.isMe) {
      _service.markConversationRead(_chat.id, seqId);

      if (_chat.type == ChatType.group || PrivacySettingsStore.readReceiptsEnabled) {
        _service.ackRead(conversationId: _chat.id, lastReadSeqId: seqId);
      }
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

  /// DELETE_ACK is now sent centrally from ChatService for every
  /// MESSAGE_DELETED frame, regardless of which screen (if any) is open —
  /// see ChatService._handleIncomingFrame, which also queues the ack if
  /// the socket is momentarily down. This screen therefore only updates
  /// its in-memory list; sending the ack here too would just double-send.
  void _onMessageDeleted(Map<String, dynamic> frame) {
    final payload = _service.framePayload(frame);
    final convId = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            payload['conversationId'] ??
            '')
        .toString();

    if (convId.isNotEmpty && convId != _chat.id) return;
    final seqId = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );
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
  }

  /// Deletes a message this user owns. The backend intentionally does NOT
  /// echo MESSAGE_DELETED back to the user who performed the deletion (it
  /// only broadcasts to the other members), so the deleter's own UI must
  /// update immediately rather than waiting for a push that will never
  /// arrive. Hard-deletes locally, matching the existing MESSAGE_DELETED
  /// handling for messages deleted by other members — no tombstone is
  /// kept.
  Future<void> _deleteMessage(ChatMessage message) async {
    final seqId = message.seqId;
    if (seqId == null) return;

    setState(() {
      _messages = _messages.map((item) {
        if (item.seqId != seqId) return item;
        return item.copyWith(
          isDeleted: true,
          kind: ChatMessageKind.deleted,
          text: '',
        );
      }).toList();
    });

    try {
      await _service.messagesDao.deleteMessagesBySeqIds(_chat.id, [seqId]);
    } catch (e) {
      debugPrint('CHAT_DIAG: local delete persistence failed: $e');
    }

    try {
      _service.deleteMessage(conversationId: _chat.id, seqId: seqId);
    } catch (e) {
      debugPrint('CHAT_DIAG: DELETE_MESSAGE send failed: $e');
      if (mounted) _showSnackBar('Could not delete the message.');
    }
  }

  void _onReceipt(Map<String, dynamic> frame, ChatMessageStatus status) {
    final payload = _service.framePayload(frame);
    final convId = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            payload['conversationId'] ??
            '')
        .toString();

    if (convId.isNotEmpty && convId != _chat.id) return;

    final seqId = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );
    if (seqId == null) return;

    setState(() {
      _messages = _messages.map((message) {
        if (!message.isMe ||
            message.seqId == null ||
            message.seqId! > seqId) {
          return message;
        }

        return message.copyWith(
          status: mergeChatMessageStatus(message.status, status),
        );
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
      _resolveHeaderName();
      _loadHeaderPhoto();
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
  if (maxSeq == 0) return;

  _service.markConversationRead(_chat.id, maxSeq);

  if (_chat.type == ChatType.group || PrivacySettingsStore.readReceiptsEnabled) {
    _service.ackRead(conversationId: _chat.id, lastReadSeqId: maxSeq);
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
      return message.status == ChatMessageStatus.pending;
    }).length;
  }

  String _newLocalUuid() {
    final random = Random.secure();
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
      senderAvatar: '',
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

  Future<void> _pickAndSendAttachment() async {
    if (_isRecording) return;

    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    List<int>? bytes = file.bytes;
    if ((bytes == null || bytes.isEmpty) && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar('Could not read the file.');
      return;
    }

    await _sendAssetMessage(
      bytes: bytes,
      fileName: file.name,
      mimeType: WorkspaceService.mimeFor(file.name, file.extension),
      kind: ChatMessageKind.attachment,
    );
  }

  Future<void> _sendAssetMessage({
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required ChatMessageKind kind,
    Duration? duration,
  }) async {
    final reply = _replyingTo;
    final localId = _newLocalUuid();
    final mime = mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : mimeType.trim();

    final pending = ChatMessage(
      localId: localId,
      clientLabel: _newClientLabel(kind == ChatMessageKind.voice ? 'voice_' : 'file_'),
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: '',
      isMe: true,
      kind: kind,
      text: '',
      attachment: ChatAttachment(
        assetId: '',
        fileName: fileName,
        mimeType: mime,
        sizeBytes: bytes.length,
        uploadProgress: 0,
        uploadState: ChatUploadState.uploading,
        duration: duration,
      ),
      replyTo: reply,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    setState(() {
      _messages.add(pending);
      _replyingTo = null;
    });
    _scrollToBottom();

    final index = _messages.indexWhere((item) => item.localId == localId);

    try {
      final uploaded = await _service.uploadConversationAsset(
        conversationId: _chat.id,
        ownerId: _currentUserId,
        fileName: fileName,
        mimeType: mime,
        bytes: bytes,
      );

      if (!mounted) return;
      if (index != -1) {
        setState(() {
          _messages[index] = _messages[index].copyWith(
            attachment: uploaded.copyWith(
              duration: duration,
              uploadState: ChatUploadState.uploaded,
              uploadProgress: 1,
            ),
          );
        });
      }

      await _service.sendTextMessage(
        localId: localId,
        conversationId: _chat.id,
        text: fileName.trim().isNotEmpty ? fileName.trim() : 'Attachment',
        assetId: uploaded.assetId,
        repliedToSeqId: reply?.seqId,
      );
    } catch (e) {
      if (!mounted) return;
      final failIndex = _messages.indexWhere((item) => item.localId == localId);
      if (failIndex == -1) return;
      setState(() {
        final current = _messages[failIndex];
        _messages[failIndex] = current.copyWith(
          status: ChatMessageStatus.failed,
          attachment: current.attachment?.copyWith(
            uploadState: ChatUploadState.failed,
          ),
        );
      });
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not send the file.',
      );
    }
  }

  Future<void> _downloadAttachment(ChatMessage message) async {
    final attachment = message.attachment;
    if (attachment == null) return;

    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return;

    try {
      final cachedAsset = await _service.assetCacheDao.getAssetCache(assetId);
      if (cachedAsset != null &&
          cachedAsset.localPath != null &&
          cachedAsset.downloadState == 'DOWNLOADED') {
        final localFile = File(cachedAsset.localPath!);
        if (await localFile.exists()) {
          _showSnackBar('File is already downloaded.');
          return;
        }
      }

      await _service.assetCacheDao.markDownloading(assetId);

      final info = await _service.downloadConversationAsset(
        conversationId: _chat.id,
        assetId: assetId,
        seqId: message.seqId,
      );
      final bytes = await _service.fetchPresignedBytes(info.url);

      final dir = await getApplicationDocumentsDirectory();
      final sanitizedFileName = info.fileName.trim().isEmpty
          ? '$assetId.bin'
          : info.fileName.trim();
      final filePath = '${dir.path}/$sanitizedFileName';
      final file = File(filePath);
      await file.writeAsBytes(bytes);

      await _service.assetCacheDao.upsertAssetMetadata(
        AssetCacheRow(
          assetId: assetId,
          fileName: info.fileName,
          mimeType: info.fileType,
          sizeBytes: info.sizeBytes,
          fetchedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
      await _service.assetCacheDao.markDownloaded(assetId, filePath);

      _showSnackBar(
        info.fileName.trim().isEmpty
            ? 'File downloaded.'
            : 'Downloaded ${info.fileName}.',
      );
    } catch (e) {
      await _service.assetCacheDao.markFailed(assetId);
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not download the file.',
      );
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording) return;

    final status = await Permission.microphone.request();

    if (!status.isGranted) {
      _showSnackBar('Microphone permission is required to record voice.');
      return;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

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

    final safeDuration = durationBeforeStop.inSeconds <= 0
        ? const Duration(seconds: 1)
        : durationBeforeStop;

    try {
      final bytes = await File(finalPath).readAsBytes();
      await _sendAssetMessage(
        bytes: bytes,
        fileName: finalPath.split('/').last,
        mimeType: 'audio/mp4',
        kind: ChatMessageKind.voice,
        duration: safeDuration,
      );
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not send the voice message.',
      );
    }
  }

  Future<void> _toggleVoicePlayback(ChatMessage message) async {
    final attachment = message.attachment;

    if (attachment == null) return;

    if (_playingVoiceMessageLocalId == message.localId) {
      await _audioPlayer.stop();

      if (mounted) {
        setState(() => _playingVoiceMessageLocalId = null);
      }

      return;
    }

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
      return;
    }

    try {
      final info = await _service.downloadConversationAsset(
        conversationId: _chat.id,
        assetId: assetId,
        seqId: message.seqId,
      );
      final bytes = await _service.fetchPresignedBytes(info.url);
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${message.localId}.m4a';
      await File(path).writeAsBytes(bytes, flush: true);
      await _audioPlayer.play(DeviceFileSource(path));
    } catch (_) {
      if (mounted) {
        setState(() => _playingVoiceMessageLocalId = null);
      }
    }
  }

  Future<void> _retryMessage(ChatMessage message) async {
    final index = _messages.indexWhere(
      (item) => item.localId == message.localId,
    );

    if (index == -1) return;

    final assetId = message.attachment?.assetId.trim() ?? '';
    if (message.kind != ChatMessageKind.text &&
        (assetId.isEmpty || assetId.startsWith('local_file:'))) {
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
        assetId: assetId.isEmpty || assetId.startsWith('local_file:')
            ? null
            : assetId,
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
    final pendingOrFailed = _messages
        .where(
          (message) =>
              message.isMe &&
              message.seqId == null &&
              (message.status == ChatMessageStatus.pending ||
                  message.status == ChatMessageStatus.failed),
        )
        .toList();

    if (pendingOrFailed.isEmpty) return;

    setState(() {
      _messages = _messages.map((message) {
        if (!pendingOrFailed.any((m) => m.localId == message.localId)) {
          return message;
        }
        return message.copyWith(status: ChatMessageStatus.pending);
      }).toList();
    });

    for (final message in pendingOrFailed) {
      final assetId = message.attachment?.assetId.trim() ?? '';
      if (message.kind != ChatMessageKind.text &&
          (assetId.isEmpty || assetId.startsWith('local_file:'))) {
        continue;
      }

      debugPrint(
        '[CHAT_DIAG] Retrying message: local_id=${message.localId}, conv_id=${_chat.id}',
      );

      try {
        await _service.sendTextMessage(
          localId: message.localId,
          conversationId: _chat.id,
          text: message.text ?? '',
          assetId: assetId.isEmpty || assetId.startsWith('local_file:')
              ? null
              : assetId,
          repliedToSeqId: message.replyTo?.seqId,
        );
      } catch (e) {
        debugPrint('[CHAT_DIAG] Retry failed for local_id=${message.localId}: $e');
        if (mounted) {
          setState(() {
            final idx =
                _messages.indexWhere((m) => m.localId == message.localId);
            if (idx != -1) {
              _messages[idx] = _messages[idx].copyWith(
                status: ChatMessageStatus.failed,
              );
            }
          });
        }
      }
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
      _resolveHeaderName();
      _loadHeaderPhoto();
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
        title: _buildHeaderTitle(),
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
            onAttachmentPressed: _pickAndSendAttachment,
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
            onDeleteMessage: _deleteMessage,
            onDownloadAttachment: () => _downloadAttachment(message),
            onPlayVoice: _toggleVoicePlayback,
            isPlayingVoice: _playingVoiceMessageLocalId == message.localId,
            photo: _senderPhotos[message.senderId],
            readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
            hideAvatar: message.isMe && PrivacySettingsStore.isAvatarNobody,
          ),
        );
      },
    );
  }

  Widget _buildHeaderTitle() {
    final subtitle =
        _chat.type == ChatType.group ? 'Group chat' : 'Direct chat';

    return Row(
      children: [
        _HeaderAvatar(photo: _headerPhoto),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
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
          ),
        ),
      ],
    );
  }
}

class _HeaderAvatar extends StatelessWidget {
  final Uint8List? photo;

  const _HeaderAvatar({required this.photo});

  @override
  Widget build(BuildContext context) {
    const size = 36.0;

    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    return _fallback(size);
  }

  Widget _fallback(double size) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFD8E4EB),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.person_rounded,
        color: kChatAccentColor,
        size: 20,
      ),
    );
  }
}