import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local_storage/daos/asset_cache_dao.dart';
import '../local_storage/daos/conversation_members_dao.dart';
import '../local_storage/daos/conversations_dao.dart';
import '../local_storage/daos/message_receipts_dao.dart';
import '../local_storage/daos/messages_dao.dart';
import '../local_storage/daos/message_search.dart';
import '../local_storage/daos/users_dao.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/conversation_member_row.dart';
import '../local_storage/models/conversation_row.dart';
import '../local_storage/models/message_receipt_row.dart';
import '../local_storage/models/message_row.dart';
import '../local_storage/models/user_row.dart';
import '../models/chat_models.dart';
import '../models/workspace_model.dart';
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import '../utils/bounded_concurrency.dart';
import 'attachment_outbox.dart';
import 'auth_service.dart';
import 'asset_ids.dart';
import 'auth_session.dart';
import 'user_search_ranking.dart';
import 'chat_connection_manager.dart';
import 'chat_media_memory.dart';
import 'chat_recent_messages.dart';
import 'notification_service.dart';
import 'token_storage.dart';
import 'user_avatar_cache.dart';
import 'user_service.dart' show PrivacySettingsStore;
import 'voice_draft_store.dart';
import 'workspace_service.dart';
import '../l10n/l10n.dart';
import '../utils/log_redaction.dart';
import '../local_storage/daos/message_reactions_dao.dart';
import 'chat_typing.dart';

const String frameTypeSendMessage = 'SEND_MESSAGE';

// Alias to keep backward compatibility with PascalCase usage.
// ignore: constant_identifier_names
const String FrameTypeSendMessage = frameTypeSendMessage;

class ChatServiceException implements Exception {
  final String message;

  /// HTTP status of the failing REST response when the failure came from
  /// the server (null for transport-level failures). Used to decide
  /// whether cached local data may stand in: 4xx responses are
  /// authoritative (e.g. 403 = no longer a member, 404 = conversation
  /// gone) and must NOT be masked by a cache fallback.
  final int? statusCode;

  ChatServiceException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// A transport-level failure: the frame could not be delivered to (or the
/// socket to) the backend, so the server confirmed NOTHING. Distinct from
/// a definitive server rejection (SEND_ACK FAILED): callers must keep the
/// message PENDING and let the reconnect outbox re-send it with the same
/// local_id, which the backend dedupes (`message_processed:<local_id>`).
class ChatTransportException extends ChatServiceException {
  ChatTransportException(super.message);
}

/// The chat connection can't be (re)established without a new login.
class ChatAuthException extends ChatServiceException
    implements ChatAuthRequiredException {
  ChatAuthException(super.message);
}

/// Opens the chat WebSocket. Injectable so tests can simulate handshakes.
typedef WebSocketConnector = Future<WebSocket> Function(
  String url,
  Map<String, dynamic> headers,
);

/// A sync waiting for its turn, or running (see [ChatService.syncConversation]).
class _QueuedSync {
  _QueuedSync(this.conversationId, this.lastSeqId, {required this.priority});

  final String conversationId;
  final int lastSeqId;
  bool priority;
  final Completer<void> done = Completer<void>();
}

/// REST: /api/v1/conversations
/// WS:   ApiConfig.wsUrl (wss, messages, sync, receipts)
/// DB:   nexus_sqlite_local_storage (local SQLite database cache)
class ChatService {
  static const String baseUrl = WorkspaceService.baseUrl;
  static const String wsUrl = ApiConfig.wsUrl;

  /// One application-scoped service/socket.
  ///
  /// The backend fans every frame out to EVERY active session of a user —
  /// before this existed, each chat screen opened its own ChatService and
  /// therefore its own WebSocket, so one process received every push
  /// multiple times (duplicate ACK_DELIVERY/DB writes/receipt events,
  /// competing sync loops). All screens use [shared]; they never dispose
  /// it. [AuthService.logout] calls [disconnectShared].
  static ChatService? _sharedInstance;

  static ChatService get shared => _sharedInstance ??= ChatService();

  /// Explicit logout teardown barrier.
  ///
  /// Marks the instance disposed, stops reconnect timers, cancels the socket
  /// subscription and closes the socket, terminates pending syncs without
  /// unhandled exceptions, closes streams and clients, and clears all
  /// in-memory caching/state so nothing survives into the next session.
  static Future<void> resetShared() async {
    ChatMediaMemory.clear();
    ChatRecentMessages.clear();
    final instance = _sharedInstance;
    _sharedInstance = null;
    if (instance == null) return;

    instance._disposed = true;

    // Stop lifecycle/connectivity monitoring and any scheduled retry before
    // the socket closes, so nothing reconnects the old account.
    instance._connectionManager.dispose();

    final sync = instance._pendingSync;
    if (sync != null && !sync.isCompleted) {
      sync.future.catchError((_) => <String, dynamic>{});
      sync.completeError(ChatServiceException('ChatService reset during logout'));
    }
    instance._pendingSync = null;

    try {
      await instance._socketSub?.cancel();
    } catch (_) {}
    instance._socketSub = null;

    try {
      await instance._socket?.close();
    } catch (_) {}
    instance._socket = null;

    if (!instance._frames.isClosed) {
      try {
        await instance._frames.close();
      } catch (_) {}
    }

    try {
      instance._client.close();
    } catch (_) {}

    try {
      instance._workspace.dispose();
    } catch (_) {}

    instance._activeSyncs.clear();
    instance._cancelWaitingSyncs();
    instance._inFlightSends.clear();
    instance._failedAckRepairSyncs.clear();
    instance._pendingDeliveryAcks.clear();
    instance._pendingReadAcks.clear();
    instance._pendingDeleteAcks.clear();
    instance._pendingEditAcks.clear();
    instance._unconfirmedEdits.clear();
    instance._pendingDeleteSnapshots.clear();
    _deliveredCursorByMember.clear();
    _readCursorByMember.clear();
    unreadChatIndicatorNotifier.value = false;
  }

  /// Alias pointing to [resetShared] for logout safety.
  static Future<void> disconnectShared() => resetShared();

  /// Chat attachment upload rules enforced before hitting
  /// POST /api/v1/conversations/upload: the assets service rejects MIME
  /// types outside its allow-list (notably application/octet-stream and
  /// audio/opus) and files above the 1 GB limit. The base allow-list is the
  /// same assets-service whitelist the workspace upload already mirrors;
  /// chat additionally allows the audio formats the app records/picks.
  static const Set<String> allowedChatAudioMimeTypes = {
    'audio/mp4',
    'audio/m4a',
    'audio/x-m4a',
    'audio/mpeg',
    'audio/wav',
    'audio/x-wav',
    'audio/ogg',
    'audio/aac',
    'audio/flac',
  };

  /// Videos the assets service accepts (assets-service validation.go
  /// allowedMIMETypes). They were missing here, so every video was refused
  /// on the phone before any request was made, although
  /// [WorkspaceService.mimeFor] already maps mp4/m4v/mov/webm/avi to them.
  static const Set<String> allowedChatVideoMimeTypes = {
    'video/mp4',
    'video/webm',
    'video/quicktime',
    'video/x-msvideo',
  };

  static const int maxChatAssetBytes = 1 << 30; // 1 GiB

  /// The type actually sent to the server for [mimeType]. Platforms and
  /// older app versions use aliases the assets service does not list
  /// (validation.go accepts audio/mp4 and audio/wav only): those are sent
  /// as the listed type of the same format. Anything else is unchanged.
  static String serverMimeTypeFor(String mimeType) {
    final mime = mimeType.trim();
    switch (mime.toLowerCase()) {
      case 'audio/m4a':
      case 'audio/x-m4a':
        return 'audio/mp4';
      case 'audio/x-wav':
        return 'audio/wav';
      default:
        return mime;
    }
  }

  static bool isAllowedChatAssetMimeType(String mimeType) {
    final mime = mimeType.toLowerCase().trim();
    return WorkspaceService.allowedWorkspaceMimeTypes.contains(mime) ||
        allowedChatAudioMimeTypes.contains(mime) ||
        allowedChatVideoMimeTypes.contains(mime);
  }

  /// Attachments sent (and fetched) as files instead of from memory:
  /// videos, and any other non-image, non-audio file above 20 MB. Images
  /// keep the in-memory path (their bytes are the inline preview) and so
  /// does audio (its bytes give the voice duration).
  static bool sendsFromFile({
    required String mimeType,
    required int sizeBytes,
  }) {
    final mime = mimeType.toLowerCase().trim();
    if (mime.startsWith('video/')) return true;
    if (mime.startsWith('image/') || mime.startsWith('audio/')) return false;
    return sizeBytes > 20 * 1024 * 1024;
  }

  /// Shared unread-dot state for the app shell / bottom navigation.
  ///
  /// It intentionally stores a boolean only: the UI should show a small red dot
  /// on the Chat icon when at least one conversation has unread incoming
  /// messages, not a numeric badge.
  static final ValueNotifier<bool> unreadChatIndicatorNotifier =
      ValueNotifier<bool>(false);

  static ValueListenable<bool> get unreadChatIndicatorListenable =>
      unreadChatIndicatorNotifier;

  final http.Client _client;
  final TokenStorage _tokenStorage = TokenStorage();
  final WorkspaceService _workspace;

  final ConversationsDao _conversationsDao;
  final ConversationMembersDao _membersDao;
  final MessagesDao _messagesDao;
  final UsersDao _usersDao;
  final AssetCacheDao _assetCacheDao;
  final MessageReceiptsDao _receiptsDao;
  final MessageReactionsDao _reactionsDao = const MessageReactionsDao();

  /// Who is typing where (incoming TYPING frames).
  final ChatTypingTracker typingTracker = ChatTypingTracker();

  /// This user's outgoing TYPING pulses.
  late final ChatTypingSender _typingSender =
      ChatTypingSender(send: _sendTypingFrame);

  /// Reactions sent but not yet known to have succeeded. The backend sends
  /// nothing on success and an ERROR without the message's seq_id on
  /// failure, so a failure is matched to the oldest reaction still inside
  /// [_reactionConfirmWindow].
  final List<_PendingReaction> _unconfirmedReactions = [];
  static const Duration _reactionConfirmWindow = Duration(seconds: 3);

  /// Edits sent but not yet known to have succeeded, oldest first: like
  /// reactions, the backend answers only a failure (EDIT_FAILED), without
  /// naming the message.
  final List<_PendingEdit> _unconfirmedEdits = [];
  static const Duration _editConfirmWindow = Duration(seconds: 15);

  final WebSocketConnector _connectWebSocket;
  WebSocket? _socket;
  StreamSubscription? _socketSub;

  /// Single-flight connect: with one app-wide service, several screens may
  /// call connect() concurrently and must share ONE handshake instead of
  /// racing to open parallel sockets.
  Future<void>? _connectInFlight;

  /// Owns WHEN to (re)connect: app lifecycle, network changes, jittered
  /// backoff after drops/failures, and stopping on auth failure. This
  /// service stays the only code that opens sockets (connect() above).
  late final ChatConnectionManager _connectionManager = ChatConnectionManager(
    connect: connect,
    isConnected: () => isConnected,
    onResumedWhileConnected: syncActiveConversations,
    // Intentional close: the socket is detached first, so it is not treated
    // as a loss and nothing reconnects until the app is resumed.
    closeForBackground: _detachSocket,
    connectivityFactory: _connectivityFactory,
  );
  final ConnectivitySource Function()? _connectivityFactory;
  bool _disposed = false;

  /// Client heartbeat: dart:io pings the gateway (gorilla answers pongs) and
  /// closes the socket when a pong doesn't arrive in time — detecting dead
  /// connections (Wi-Fi ↔ mobile handover, NAT timeouts) that would
  /// otherwise look "connected" until the next write.
  static const Duration socketPingInterval = Duration(seconds: 20);

  /// Guards the one-per-conversation repair sync scheduled after a
  /// FAILED SEND_ACK (see _repairSyncAfterFailedAck).
  final Set<String> _failedAckRepairSyncs = {};

  /// App-wide single-flight access-token refresh. The backend's refresh
  /// token is single-use, so every 401 handler shares one attempt.
  final AuthSession _authSession;

  final StreamController<Map<String, dynamic>> _frames =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Frame-processing chain: incoming frames mutate SQLite, so frames are
  /// persisted BEFORE they are broadcast to screens — a screen reacting to
  /// a frame always reads committed database state.
  Future<void> _frameChain = Future<void>.value();

  Completer<Map<String, dynamic>>? _pendingSync;

  /// Sync coordination: one in-flight sync per conversation (a repeated
  /// request for the same conversation joins the running one), one server
  /// request at a time because BATCH_PUSH pages are not tagged with a
  /// conversation id, so concurrent page streams could not be attributed.
  /// Waiting syncs start in order, except that the chat on screen goes
  /// first, and a long sync lets it in between two of its pages.
  /// Every conversation still gets its own sync — none is dropped the way
  /// the old global "already syncing" flag dropped them.
  final Map<String, _QueuedSync> _activeSyncs = {};
  final List<_QueuedSync> _waitingSyncs = [];
  bool _syncQueueRunning = false;

  String? _lastSentLocalId;

  /// local_ids currently inside sendTextMessage (insert → connect →
  /// SEND_MESSAGE). The reconnect outbox filters these out so a message is
  /// never sent twice concurrently as SEND_BATCH + SEND_MESSAGE sharing
  /// one local_id.
  final Set<String> _inFlightSends = {};

  /// Uploads and sends attachments independently of the open screen.
  late final AttachmentOutbox attachments = AttachmentOutbox(
    service: this,
    isDisposed: () => _disposed,
    announce: (frame) {
      if (!_disposed && !_frames.isClosed) _frames.add(frame);
    },
    flushMessages: () => unawaited(_flushPendingOutbox()),
  );
  static const _sendAckTimeout = Duration(seconds: 15);
  final Map<String, Timer> _sendAckTimers = {};
  final Set<String> _syncAfterConversationUpdate = {};

  /// Local IDs of failed/unsent messages explicitly deleted by the user.
  /// Prevents delayed server ACKs or reconnect syncs from restoring them.
  static final Set<String> _deletedUnsentLocalIds = {};
  static bool _deletedUnsentIdsLoaded = false;
  static const String _prefDeletedUnsentLocalIds = 'chat_deleted_unsent_local_ids';

  static Future<void> _ensureDeletedUnsentIdsLoaded() async {
    if (_deletedUnsentIdsLoaded) return;
    _deletedUnsentIdsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_prefDeletedUnsentLocalIds);
      if (list != null) {
        _deletedUnsentLocalIds.addAll(list);
      }
    } catch (_) {}
  }

  static Future<void> _persistDeletedUnsentIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final toSave = _deletedUnsentLocalIds.length > 500
          ? _deletedUnsentLocalIds.toList().sublist(_deletedUnsentLocalIds.length - 500)
          : _deletedUnsentLocalIds.toList();
      await prefs.setStringList(_prefDeletedUnsentLocalIds, toSave);
    } catch (_) {}
  }

  static bool isUnsentMessageDeleted(String localId) =>
      _deletedUnsentLocalIds.contains(localId.trim());

  /// Single outbox flush at a time.
  Future<void>? _outboxFlushInFlight;

  final Map<String, int> _pendingDeliveryAcks = {};
  final Map<String, int> _pendingReadAcks = {};
  final Map<String, Set<int>> _pendingDeleteAcks = {};
  final Map<String, Set<int>> _pendingEditAcks = {};

  /// Per-member receipt cursors, mirroring the backend's
  /// conversation_members.last_synced_seq_id / last_read_seq_id:
  /// { conversationId: { memberId: highestAckedSeq } }. Unlike the
  /// message_receipts rows (which only cover messages that exist locally),
  /// these are updated for EVERY receipt frame, so a receipt that raced
  /// ahead of its SEND_ACK still advances the aggregate watermark used to
  /// boost that ACK's status.
  static final Map<String, Map<String, int>> _deliveredCursorByMember = {};
  static final Map<String, Map<String, int>> _readCursorByMember = {};
  static final Set<String> _completedRosters = {};

  @visibleForTesting
  static void markRosterComplete(String conversationId) {
    _completedRosters.add(conversationId);
  }

  @visibleForTesting
  static bool isRosterComplete(String conversationId) {
    return _completedRosters.contains(conversationId);
  }

  @visibleForTesting
  static Map<String, Map<String, int>> get readCursorsByMember =>
      _readCursorByMember;

  /// Serialized DELETE_MESSAGE tracking (the backend sends no delete
  /// success ACK and its DELETE_FAILED ERROR carries no seq_id, so exactly
  /// one deletion may be in flight at a time — the in-flight one is the
  /// only possible failure target).
  String? _inFlightDeleteConversationId;
  int? _inFlightDeleteSeqId;
  DateTime? _inFlightDeleteAt;
  static const Duration _deleteInFlightTtl = Duration(seconds: 20);

  /// Tombstoned seq ids that a DELETE_FAILED repair sync is allowed to
  /// resurrect ('conversationId:seqId'). Normal tombstones are terminal.
  final Set<String> _revivableTombstones = {};

  /// In-memory pre-deletion message snapshot used to immediately restore the
  /// message locally if the server returns DELETE_FAILED / rejection.
  final Map<String, MessageRow> _pendingDeleteSnapshots = {};

  ChatService({
    http.Client? client,
    WorkspaceService? workspace,
    ConversationsDao? conversationsDao,
    ConversationMembersDao? membersDao,
    MessagesDao? messagesDao,
    UsersDao? usersDao,
    AssetCacheDao? assetCacheDao,
    MessageReceiptsDao? receiptsDao,
    WebSocketConnector? webSocketConnector,
    AuthSession? authSession,
    this._connectivityFactory,
    this.backgroundTask = false,
  })  : _connectWebSocket = webSocketConnector ?? _defaultWebSocketConnector,
        _authSession = authSession ?? AuthSession.instance,
        _client = client ?? http.Client(),
        _workspace = workspace ?? WorkspaceService(),
        _conversationsDao = conversationsDao ?? const ConversationsDao(),
        _membersDao = membersDao ?? const ConversationMembersDao(),
        _messagesDao = messagesDao ?? const MessagesDao(),
        _usersDao = usersDao ?? const UsersDao(),
        _assetCacheDao = assetCacheDao ?? const AssetCacheDao(),
        _receiptsDao = receiptsDao ?? const MessageReceiptsDao();

  /// A short-lived instance for the push handler (background isolate): it
  /// never refreshes tokens (refresh tokens are single-use, and a refresh
  /// racing the app's own would sign the user out), does not catch up every
  /// conversation or re-send the outbox on connect (the app does that on
  /// resume), and shows no notifications of its own (FCM already did).
  final bool backgroundTask;

  Stream<Map<String, dynamic>> get frames => _frames.stream;

  bool get isConnected =>
      _socket != null && _socket!.readyState == WebSocket.open;

  ConversationsDao get conversationsDao => _conversationsDao;
  ConversationMembersDao get membersDao => _membersDao;
  MessagesDao get messagesDao => _messagesDao;
  UsersDao get usersDao => _usersDao;
  AssetCacheDao get assetCacheDao => _assetCacheDao;

  ValueListenable<bool> get unreadIndicatorListenable =>
      unreadChatIndicatorNotifier;

  /// Aggregate "every OTHER member has delivered everything up to X"
  /// watermark, derived from the per-member receipt cursors. Returns 0 when
  /// no aggregate delivery level is known (e.g. cold start before any
  /// receipt frame). Used to boost a late SEND_ACK straight to DELIVERED.
  Future<int> getDeliveredWatermark(String conversationId) {
    return _aggregateWatermark(_deliveredCursorByMember, conversationId);
  }

  /// Canonical read watermark: derived from conversation_members.last_read_seq_id
  /// Canonical read watermark: derived from conversation_members.last_read_seq_id
  /// once the roster has been confirmed authoritative (_completedRosters).
  /// Returns 0 if cold-started without a fresh roster or if any member has not read.
  Future<int> getReadWatermark(String conversationId) async {
    if (conversationId.isEmpty) return 0;
    if (!_completedRosters.contains(conversationId)) {
      return 0;
    }
    final currentUserId = await getCurrentUserId() ?? '';
    if (currentUserId.isEmpty) return 0;
    return _membersDao.getFullyReadWatermark(conversationId, currentUserId);
  }

  /// The aggregate is the MINIMUM across the other members: a group message
  /// may only be presented as delivered/read to everyone once the slowest
  /// member's cursor covers it. One member's cursor must never mark the
  /// whole group's copy delivered/read.
  Future<int> _aggregateWatermark(
    Map<String, Map<String, int>> cursors,
    String conversationId,
  ) async {
    final currentUserId = await getCurrentUserId() ?? '';
    if (currentUserId.isEmpty) return 0;

    final audience = await _audienceMemberIds(conversationId, currentUserId);
    if (audience.isEmpty) return 0;

    // Merge the volatile cursors with the PERSISTED receipt rows so the
    // aggregate survives an app restart (the in-memory map starts empty
    // while SQLite still holds the rows). The per-member value is the MAX
    // of both sources — cursors only ever move forward.
    final isReadMap = identical(cursors, _readCursorByMember);
    Map<String, ({int deliveredUpTo, int readUpTo})> persisted = const {};
    try {
      persisted = await _receiptsDao.getMemberMaxima(conversationId);
    } catch (e) {
      debugPrint('CHAT_RECEIPTS: member maxima lookup failed: $e');
    }

    // Seed the in-memory map from SQLite so later lookups get cheaper and
    // the two sources can never diverge downwards.
    if (persisted.isNotEmpty) {
      final target = cursors.putIfAbsent(conversationId, () => <String, int>{});
      for (final entry in persisted.entries) {
        final value =
            isReadMap ? entry.value.readUpTo : entry.value.deliveredUpTo;
        if (value > (target[entry.key] ?? 0)) target[entry.key] = value;
      }
    }

    final merged = cursors[conversationId];
    if (merged == null || merged.isEmpty) return 0;

    var minimum = 1 << 62;
    for (final memberId in audience) {
      final value = merged[memberId] ?? 0;
      if (value < minimum) minimum = value;
    }

    return minimum == 1 << 62 ? 0 : minimum;
  }

  Future<Set<String>> _audienceMemberIds(
    String conversationId,
    String currentUserId,
  ) async {
    try {
      final members = await _membersDao.getMembers(conversationId);
      return members
          .map((m) => m.userId.trim())
          .where((id) => id.isNotEmpty && id != currentUserId)
          .toSet();
    } catch (e) {
      debugPrint('CHAT_RECEIPTS: audience lookup failed: $e');
      return const {};
    }
  }

  static String? _cachedUserId;

  /// [TokenStorage.tokensVersion] when [_cachedUserId] was last read from
  /// the stored token.
  static int? _cachedUserIdVersion;

  /// The signed-in user, when known without reading storage: null until
  /// [getCurrentUserId] answered for the tokens stored now.
  static String? get knownUserId =>
      _cachedUserIdVersion == TokenStorage.tokensVersion ? _cachedUserId : null;

  static void clearAllCachedIdentities() {
    ChatMediaMemory.clear();
    ChatRecentMessages.clear();
    _cachedUserId = null;
    _deliveredCursorByMember.clear();
    _readCursorByMember.clear();
    _completedRosters.clear();
    unreadChatIndicatorNotifier.value = false;
    debugPrint('CHAT_DIAG: Stored identities, receipt cursors, and unread state cleared');
  }

  /// The gateway accepts server deletion from the sender or a group admin
  /// or owner. The server still validates membership and role on each request.
  static bool canRequestMessageDeletionFromClient(
    ChatMessage message, {
    ConversationRole role = ConversationRole.member,
  }) {
    return !message.isDeleted &&
        message.kind != ChatMessageKind.deleted &&
        message.seqId != null &&
        (message.isMe || role.isAdminLike);
  }

  static String deleteMessageUnavailableReason(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return currentL10n().messageAlreadyDeleted;
    }

    // No sequence number yet: the server hasn't confirmed the message.
    if (message.seqId == null) {
      return currentL10n().messageStillSending;
    }

    return '';
  }

  static void _setUnreadIndicator(bool value) {
    if (unreadChatIndicatorNotifier.value != value) {
      unreadChatIndicatorNotifier.value = value;
    }
  }

  void _queueAck(Map<String, int> queue, String conversationId, int seqId) {
    final current = queue[conversationId];
    if (current == null || seqId > current) {
      queue[conversationId] = seqId;
    }
  }

  void _queueDeleteAck(String conversationId, int seqId) {
    _pendingDeleteAcks.putIfAbsent(conversationId, () => <int>{}).add(seqId);
  }

  void _flushPendingAcks() {
    if (!isConnected) return;

    if (_pendingDeliveryAcks.isNotEmpty) {
      for (final entry in _pendingDeliveryAcks.entries) {
        debugPrint(
          '[CHAT_DIAG] Flushing queued ACK_DELIVERY: conv=${entry.key} seq=${entry.value}',
        );
        sendFrame({
          'type': 'ACK_DELIVERY',
          'conversation_id': entry.key,
          'seq_id': entry.value,
        });
      }
      _pendingDeliveryAcks.clear();
    }

    if (_pendingReadAcks.isNotEmpty) {
      for (final entry in _pendingReadAcks.entries) {
        debugPrint(
          '[CHAT_DIAG] Flushing queued ACK_READ: conv=${entry.key} seq=${entry.value}',
        );
        sendFrame({
          'type': 'ACK_READ',
          'conversation_id': entry.key,
          'last_read_seq_id': entry.value,
        });
      }
      _pendingReadAcks.clear();
    }

    if (_pendingDeleteAcks.isNotEmpty) {
      final queued = Map<String, Set<int>>.from(_pendingDeleteAcks);
      _pendingDeleteAcks.clear();

      for (final entry in queued.entries) {
        for (final seqId in entry.value) {
          debugPrint(
            '[CHAT_DIAG] Flushing queued DELETE_ACK: conv=${entry.key} seq=$seqId',
          );
          sendFrame({
            'type': 'DELETE_ACK',
            'conversation_id': entry.key,
            'seq_id': seqId,
          });
        }
      }
    }

    if (_pendingEditAcks.isNotEmpty) {
      final queued = Map<String, Set<int>>.from(_pendingEditAcks);
      _pendingEditAcks.clear();
      for (final entry in queued.entries) {
        for (final seqId in entry.value) {
          ackEdit(conversationId: entry.key, seqId: seqId);
        }
      }
    }
  }

  Future<String?> getCurrentUserId() async {
    final version = TokenStorage.tokensVersion;
    final resolved = await _workspace.getCurrentUserId();

    if (resolved == null || resolved.isEmpty) {
      final token = await TokenStorage().getAccessToken();
      if (token == null || token.isEmpty) {
        if (_cachedUserId != null) {
          debugPrint('CHAT_DIAG: IDENTITY_CLEARED user is logged out');
          _cachedUserId = null;
        }
        return null;
      }

      final cached = _cachedUserId;
      if (cached != null && cached.isNotEmpty) {
        debugPrint(
          'CHAT_DIAG: IDENTITY_FALLBACK using last resolved id '
          '(access token temporarily unavailable)',
        );
      }
      return cached;
    }

    final cached = _cachedUserId;
    if (cached != null && cached.isNotEmpty && cached != resolved) {
      debugPrint(
        'CHAT_DIAG: IDENTITY_CHANGED old=$cached new=$resolved '
        '— adopting the identity of the current access token',
      );
    }

    _cachedUserId = resolved;
    _cachedUserIdVersion = version;
    return resolved;
  }

  Future<UserPublicInfo> getUserPublicInfo(String userId) {
    return _workspace.getUserPublicInfo(userId);
  }

  /// Names (and with them photo ids) fetched in the last
  /// [userNamesFreshFor] are reused instead of asked for again. Opening the
  /// app used to send one /users/summaries request per conversation, most
  /// of them for the same people (often only the user themself), seconds
  /// apart. The window is short so renames and new photos still show soon.
  static const Duration userNamesFreshFor = Duration(seconds: 60);
  static final Map<String, ({String name, DateTime at})> _recentUserNames = {};
  static Future<void>? _userNamesQueue;

  @visibleForTesting
  static void debugClearUserNamesCache() {
    _recentUserNames.clear();
    _userNamesQueue = null;
  }

  Future<Map<String, String>> getUserNamesBatch(List<String> userIds) async {
    // One lookup at a time: calls made together (one per conversation on
    // launch) then find what the first one fetched instead of all asking.
    final previous = _userNamesQueue;
    final done = Completer<void>();
    final mine = done.future;
    _userNamesQueue = mine;
    try {
      if (previous != null) await previous;
      final now = DateTime.now();
      final result = <String, String>{};
      final missing = <String>[];
      for (final raw in userIds) {
        final id = raw.trim();
        if (id.isEmpty || result.containsKey(id) || missing.contains(id)) {
          continue;
        }
        final hit = _recentUserNames[id];
        if (hit != null && now.difference(hit.at) < userNamesFreshFor) {
          result[id] = hit.name;
        } else {
          missing.add(id);
        }
      }
      if (missing.isEmpty) return result;
      final fetched = await _fetchUserNamesBatch(missing);
      final at = DateTime.now();
      fetched.forEach((id, name) {
        _recentUserNames[id] = (name: name, at: at);
      });
      return {...result, ...fetched};
    } finally {
      done.complete();
      if (identical(_userNamesQueue, mine)) _userNamesQueue = null;
    }
  }

  Future<Map<String, String>> _fetchUserNamesBatch(List<String> userIds) async {
    final result = <String, String>{};
    final ids = userIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return result;

    try {
      http.Response? batchResponse;
      for (final idsKey in const ['userIds', 'user_ids']) {
        batchResponse = await _withAuthRefresh(
          () async => await _client
              .post(
                Uri.parse('$baseUrl/api/v1/users/summaries'),
                headers: await _authHeaders(),
                body: jsonEncode({idsKey: ids}),
              )
              .timeout(const Duration(seconds: 15)),
        );
        _debugResponse('GET USERS SUMMARIES', batchResponse);
        if (batchResponse.statusCode >= 200 && batchResponse.statusCode < 300) {
          break;
        }
        if (batchResponse.statusCode == 400 &&
            batchResponse.body.toLowerCase().contains('user')) {
          continue;
        }
        break;
      }

      final response = batchResponse;
      if (response == null || response.statusCode < 200 || response.statusCode >= 300) {
        return await _workspace.getUserNamesBatch(userIds);
      }

      dynamic raw;
      try {
        final decoded = _decodeMap(response);
        raw = decoded['users'] ?? decoded['data'];
        if (raw == null && response.body.trim().startsWith('[')) {
          raw = jsonDecode(response.body);
        }
        if (raw is Map) {
          raw = raw['users'] ?? raw['data'];
        }
      } catch (_) {
        raw = jsonDecode(response.body);
      }

      if (raw is List) {
        for (final item in raw.whereType<Map>()) {
          final id = (item['id'] ?? '').toString().trim();
          if (id.isEmpty) continue;
          final name = item['display_name'] ??
              item['displayName'] ??
              item['username'] ??
              item['name'];
          if (name != null && name.toString().trim().isNotEmpty) {
            result[id] = name.toString().trim();
          }

          final username = (item['username'] ?? '').toString().trim();
          final displayName = (item['display_name'] ??
                  item['displayName'] ??
                  item['name'] ??
                  '')
              .toString()
              .trim();
          final email = (item['email'] ?? '').toString().trim();
          final phone = (item['phone'] ?? '').toString().trim();
          final hasPhotoId = item.containsKey('profile_image_id') ||
              item.containsKey('profileImageId');
          final profileImageId = normalizeAssetId(
            item['profile_image_id'] ?? item['profileImageId'],
          );

          try {
            await _usersDao.upsertUser(
              UserRow(
                id: id,
                username: username.isNotEmpty ? username : null,
                displayName: displayName.isNotEmpty ? displayName : null,
                email: email.isNotEmpty ? email : null,
                phone: phone.isNotEmpty ? phone : null,
                // '' (not null) so a removed photo overwrites the old id.
                profileImageId: hasPhotoId ? profileImageId : null,
                fetchedAt: DateTime.now().toUtc().toIso8601String(),
              ),
            );
          } catch (e) {
            debugPrint('USERS DAO UPSERT BATCH ERROR: $e');
          }
          if (hasPhotoId) {
            UserAvatarCache.instance
                .rememberPhotoId(id, profileImageId, persist: false);
          }
        }
      }

      if (result.isNotEmpty) {
        return result;
      }
    } catch (e) {
      debugPrint('CHAT_SERVICE: getUserNamesBatch error: $e');
    }

    return await _workspace.getUserNamesBatch(userIds);
  }

  /// Message info: per member, when they received and read the current
  /// user's message [seqId] (from the MESSAGE_DELIVERED / MESSAGE_READ
  /// receipts already stored on this phone; no server call).
  Future<Map<String, MessageReceiptTimes>> getMessageReceipts(
    String conversationId,
    int seqId,
  ) => _receiptsDao.getMessageReceipts(conversationId, seqId);

  Future<Uint8List?> fetchUserAvatarBytes(String userId) {
    return _workspace.fetchUserAvatarBytes(userId);
  }

  /// How long a cached full profile (bio, email, phone) is trusted without
  /// asking the server again; shared by [enrichMembers] and
  /// [getCachedConversationDetails] so both apply the same privacy window.
  static const Duration profileFreshFor = Duration(minutes: 30);

  /// Members with their profiles: the cached one while fresh, else fetched.
  /// Up to 4 profiles are fetched at once (one by one made a large group's
  /// info wait for every member in turn); order and results are unchanged.
  Future<List<ChatMember>> enrichMembers(List<ChatMember> members) {
    return mapWithConcurrency(members, _enrichMember);
  }

  Future<ChatMember> _enrichMember(ChatMember member) async {
    final result = <ChatMember>[];
    for (final _ in const [0]) {
      if (member.userId.trim().isEmpty) {
        result.add(member);
        continue;
      }

      final cachedUser = await _usersDao.getUserById(member.userId.trim());
      final isStale = await _usersDao.isProfileStale(
        member.userId.trim(),
        profileFreshFor,
      );

      // A row written only from a user *summary* has no bio (null) yet a
      // fresh fetched_at, so it must not stop the full profile fetch below;
      // a full fetch always stores bio (possibly '').
      if (cachedUser != null && !isStale && cachedUser.bio != null) {
        final username = cachedUser.username ?? member.username;
        final display = cachedUser.displayName ?? member.displayName;
        final email = cachedUser.email ?? member.email;
        final bio = cachedUser.bio ?? member.bio;
        final phone = cachedUser.phone ?? member.phoneNumber;

        result.add(
          member.copyWith(
            username: username.isEmpty ? member.username : username,
            displayName: display.isEmpty ? member.displayName : display,
            email: email,
            phoneNumber: phone,
            bio: bio,
          ),
        );
        continue;
      }

      try {
        final response = await _withAuthRefresh(
          () async => await _client
              .get(
                Uri.parse('$baseUrl/api/v1/users/${member.userId.trim()}'),
                headers: await _authHeaders(),
              )
              .timeout(const Duration(seconds: 15)),
        );

        _debugResponse('GET USER ${member.userId}', response);

        if (response.statusCode < 200 || response.statusCode >= 300) {
          if (cachedUser != null) {
            result.add(
              member.copyWith(
                username: cachedUser.username ?? member.username,
                displayName: cachedUser.displayName ?? member.displayName,
                email: cachedUser.email ?? member.email,
                phoneNumber: cachedUser.phone ?? member.phoneNumber,
                bio: cachedUser.bio ?? member.bio,
              ),
            );
          } else {
            result.add(member);
          }
          continue;
        }

        final decoded = _decodeMap(response);
        final nested = decoded['user'];
        final map = nested is Map ? Map<String, dynamic>.from(nested) : decoded;

        final username = (map['username'] ?? member.username).toString().trim();

        final display =
            (map['display_name'] ?? map['displayName'] ?? member.displayName)
                .toString()
                .trim();

        final email = (map['email'] ?? member.email).toString().trim();

        final bio =
            (map['bio'] ?? map['about'] ?? map['description'] ?? member.bio)
                .toString()
                .trim();

        final phone =
            (map['phone'] ?? map['phone_number'] ?? member.phoneNumber)
                .toString()
                .trim();

        await _usersDao.upsertUser(
          UserRow(
            id: member.userId.trim(),
            username: username,
            displayName: display,
            email: email,
            phone: phone,
            bio: bio,
            fetchedAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );

        result.add(
          member.copyWith(
            username: username.isEmpty ? member.username : username,
            displayName: display.isEmpty ? member.displayName : display,
            email: email,
            phoneNumber: phone,
            bio: bio,
          ),
        );
      } catch (e) {
        debugPrint('ENRICH MEMBER ${member.userId} ERROR: $e');

        if (cachedUser != null) {
          result.add(
            member.copyWith(
              username: cachedUser.username ?? member.username,
              displayName: cachedUser.displayName ?? member.displayName,
              email: cachedUser.email ?? member.email,
              phoneNumber: cachedUser.phone ?? member.phoneNumber,
              bio: cachedUser.bio ?? member.bio,
            ),
          );
        } else {
          result.add(member);
        }
      }
    }

    // The body above is the former per-member loop body, unchanged (run
    // once, so its `continue`s still end it): exactly one result.
    return result.single;
  }

  String frameType(Map<String, dynamic> frame) => _wsType(frame);

  Map<String, dynamic> framePayload(Map<String, dynamic> frame) {
    return _wsPayload(frame);
  }

  Future<void> _cacheAssetMetadata({
    required String assetId,
    String fileName = '',
    String mimeType = '',
    int sizeBytes = 0,
    int? pixelWidth,
    int? pixelHeight,
  }) async {
    final id = assetId.trim();
    if (id.isEmpty) return;

    try {
      await _assetCacheDao.upsertAssetMetadata(
        AssetCacheRow(
          assetId: id,
          fileName: fileName.trim().isEmpty ? null : fileName.trim(),
          mimeType: mimeType.trim().isEmpty ? null : mimeType.trim(),
          sizeBytes: sizeBytes > 0 ? sizeBytes : null,
          pixelWidth: pixelWidth,
          pixelHeight: pixelHeight,
          fetchedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (e) {
      debugPrint('CACHE CHAT ASSET METADATA ERROR: $e');
    }
  }

  Future<List<ChatMessage>> hydrateMessagesWithAttachmentMetadata(
    List<ChatMessage> messages, {
    bool resolveMissingMetadata = true,
  }) async {
    final hydrated = <ChatMessage>[];
    // Without the server, what the phone knows of all the attachments is
    // read at once: one by one made a chat of photos slow to open.
    final saved = resolveMissingMetadata
        ? null
        : await savedAttachmentDetails(messages);

    for (final message in messages) {
      hydrated.add(
        await hydrateMessageWithAttachmentMetadata(
          message,
          resolveMissingMetadata: resolveMissingMetadata,
          saved: saved,
        ),
      );
    }

    return hydrated;
  }

  /// What is stored about the attachments of [messages], by asset id; null
  /// if it can't be read together (each is then read on its own).
  Future<Map<String, AssetCacheRow>?> savedAttachmentDetails(
    List<ChatMessage> messages,
  ) async {
    try {
      return await _assetCacheDao.getAssetCaches([
        for (final m in messages) m.attachment?.assetId.trim() ?? '',
      ]);
    } catch (e) {
      debugPrint('GET CHAT ASSET CACHE ERROR: $e');
      return null;
    }
  }

  /// [saved] is [savedAttachmentDetails] of a list holding [message].
  Future<ChatMessage> hydrateMessageWithAttachmentMetadata(
    ChatMessage message, {
    bool resolveMissingMetadata = true,
    Map<String, AssetCacheRow>? saved,
  }) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return message.copyWith(kind: ChatMessageKind.deleted, isDeleted: true);
    }

    final attachment = message.attachment;
    if (attachment == null) return message;

    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty) return message;
    if (assetId.startsWith('local_file:')) {
      return _withLocalFileDetails(message, attachment, assetId, saved);
    }

    String fileName = attachment.fileName.trim();
    String mimeType = attachment.mimeType.trim();
    int sizeBytes = attachment.sizeBytes;

    AssetCacheRow? cached;

    try {
      cached = saved == null
          ? await _assetCacheDao.getAssetCache(assetId)
          : saved[assetId];
    } catch (e) {
      debugPrint('GET CHAT ASSET CACHE ERROR: $e');
    }

    final cachedFileName = cached?.fileName?.trim() ?? '';
    final cachedMimeType = cached?.mimeType?.trim() ?? '';
    final cachedSizeBytes = cached?.sizeBytes ?? 0;

    if (cachedFileName.isNotEmpty) {
      fileName = cachedFileName;
    }

    if (cachedMimeType.isNotEmpty) {
      mimeType = cachedMimeType;
    }

    if (cachedSizeBytes > 0) {
      sizeBytes = cachedSizeBytes;
    }

    final textFileName = (message.text ?? '').trim();
    // The text is a caption, not a name, unless it looks like a file name.
    if ((fileName.isEmpty || fileName == assetId) &&
        textFileName.isNotEmpty &&
        looksLikeFileName(textFileName)) {
      fileName = textFileName;
    }

    final missingMetadata =
        fileName.isEmpty || fileName == assetId || mimeType.isEmpty;
    // A voice note with no length or waveform yet (sent by an app that did
    // not put them in the name): ask the server once for its metadata.
    final looksVoice = message.kind == ChatMessageKind.voice ||
        _metadataLooksAudio(mimeType, fileName);
    final missingVoice = looksVoice &&
        (attachment.duration == null || message.voiceWaveform == null) &&
        _voiceMetadataAsked.add(assetId);

    Duration? serverDuration;
    Uint8List? serverWaveform;
    int? serverWidth;
    int? serverHeight;
    if (resolveMissingMetadata &&
        (missingMetadata || missingVoice) &&
        message.seqId != null) {
      try {
        final info = await downloadConversationAsset(
          conversationId: message.conversationId,
          assetId: assetId,
          seqId: message.seqId!,
        );

        if (info.fileName.trim().isNotEmpty) {
          fileName = info.fileName.trim();
        }

        if (info.fileType.trim().isNotEmpty) {
          mimeType = info.fileType.trim();
        }

        if (info.sizeBytes > 0) {
          sizeBytes = info.sizeBytes;
        }
        serverDuration = info.duration;
        serverWaveform = info.waveform;
        serverWidth = info.pixelWidth;
        serverHeight = info.pixelHeight;
      } catch (e) {
        debugPrint('HYDRATE CHAT ASSET METADATA ERROR: $e');
      }
    }
    if (serverDuration != null || serverWaveform != null) {
      await _saveVoiceMetadata(message, serverDuration, serverWaveform);
    }

    if (fileName.isEmpty) {
      fileName = assetId;
    }

    final hydratedAttachment = attachment.copyWith(
      pixelWidth: cached?.pixelWidth ?? serverWidth,
      pixelHeight: cached?.pixelHeight ?? serverHeight,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      uploadState: attachment.uploadState == ChatUploadState.uploading
          ? ChatUploadState.uploading
          : ChatUploadState.uploaded,
      uploadProgress: attachment.uploadState == ChatUploadState.uploading
          ? attachment.uploadProgress
          : 1,
      duration: attachment.duration ?? serverDuration,
    );

    final kind = message.kind == ChatMessageKind.voice ||
            _metadataLooksAudio(mimeType, fileName)
        ? ChatMessageKind.voice
        : parseChatMessageKind(null, attachment: hydratedAttachment);

    return message.copyWith(
      attachment: hydratedAttachment,
      kind: kind,
      voiceWaveform: message.voiceWaveform ?? serverWaveform,
    );
  }

  /// An attachment not uploaded yet, reopened from storage: its own name and
  /// type, so a photo shows as a photo and a caption is not taken for a name.
  Future<ChatMessage> _withLocalFileDetails(
    ChatMessage message,
    ChatAttachment attachment,
    String assetId,
    Map<String, AssetCacheRow>? known,
  ) async {
    if (attachment.mimeType.trim().isNotEmpty) return message;
    AssetCacheRow? saved;
    try {
      saved = known == null
          ? await _assetCacheDao.getAssetCache(assetId)
          : known[assetId];
    } catch (e) {
      debugPrint('GET CHAT ASSET CACHE ERROR: $e');
    }
    if (saved == null) return message;
    final detailed = attachment.copyWith(
      fileName: saved.fileName,
      mimeType: saved.mimeType,
      sizeBytes: saved.sizeBytes,
      pixelWidth: saved.pixelWidth,
      pixelHeight: saved.pixelHeight,
    );
    return message.copyWith(
      attachment: detailed,
      kind: message.kind == ChatMessageKind.voice ||
              _metadataLooksAudio(detailed.mimeType, detailed.fileName)
          ? ChatMessageKind.voice
          : parseChatMessageKind(null, attachment: detailed),
    );
  }

  /// Asset ids whose voice metadata was already asked for this session
  /// (old notes have none: one request each, not one per screen).
  final Set<String> _voiceMetadataAsked = {};

  /// Keeps a voice note's length and waveform from the server, so the
  /// next open draws them from storage.
  Future<void> _saveVoiceMetadata(
    ChatMessage message,
    Duration? duration,
    Uint8List? waveform,
  ) async {
    try {
      if (duration != null && message.attachment?.duration == null) {
        await _messagesDao.updateMessageDuration(
          message.localId,
          duration.inMilliseconds,
        );
      }
      final account = await getCurrentUserId();
      if (waveform != null &&
          message.voiceWaveform == null &&
          account != null &&
          account.isNotEmpty) {
        await _messagesDao.saveVoiceWaveform(
          accountId: account,
          conversationId: message.conversationId,
          localId: message.localId,
          waveform: waveform,
        );
      }
    } catch (e) {
      debugPrint('CHAT: could not keep voice metadata: ${e.runtimeType}');
    }
  }

  // ============================================================
  // CHAT ASSETS
  // POST /api/v1/conversations/upload
  // POST /api/v1/conversations/download
  // Then PUT/GET the presigned MinIO URL. Do not call assets gRPC.
  // ============================================================

  Future<ChatAttachment> uploadConversationAsset({
    required String conversationId,
    required String ownerId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
    Duration? voiceDuration,
    Uint8List? voiceWaveform,
    int? pixelWidth,
    int? pixelHeight,
  }) {
    return _uploadConversationAsset(
      conversationId: conversationId,
      ownerId: ownerId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: bytes.length,
      voiceDuration: voiceDuration,
      voiceWaveform: voiceWaveform,
      pixelWidth: pixelWidth,
      pixelHeight: pixelHeight,
      put: (uploadUrl, mime) => _workspace.putPresignedBytes(
        uploadUrl: uploadUrl,
        mimeType: mime,
        bytes: bytes,
      ),
    );
  }

  /// Same upload as [uploadConversationAsset] (same permission request,
  /// checks and errors), but the file is streamed from disk instead of
  /// being held in memory: used for videos and other large files.
  Future<ChatAttachment> uploadConversationAssetFile({
    required String conversationId,
    required String ownerId,
    required String fileName,
    required String mimeType,
    required File file,
    Duration? voiceDuration,
    Uint8List? voiceWaveform,
    int? pixelWidth,
    int? pixelHeight,
  }) async {
    final int size;
    try {
      size = await file.length();
    } on FileSystemException {
      throw ChatServiceException(currentL10n().couldNotReadTheFile);
    }
    return _uploadConversationAsset(
      conversationId: conversationId,
      ownerId: ownerId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: size,
      voiceDuration: voiceDuration,
      voiceWaveform: voiceWaveform,
      pixelWidth: pixelWidth,
      pixelHeight: pixelHeight,
      put: (uploadUrl, mime) => _workspace.putPresignedFile(
        uploadUrl: uploadUrl,
        mimeType: mime,
        file: file,
      ),
    );
  }

  Future<ChatAttachment> _uploadConversationAsset({
    required String conversationId,
    required String ownerId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required Future<void> Function(String uploadUrl, String mime) put,
    Duration? voiceDuration,
    Uint8List? voiceWaveform,
    int? pixelWidth,
    int? pixelHeight,
  }) async {
    if (conversationId.trim().isEmpty) {
      throw ChatServiceException(currentL10n().somethingWentWrongTryAgain);
    }

    if (sizeBytes <= 0) {
      throw ChatServiceException(currentL10n().chatFileEmpty);
    }

    if (sizeBytes > maxChatAssetBytes) {
      throw ChatServiceException(currentL10n().chatFileOverLimit);
    }

    final mime = serverMimeTypeFor(mimeType);

    if (mime.isEmpty || !isAllowedChatAssetMimeType(mime)) {
      // The assets service rejects MIME types outside its allow-list with a
      // 400 — fail fast locally so the attachment bubble gets a clean,
      // accurate error instead of a confusing server round-trip.
      throw ChatServiceException(
        currentL10n().chatFileTypeNotSupported,
      );
    }

    final name = fileName.trim().isEmpty ? 'file' : fileName.trim();

    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .post(
              Uri.parse('$baseUrl/api/v1/conversations/upload'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'conversation_id': conversationId.trim(),
                'owner_id': ownerId.trim(),
                'file_name': name,
                'mime_type': mime,
                'size_bytes': sizeBytes,
                ...voiceUploadFields(
                  mimeType: mime,
                  duration: voiceDuration,
                  waveform: voiceWaveform,
                ),
                ...pictureUploadFields(
                  mimeType: mime,
                  width: pixelWidth,
                  height: pixelHeight,
                  duration: voiceDuration,
                ),
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('CHAT UPLOAD URL', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final map = nested is Map ? Map<String, dynamic>.from(nested) : decoded;

      final assetId = (map['asset_id'] ??
              map['assetId'] ??
              decoded['asset_id'] ??
              decoded['assetId'] ??
              '')
          .toString()
          .trim();

      final uploadUrl = (map['upload_url'] ??
              map['uploadUrl'] ??
              decoded['upload_url'] ??
              decoded['uploadUrl'] ??
              '')
          .toString()
          .trim();

      if (assetId.isEmpty || uploadUrl.isEmpty) {
        throw ChatServiceException(currentL10n().errorUploadUnavailable);
      }

      await put(uploadUrl, mime);

      await _cacheAssetMetadata(
        assetId: assetId,
        fileName: name,
        mimeType: mime,
        sizeBytes: sizeBytes,
      );

      return ChatAttachment(
        assetId: assetId,
        fileName: name,
        mimeType: mime,
        sizeBytes: sizeBytes,
        uploadProgress: 1,
        uploadState: ChatUploadState.uploaded,
      );
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message, statusCode: e.statusCode);
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('CHAT UPLOAD ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotUploadTheFile);
    }
  }

  /// [seqId] is REQUIRED: the backend authorizes a chat download by
  /// checking that the asset is attached to the message identified by
  /// conversation_id + seq_id. Omitting it serializes the proto default 0,
  /// which can never authorize a real message — and requesting download
  /// permission for a message whose asset pointer is nil can crash the
  /// messaging service. Messages without a server seq_id (still PENDING)
  /// must use their local file path instead of this endpoint.
  Future<WorkspaceAssetDownload> downloadConversationAsset({
    required String conversationId,
    required String assetId,
    required int seqId,
  }) async {
    if (conversationId.trim().isEmpty || assetId.trim().isEmpty) {
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }

    if (seqId <= 0) {
      throw ChatServiceException(
        currentL10n().chatAttachmentNotSentYet,
      );
    }

    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .post(
              Uri.parse('$baseUrl/api/v1/conversations/download'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'asset_id': assetId.trim(),
                'conversation_id': conversationId.trim(),
                'seq_id': seqId,
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('CHAT DOWNLOAD URL', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final nestedMap = nested is Map
          ? Map<String, dynamic>.from(nested)
          : const <String, dynamic>{};

      // A voice note's length and waveform, when the sender's phone sent
      // them with the upload (assets.metadata).
      final metadata =
          nestedMap['metadata_json'] ??
          nestedMap['metadataJson'] ??
          nestedMap['metadata'] ??
          decoded['metadata_json'] ??
          decoded['metadata'];
      final voice = parseVoiceAssetMetadata(metadata);
      // Likewise a photo's or video's size, and a video's length.
      final picture = parsePictureAssetMetadata(metadata);

      final url = (decoded['download_url'] ??
              decoded['downloadUrl'] ??
              nestedMap['download_url'] ??
              nestedMap['downloadUrl'] ??
              '')
          .toString()
          .trim();

      if (url.isEmpty) {
        throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
      }

      final info = WorkspaceAssetDownload(
        assetId: (decoded['asset_id'] ??
                decoded['assetId'] ??
                nestedMap['asset_id'] ??
                nestedMap['id'] ??
                assetId)
            .toString(),
        url: url,
        fileName: (decoded['file_name'] ??
                decoded['fileName'] ??
                nestedMap['file_name'] ??
                nestedMap['original_filename'] ??
                '')
            .toString(),
        fileType: (decoded['mime_type'] ??
                decoded['mimeType'] ??
                nestedMap['mime_type'] ??
                nestedMap['file_type'] ??
                '')
            .toString(),
        sizeBytes: _asInt(
          decoded['size_bytes'] ??
              decoded['sizeBytes'] ??
              nestedMap['size_bytes'],
        ),
        duration: voice.duration ?? picture.duration,
        waveform: voice.waveform,
        pixelWidth: picture.width,
        pixelHeight: picture.height,
      );

      await _cacheAssetMetadata(
        assetId: info.assetId.isNotEmpty ? info.assetId : assetId.trim(),
        fileName: info.fileName,
        mimeType: info.fileType,
        sizeBytes: info.sizeBytes,
        pixelWidth: info.pixelWidth,
        pixelHeight: info.pixelHeight,
      );

      return info;
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message, statusCode: e.statusCode);
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('CHAT DOWNLOAD ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }
  }

  int _asInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  Future<Uint8List> fetchPresignedBytes(String url) {
    return _workspace.fetchPresignedBytes(url);
  }

  /// Streams a presigned download into [target]; see
  /// [WorkspaceService.downloadPresignedToFile].
  Future<int> downloadPresignedToFile({
    required String url,
    required File target,
    int expectedBytes = 0,
    void Function(int received, int total)? onProgress,
  }) {
    return _workspace.downloadPresignedToFile(
      presignedUrl: url,
      target: target,
      expectedBytes: expectedBytes,
      onProgress: onProgress,
    );
  }

  /// Downloads an attachment via presigned URL if not already cached, saves
  /// it to the local app documents directory under chat_assets, records it
  /// in AssetCacheDao, and returns the local File.
  Future<File> downloadAndCacheAttachmentFile({
    required String conversationId,
    required String assetId,
    required int seqId,
    String? fallbackFileName,
    String? fallbackMimeType,
  }) async {
    final cleanAssetId = assetId.trim();
    if (cleanAssetId.isEmpty || cleanAssetId.startsWith('local_file:')) {
      throw ChatServiceException(currentL10n().errorNotFound);
    }

    // 1. Return immediately if already cached on disk
    final cached = await _assetCacheDao.getAssetCache(cleanAssetId);
    if (cached?.localPath != null && cached!.localPath!.trim().isNotEmpty) {
      final existingFile = File(cached.localPath!);
      if (await existingFile.exists() && await existingFile.length() > 0) {
        return existingFile;
      }
    }

    // 2. Fetch presigned download information from API
    final info = await downloadConversationAsset(
      conversationId: conversationId,
      assetId: cleanAssetId,
      seqId: seqId,
    );

    // 3. Ensure local storage directory exists
    final dir = await getApplicationDocumentsDirectory();
    final assetDir = Directory('${dir.path}/chat_assets');
    if (!await assetDir.exists()) {
      await assetDir.create(recursive: true);
    }

    final resolvedName = info.fileName.trim().isNotEmpty
        ? info.fileName.trim()
        : (fallbackFileName != null && fallbackFileName.trim().isNotEmpty)
            ? fallbackFileName.trim()
            : cleanAssetId;

    final resolvedMime = info.fileType.trim().isNotEmpty
        ? info.fileType.trim()
        : (fallbackMimeType != null && fallbackMimeType.trim().isNotEmpty)
            ? fallbackMimeType.trim()
            : '';

    final safeName = _safeStoredFileName(
      assetId: cleanAssetId,
      fileName: resolvedName,
      mimeType: resolvedMime,
    );

    final file = File('${assetDir.path}/$safeName');

    // 4. Fetch from storage. Videos and other large files stream straight
    // to disk (no full copy in memory, size-aware timeout); everything else
    // is fetched as before.
    final int written;
    if (sendsFromFile(mimeType: resolvedMime, sizeBytes: info.sizeBytes)) {
      try {
        written = await _workspace.downloadPresignedToFile(
          presignedUrl: info.url,
          target: file,
          expectedBytes: info.sizeBytes,
        );
      } on WorkspaceServiceException catch (e) {
        throw ChatServiceException(e.message, statusCode: e.statusCode);
      }
    } else {
      final bytes = await fetchPresignedBytes(info.url);
      if (bytes.isEmpty) {
        throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
      }
      await file.writeAsBytes(bytes, flush: true);
      written = bytes.length;
    }

    final resolvedSize = info.sizeBytes > 0 ? info.sizeBytes : written;

    await _assetCacheDao.upsertAssetMetadata(
      AssetCacheRow(
        assetId: cleanAssetId,
        fileName: resolvedName,
        mimeType: resolvedMime.isNotEmpty ? resolvedMime : null,
        sizeBytes: resolvedSize,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );

    await _assetCacheDao.markDownloaded(cleanAssetId, file.path);
    return file;
  }

  /// Returns the cached file on disk for [assetId] if available and non-empty.
  Future<File?> getCachedAttachmentFile(String assetId) async {
    final cleanAssetId = assetId.trim();
    if (cleanAssetId.isEmpty || cleanAssetId.startsWith('local_file:')) {
      return null;
    }
    try {
      final cached = await _assetCacheDao.getAssetCache(cleanAssetId);
      if (cached?.localPath != null && cached!.localPath!.trim().isNotEmpty) {
        final file = File(cached.localPath!);
        if (await file.exists() && await file.length() > 0) {
          return file;
        }
      }
    } catch (_) {}
    return null;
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
      case 'video/mp4':
        return 'mp4';
      case 'video/quicktime':
        return 'mov';
      case 'video/webm':
        return 'webm';
      case 'video/x-msvideo':
        return 'avi';
      default:
        return '';
    }
  }

  // ============================================================
  // USER SEARCH
  // POST /api/v1/users/search  { query, page, page_size }
  // ============================================================

  /// Candidates fetched per search. The backend returns substring matches
  /// alphabetically, so a wider page gives [rankUserMatches] a better chance
  /// of seeing the closest matches; page_size is not capped server-side.
  static const int userSearchPageSize = 50;

  /// Results are deduplicated and ordered best match first.
  Future<List<ChatUserSummary>> searchUsers(
    String query, {
    int page = 1,
    int pageSize = userSearchPageSize,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .post(
              Uri.parse('$baseUrl/api/v1/users/search'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'query': q,
                'page': page,
                'page_size': pageSize,
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('SEARCH USERS', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      dynamic raw = decoded['users'] ?? decoded['data'];
      if (raw is Map) {
        raw = raw['users'] ?? raw['data'];
      }
      if (raw is! List) return const [];

      final users = raw
          .whereType<Map>()
          .map((e) => ChatUserSummary.fromJson(Map<String, dynamic>.from(e)))
          .where((u) => u.id.isNotEmpty)
          .toList();
      // Each result names the user's current photo: their avatar loads
      // without a profile lookup per row.
      for (final user in users) {
        if (user.profileImageId != null) {
          UserAvatarCache.instance.rememberPhotoId(user.id, user.profileImageId);
        }
      }
      return rankUserMatches(q, users);
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message, statusCode: e.statusCode);
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('SEARCH USERS ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotSearchUsers);
    }
  }

  // ============================================================
  // CREATE CONVERSATION
  // POST /api/v1/conversations
  // ============================================================

  /// POST /api/v1/conversations — creates the conversation and returns the
  /// SERVER-GENERATED conversation_id (never a client id).
  ///
  /// Contract note: creation is not safely idempotent (the backend performs
  /// no direct-conversation de-dup), so this method deliberately sends a
  /// single request and never retries with alternate payload shapes.
  Future<String> createConversation({
    required ChatType type,
    required String title,
    String description = '',
    required List<String> memberIds,
  }) async {
    final ids = memberIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList();

    final isGroup = type == ChatType.group;
    final trimmedTitle = title.trim();
    final trimmedDescription = description.trim();

    // Exactly ONE canonical request is sent (see method contract note above):
    // conversation_type = CONVERSATION_TYPE_* enum + members_ids + optional
    // title/description. The older multi-shape retry (camelCase key with
    // lowercase enum aliases) was invalid per the protobuf contract, and
    // retrying a non-idempotent create could yield duplicate conversations.
    final body = <String, dynamic>{
      'conversation_type': chatTypeToApi(type),
      if (trimmedTitle.isNotEmpty) 'title': trimmedTitle,
      if (isGroup && trimmedDescription.isNotEmpty)
        'description': trimmedDescription,
      'members_ids': ids,
    };

    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .post(
              Uri.parse('$baseUrl/api/v1/conversations'),
              headers: await _authHeaders(),
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('CREATE CONVERSATION', response);

      final id = _conversationIdFromResponse(response);
      if (id.isNotEmpty) {
        try {
          await _conversationsDao.insertConversationIfAbsent(ConversationRow(
            id: id,
            type: chatTypeToApi(type),
            title: trimmedTitle,
            description: trimmedDescription,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ));
        } catch (error) {
          // The server already created the chat. Its details/update can
          // repair the local cache without repeating the non-idempotent POST.
          debugPrint('CREATE CONVERSATION CACHE ERROR: $error');
        }
        return id;
      }

      _ensureSuccess(response);
      throw ChatServiceException(currentL10n().couldNotCreateTheConversation);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('CREATE CONVERSATION ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotCreateTheConversation);
    }
  }

  String _conversationIdFromResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode != 409) return '';
    }

    try {
      final decoded = _decodeMap(response);
      final nested = decoded['conversation'];
      final map = nested is Map ? Map<String, dynamic>.from(nested) : decoded;

      final id = (map['conversation_id'] ??
              map['conversationId'] ??
              map['id'] ??
              decoded['conversation_id'] ??
              decoded['conversationId'] ??
              decoded['id'] ??
              '')
          .toString()
          .trim();

      if (id.isNotEmpty) return id;
    } catch (_) {}

    final location = response.headers['location'] ?? response.headers['Location'];
    if (location != null && location.trim().isNotEmpty) {
      final parts = location.split('/');
      final tail = parts.isEmpty ? '' : parts.last.trim();
      if (tail.isNotEmpty) return tail;
    }

    return '';
  }

  Future<List<ChatConversation>> _withLastMessagePreviews(
    List<ChatConversation> conversations,
  ) async {
    final ids = conversations
        .map((c) => c.id)
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.isEmpty) return conversations;

    final latestMessages =
        await _messagesDao.getLatestMessagesForConversations(ids);
    if (latestMessages.isEmpty) return conversations;
    final currentUserId = await getCurrentUserId() ?? '';

    return conversations.map((conversation) {
      final row = latestMessages[conversation.id];
      if (row == null) return conversation;

      final preview = ChatMessage.fromRow(row, currentUserId: '').previewText;
      final timestamp = parseServerDateTime(row.createdAt) ??
          parseServerDateTime(row.updatedAt) ??
          conversation.timestamp;

      return conversation.copyWith(
        lastMessage: preview,
        timestamp: timestamp,
        // The stored status of that same row: what the chat screen shows.
        lastMessageStatus:
            ChatConversation.lastMessageStatusFor(row, currentUserId),
        lastMessageSenderId: row.senderId,
      );
    }).toList();
  }

  Future<List<ChatConversation>> getCachedConversations() async {
    try {
      final currentUserId = await getCurrentUserId() ?? '';
      final rows = await _conversationsDao.getAllConversations();
      if (rows.isEmpty) {
        _setUnreadIndicator(false);
        return const [];
      }

      final conversations = <ChatConversation>[];

      // Two batched queries instead of one per conversation + one per member.
      final membersByConversation =
          await _membersDao.getMembersForConversations(
        [for (final row in rows) row.id],
      );
      final usersById = await _usersDao.getUsersByIds([
        for (final members in membersByConversation.values)
          for (final m in members) m.userId,
      ]);

      for (final row in rows) {
        final memberRows =
            membersByConversation[row.id] ?? const <ConversationMemberRow>[];
        final names = <String, String>{};

        for (final m in memberRows) {
          final cachedUser = usersById[m.userId];
          if (cachedUser != null) {
            final display = (cachedUser.displayName ?? '').trim();
            final username = (cachedUser.username ?? '').trim();
            names[m.userId] = display.isNotEmpty ? display : username;
          }
        }

        final conv = ChatConversation.fromRow(
          row,
          memberRows: memberRows,
          names: names,
          currentUserId: currentUserId,
        );

        var name = conv.name.trim();

        if (conv.type == ChatType.direct) {
          for (final m in conv.members) {
            if (m.userId == currentUserId) continue;

            final personName = (names[m.userId] ?? m.displayName).trim();

            if (personName.isNotEmpty) {
              name = personName;
              break;
            }
          }
        }

        conversations.add(
          conv.copyWith(name: name.isEmpty ? 'Conversation' : name),
        );
      }

      final withPreviews = await _withLastMessagePreviews(conversations);
      final unreadCounts =
          await getUnreadCounts(withPreviews.map((c) => c.id).toList());
      _setUnreadIndicator(unreadCounts.values.any((count) => count > 0));

      return withPreviews
          .map((c) => c.copyWith(unreadCount: unreadCounts[c.id] ?? 0))
          .toList();
    } catch (e) {
      debugPrint('GET CACHED CONVERSATIONS ERROR: $e');
      return const [];
    }
  }

  Future<ChatData> getCachedChats() async {
    final conversations = await getCachedConversations();
    return ChatData(conversations: conversations);
  }

  Future<List<ChatConversation>> getConversations() async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .get(
              Uri.parse('$baseUrl/api/v1/conversations'),
              headers: await _authHeaders(),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('GET CONVERSATIONS', response);
      _ensureSuccess(response);

      if (response.body.trim().isEmpty) {
        return await getCachedConversations();
      }

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (e) {
        debugPrint('GET CONVERSATIONS JSON ERROR: $e');
        return await getCachedConversations();
      }

      dynamic raw;
      if (decoded is List) {
        raw = decoded;
      } else if (decoded is Map) {
        raw = decoded['conversations'] ??
            decoded['data'] ??
            decoded['items'] ??
            decoded['chats'];

        if (raw is Map) {
          raw = raw['conversations'] ??
              raw['data'] ??
              raw['items'] ??
              raw['chats'];
        }
      }

      if (raw is! List) {
        return await getCachedConversations();
      }

      _lastChatsFetchAt = DateTime.now();
      final conversations = <ChatConversation>[];

      final currentUserId = await getCurrentUserId() ?? '';

      for (final item in raw) {
        if (item is! Map) continue;

        try {
          final conversation = ChatConversation.fromJson(
            Map<String, dynamic>.from(item),
          );

          if (conversation.id.isNotEmpty) {
            conversations.add(conversation);
            await _conversationsDao.upsertConversation(conversation.toRow());

            // REST rosters are authoritative: _applyAuthoritativeRoster replaces
            // local members, preserves/merges volatile cursors, marks roster complete,
            // and applies canonical read watermark.
            await _applyAuthoritativeRoster(
              conversation.id,
              [
                for (final member in conversation.members)
                  member.toRow(conversation.id),
              ],
              currentUserId,
            );
          }
        } catch (e) {
          debugPrint('SKIP CONVERSATION PARSE ERROR: $e');
        }
      }

      return conversations;
    } on ChatServiceException {
      rethrow;
    } catch (e) {
      debugPrint('GET CONVERSATIONS ERROR (falling back to cache): $e');

      final cached = await getCachedConversations();
      if (cached.isNotEmpty) return cached;

      throw ChatServiceException(currentL10n().couldNotLoadChats);
    }
  }

  /// The chat-list refresh in progress, shared by every caller (chat list,
  /// tab bar dot, frame handlers) so overlapping triggers cost one fetch.
  Future<ChatData>? _chatsInFlight;

  /// When the server last answered GET /conversations successfully (null:
  /// not this session). Lets screens skip a refresh while the list is fresh.
  DateTime? get lastChatsFetchAt => _lastChatsFetchAt;
  DateTime? _lastChatsFetchAt;

  /// Server-refreshed conversation list (falls back to the local cache when
  /// the server can't be reached). Concurrent calls share one refresh.
  Future<ChatData> fetchChats() {
    // The callback must return nothing: returning the removed future (this
    // very future) would make whenComplete wait on itself forever.
    return _chatsInFlight ??= _fetchChatsOnce().whenComplete(() {
      _chatsInFlight = null;
    });
  }

  Future<ChatData> _fetchChatsOnce() async {
    final currentUserId = await getCurrentUserId() ?? '';
    var conversations = await getConversations();

    final ids = <String>{};

    for (final conversation in conversations) {
      for (final member in conversation.members) {
        if (member.userId.isNotEmpty) ids.add(member.userId);
      }
    }

    final names = ids.isEmpty
        ? const <String, String>{}
        : await getUserNamesBatch(ids.toList());

    conversations = conversations.map((conversation) {
      var name = conversation.name.trim();

      if (conversation.type == ChatType.direct) {
        for (final member in conversation.members) {
          if (member.userId == currentUserId) continue;

          final personName = (names[member.userId] ?? member.displayName).trim();

          if (personName.isNotEmpty) {
            name = personName;
            break;
          }
        }
      } else if (name.isEmpty) {
        name = 'Conversation';
      }

      final members = conversation.members.map((member) {
        final display = member.displayName.trim().isNotEmpty
            ? member.displayName
            : (names[member.userId] ?? member.username);

        return ChatMember(
          userId: member.userId,
          username: member.username,
          displayName: display,
          avatarUrl: member.avatarUrl,
          role: member.role,
          isMe: currentUserId.isNotEmpty && member.userId == currentUserId,
          email: member.email,
          phoneNumber: member.phoneNumber,
          bio: member.bio,
        );
      }).toList();

      return conversation.copyWith(
        name: name,
        members: members,
        isOnline: false,
      );
    }).toList();

    conversations = await _withLastMessagePreviews(conversations);

    final unreadCounts = await getUnreadCounts(
      conversations.map((c) => c.id).toList(),
    );

    _setUnreadIndicator(unreadCounts.values.any((count) => count > 0));

    conversations = conversations
        .map((c) => c.copyWith(unreadCount: unreadCounts[c.id] ?? 0))
        .toList();

    return ChatData(conversations: conversations);
  }

  Future<List<ChatConversation>> fetchConversations() async {
    return (await fetchChats()).conversations;
  }

  /// The conversation from the server, or its cached copy when the server
  /// can't be reached (403/404 prune the cache and throw).
  Future<ChatConversation> getConversation(String id) =>
      _getConversation(id, fallbackToCache: true);

  /// Like [getConversation] but never answers from the cache: it throws
  /// when the server can't be reached. Screens that already show the
  /// cached copy use it to know whether what they got is the server's
  /// (authoritative, e.g. about what a profile now shares) or nothing new.
  Future<ChatConversation> getConversationFromServer(String id) =>
      _getConversation(id, fallbackToCache: false);

  /// Makes sure [id] is stored locally (conversation row and members), so
  /// its messages can be saved: messages reference their conversation.
  /// Fetches it from the server, without member profiles, only when it is
  /// missing. Used by the push handler for a chat this device hasn't seen.
  Future<void> ensureConversationStored(String id) async {
    if (await _conversationsDao.getConversationById(id) != null) return;
    await _getConversation(id, fallbackToCache: false, enrich: false);
  }

  Future<ChatConversation> _getConversation(
    String id, {
    required bool fallbackToCache,
    bool enrich = true,
  }) async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .get(
              Uri.parse('$baseUrl/api/v1/conversations/$id'),
              headers: await _authHeaders(),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('GET CONVERSATION', response);
      _ensureSuccess(response);

      final conversation = ChatConversation.fromJson(_decodeMap(response));
      if (conversation.id != id) {
        throw ChatServiceException(currentL10n().couldNotLoadConversationDetails);
      }
      await _conversationsDao.upsertConversation(conversation.toRow());

      final currentUserId = await getCurrentUserId() ?? '';
      await _applyAuthoritativeRoster(
        conversation.id,
        [
          for (final member in conversation.members)
            member.toRow(conversation.id),
        ],
        currentUserId,
      );
      if (!enrich) return conversation;
      final ids = conversation.members
          .map((m) => m.userId)
          .where((userId) => userId.isNotEmpty)
          .toList();

      final names =
          ids.isEmpty ? const <String, String>{} : await getUserNamesBatch(ids);

      var members = conversation.members.map((member) {
        final display = member.displayName.trim().isNotEmpty
            ? member.displayName
            : (names[member.userId] ?? member.username);

        return ChatMember(
          userId: member.userId,
          username: member.username,
          displayName: display,
          avatarUrl: member.avatarUrl,
          role: member.role,
          isMe: currentUserId.isNotEmpty && member.userId == currentUserId,
          email: member.email,
          phoneNumber: member.phoneNumber,
          bio: member.bio,
        );
      }).toList();

      members = await enrichMembers(members);

      var name = conversation.name.trim();

      if (conversation.type == ChatType.direct) {
        for (final member in members) {
          if (member.userId == currentUserId) continue;

          final personName = member.displayName.trim();

          if (personName.isNotEmpty) {
            name = personName;
            break;
          }
        }
      }

      return conversation.copyWith(
        name: name.isEmpty ? conversation.name : name,
        members: members,
      );
    } catch (e) {
      // 4xx is an AUTHORITATIVE answer about the conversation itself:
      // 404 = deleted server-side, 403 = we are no longer a member.
      // Falling back to the cache would resurrect a ghost, so the local
      // copy is pruned and the error is rethrown. (401 is excluded — an
      // expired-token race says nothing about membership.)
      if (e is ChatServiceException &&
          (e.statusCode == 403 || e.statusCode == 404)) {
        debugPrint(
          'GET CONVERSATION: server answered ${e.statusCode} for $id — '
          'pruning the stale local copy',
        );
        await _conversationsDao.deleteConversation(id);
        unawaited(VoiceDraftStore.forget(id));
        rethrow;
      }

      if (!fallbackToCache) {
        if (e is ChatServiceException) rethrow;
        throw ChatServiceException(currentL10n().couldNotLoadConversationDetails);
      }

      debugPrint('GET CONVERSATION ERROR (falling back to cache): $e');

      final cachedRow = await _conversationsDao.getConversationById(id);

      if (cachedRow != null) {
        final memberRows = await _membersDao.getMembers(id);
        final currentUserId = await getCurrentUserId() ?? '';
        final names = <String, String>{};

        for (final m in memberRows) {
          final cachedUser = await _usersDao.getUserById(m.userId);
          if (cachedUser != null) {
            names[m.userId] = cachedUser.displayName ?? cachedUser.username ?? '';
          }
        }

        return ChatConversation.fromRow(
          cachedRow,
          memberRows: memberRows,
          names: names,
          currentUserId: currentUserId,
        );
      }

      if (e is ChatServiceException) rethrow;

      throw ChatServiceException(currentL10n().couldNotLoadConversationDetails);
    }
  }

  /// This account's local copy of conversation [id] for an instant first
  /// frame (no network): title, members and their cached profiles. Names,
  /// usernames and roles always come from the cache; bio, email and phone
  /// only from a full profile fetched within [profileFreshFor] (the same
  /// window [enrichMembers] trusts), and [freshProfileIds] lists whose
  /// they are. Anything older stays empty until the server answers, so a
  /// detail someone has since hidden is never shown from an old copy.
  /// Null when nothing is cached (or no session).
  Future<({ChatConversation conversation, Set<String> freshProfileIds})?>
      getCachedConversationDetails(String id) async {
    try {
      final row = await _conversationsDao.getConversationById(id);
      if (row == null) return null;
      final currentUserId = await getCurrentUserId() ?? '';
      final memberRows = await _membersDao.getMembers(id);
      final users = await _usersDao.getUsersByIds([
        for (final m in memberRows) m.userId,
      ]);

      final names = <String, String>{};
      for (final m in memberRows) {
        final user = users[m.userId];
        if (user == null) continue;
        final display = (user.displayName ?? '').trim();
        names[m.userId] =
            display.isNotEmpty ? display : (user.username ?? '').trim();
      }

      final conv = ChatConversation.fromRow(
        row,
        memberRows: memberRows,
        names: names,
        currentUserId: currentUserId,
      );

      final now = DateTime.now().toUtc();
      final fresh = <String>{};
      final members = conv.members.map((member) {
        final user = users[member.userId];
        if (user == null) {
          return member.copyWith(email: '', phoneNumber: '', bio: '');
        }
        final fetchedAt = DateTime.tryParse(user.fetchedAt)?.toUtc();
        // A summary-only row has no bio: not a full profile (as in
        // enrichMembers).
        final isFresh = fetchedAt != null &&
            now.difference(fetchedAt) <= profileFreshFor &&
            user.bio != null;
        if (isFresh) fresh.add(member.userId);
        final username = (user.username ?? '').trim();
        final display = (user.displayName ?? '').trim();
        return member.copyWith(
          username: username.isNotEmpty ? username : member.username,
          displayName: display.isNotEmpty ? display : member.displayName,
          email: isFresh ? (user.email ?? '') : '',
          phoneNumber: isFresh ? (user.phone ?? '') : '',
          bio: isFresh ? (user.bio ?? '') : '',
        );
      }).toList();

      var name = conv.name.trim();
      if (conv.type == ChatType.direct) {
        for (final m in members) {
          if (m.userId == currentUserId) continue;
          final personName = m.displayName.trim();
          if (personName.isNotEmpty) {
            name = personName;
            break;
          }
        }
      }

      return (
        conversation: conv.copyWith(
          name: name.isEmpty ? conv.name : name,
          members: members,
        ),
        freshProfileIds: fresh,
      );
    } catch (e) {
      debugPrint('CACHED CONVERSATION DETAILS UNAVAILABLE: $e');
      return null;
    }
  }

  Future<void> updateConversation({
    required String id,
    required String title,
    String description = '',
  }) async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .put(
              Uri.parse('$baseUrl/api/v1/conversations/$id'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'title': title.trim(),
                'description': description.trim(),
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('UPDATE CONVERSATION', response);
      _ensureSuccess(response);

      // Persist the mutation locally as well: without this the change
      // lived only in the caller's in-memory object and vanished on
      // restart if no conversation-list fetch happened in between.
      final local = await _conversationsDao.getConversationById(id);
      if (local != null) {
        await _conversationsDao.upsertConversation(
          ConversationRow(
            id: local.id,
            type: local.type,
            // Mirror exactly what the server accepted.
            title: title.trim(),
            description: description.trim(),
            createdAt: local.createdAt,
          ),
        );
      }
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPDATE CONVERSATION ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotUpdateTheConversation);
    }
  }

  Future<void> deleteConversation(String id) async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .delete(
              Uri.parse('$baseUrl/api/v1/conversations/$id'),
              headers: await _authHeaders(),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('DELETE CONVERSATION', response);
      _ensureSuccess(response);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('DELETE CONVERSATION ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotDeleteTheConversation);
    }

    // Mirror the server state locally only after it confirmed the delete.
    // The previous `finally` wipe destroyed the local history even when the
    // REST call failed — e.g. a direct-chat member always gets 403 (only
    // admin/owner may delete, contract §3). ConversationsDao cascades
    // members + messages.
    await _conversationsDao.deleteConversation(id);
    unawaited(VoiceDraftStore.forget(id));
    await refreshUnreadIndicator();
  }

  Future<void> addUsers({
    required String conversationId,
    required List<String> userIds,
  }) async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .post(
              Uri.parse(
                  '$baseUrl/api/v1/conversations/$conversationId/members'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'user_ids': userIds
                    .map((id) => id.trim())
                    .where((id) => id.isNotEmpty)
                    .toList(),
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('ADD CONVERSATION USERS', response);
      _ensureSuccess(response);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('ADD CONVERSATION USERS ERROR: $e');
      throw ChatServiceException(currentL10n().chatCouldNotAddMembers);
    }
  }

  Future<void> removeUsers({
    required String conversationId,
    required List<String> userIds,
  }) async {
    try {
      Future<http.Response> send() async {
        final request = http.Request(
          'DELETE',
          Uri.parse(
            '$baseUrl/api/v1/conversations/$conversationId/members',
          ),
        );
        request.headers.addAll(await _authHeaders());
        request.body = jsonEncode({
          'user_ids': userIds
              .map((id) => id.trim())
              .where((id) => id.isNotEmpty)
              .toList(),
        });

        final streamed = await _client.send(request).timeout(
              const Duration(seconds: 15),
            );
        return http.Response.fromStream(streamed);
      }

      final response = await _withAuthRefresh(send);

      _debugResponse('REMOVE CONVERSATION USERS', response);
      _ensureSuccess(response);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('REMOVE CONVERSATION USERS ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotRemoveTheMember);
    }
  }

  Future<void> updateMemberRole({
    required String conversationId,
    required String memberId,
    required ConversationRole role,
  }) async {
    try {
      final response = await _withAuthRefresh(
        () async => await _client
            .put(
              Uri.parse(
                '$baseUrl/api/v1/conversations/$conversationId/members/$memberId/role',
              ),
              headers: await _authHeaders(),
              body: jsonEncode({'role': role.backendValue}),
            )
            .timeout(const Duration(seconds: 15)),
      );

      _debugResponse('UPDATE MEMBER ROLE', response);
      _ensureSuccess(response);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPDATE CONVERSATION MEMBER ROLE ERROR: $e');
      throw ChatServiceException(currentL10n().couldNotChangeTheRole);
    }
  }

  // ============================================================
  // WEBSOCKET
  // ============================================================

  /// Single-flight: concurrent callers share ONE WebSocket.connect attempt.
  /// Without this, two callers racing past the isConnected check could both
  /// open a socket — the loser's connection would leak (no listener, never
  /// closed, still receiving frames and holding a backend session).
  Future<void> connect() {
    final inFlight = _connectInFlight;
    if (inFlight != null) return inFlight;

    // While the app is in the background its socket stays closed (see
    // ChatConnectionManager.backgroundCloseAfter): a frozen socket would
    // make the backend skip the push. The push handler delivers instead,
    // and resume reconnects.
    if (!backgroundTask && !_connectionManager.isForeground) {
      return Future.error(
        ChatServiceException('Not connecting while the app is in the background.'),
      );
    }

    final attempt = _openSocket();
    _connectInFlight = attempt;
    // The derived future only clears the slot; callers observe the error
    // through `attempt` itself, so this one must not surface as unhandled.
    attempt.whenComplete(() {
      if (identical(_connectInFlight, attempt)) _connectInFlight = null;
    }).ignore();
    return attempt;
  }

  /// [retriedAfterRefresh] is true on the single handshake retry that follows
  /// a successful token refresh, so a second 401 fails instead of looping.
  Future<void> _openSocket({bool retriedAfterRefresh = false}) async {
    if (isConnected) return;

    var token = await _tokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      throw ChatAuthException(
        currentL10n().errorSessionExpired,
      );
    }

    // A known-expired token would only earn a 401; refresh first (through
    // the app-wide single-flight coordinator) so reconnects after a long
    // pause don't burn a handshake.
    if (!retriedAfterRefresh && _isExpiredJwt(token)) {
      final result = await _refreshAccessTokenOnce();
      if (result == RefreshResult.sessionExpired) {
        throw ChatAuthException(currentL10n().errorSessionExpired);
      }
      if (result == RefreshResult.temporaryFailure) {
        throw ChatServiceException(currentL10n().errorNetwork);
      }
      token = await _tokenStorage.getAccessToken();
      if (token == null || token.isEmpty) {
        throw ChatAuthException(currentL10n().errorSessionExpired);
      }
    }

    try {
      debugPrint('CHAT_DIAG: CONNECT START');
      debugPrint('CHAT_DIAG: WS URL = $wsUrl');

      _socket = await _connectWebSocket(
        wsUrl,
        {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      _socket!.pingInterval = socketPingInterval;

      debugPrint('CHAT_DIAG: WS CONNECTED');
    } on SocketException {
      throw ChatServiceException(
        currentL10n().errorNetwork,
      );
    } on TimeoutException {
      throw ChatServiceException(currentL10n().errorNetwork);
    } catch (e, stack) {
      debugPrint('CHAT WS CONNECT ERROR: $e');
      debugPrint('CHAT_DIAG: ORIGINAL STACK TRACE = $stack');

      if (_isUnauthorizedHandshake(e)) {
        if (retriedAfterRefresh) {
          // A 401 even with a freshly issued token: retrying can't help.
          throw ChatAuthException(currentL10n().errorSessionExpired);
        }
        // Single-flight refresh: the backend rotates (single-use) refresh
        // tokens, so this must never race a REST-triggered refresh — the
        // loser's failure clears the stored tokens (forced logout).
        final result = await _refreshAccessTokenOnce();
        if (result == RefreshResult.refreshed) {
          // Retry the handshake directly. Calling connect() here would hand
          // back THIS in-flight attempt (_connectInFlight) and await itself
          // forever, wedging every later connect() and the reconnect loop.
          return _openSocket(retriedAfterRefresh: true);
        }
        if (result == RefreshResult.sessionExpired) {
          throw ChatAuthException(currentL10n().errorSessionExpired);
        }
      }

      throw ChatServiceException(currentL10n().errorNetwork);
    }

    final socket = _socket!;
    _socketSub = socket.listen(
      _onSocketData,
      onError: (error) {
        debugPrint('CHAT WS ERROR: $error');
        _onSocketLost(socket, 'socket error');
      },
      onDone: () {
        debugPrint(
          'CHAT WS CLOSED: ${socket.closeCode} ${socket.closeReason}',
        );
        _onSocketLost(socket, 'socket closed (${socket.closeCode})');
      },
      cancelOnError: false,
    );

    _clearSendAckTimers();
    _flushPendingAcks();

    // A background task only syncs the conversation it was woken for; the
    // app catches up everything and sends its outbox when it is opened.
    if (backgroundTask) return;

    // Contract §14.6: on (re)connect — after the ack backlog flush — send
    // everything still PENDING via SEND_BATCH with the original local_ids.
    // Runs in the background so callers of connect() are not delayed.
    // Then the attachments whose upload was cut short when the app closed:
    // last, so their work does not slow the messages down.
    unawaited(
      _flushOutboxOnConnect(socket)
          .then((_) => attachments.resume())
          .catchError((Object e) {
        debugPrint('CHAT: connect outbox failed: ${e.runtimeType}');
      }),
    );

    // Recover messages missed while disconnected across all locally cached conversations.
    unawaited(syncActiveConversations());
  }

  /// An existing one-to-one conversation with [peerUserId], if one is
  /// cached. The backend does not deduplicate direct chats, so the client
  /// reuses an existing thread instead of creating a duplicate.
  static ChatConversation? findDirectConversationWith(
    Iterable<ChatConversation> conversations,
    String peerUserId,
  ) {
    final peer = peerUserId.trim();
    if (peer.isEmpty) return null;
    for (final conversation in conversations) {
      if (conversation.type != ChatType.direct) continue;
      if (conversation.members.length > 2) continue;
      if (conversation.members.any((m) => m.userId.trim() == peer)) {
        return conversation;
      }
    }
    return null;
  }

  static bool _isUnauthorizedHandshake(Object error) {
    if (error is WebSocketException && error.httpStatusCode == 401) {
      return true;
    }
    final errStr = error.toString();
    return errStr.contains('401') || errStr.contains('UNAUTHENTICATED');
  }

  static Future<WebSocket> _defaultWebSocketConnector(
    String url,
    Map<String, dynamic> headers,
  ) =>
      WebSocket.connect(url, headers: headers);

  static bool _isExpiredJwt(String token) {
    try {
      return JwtDecoder.isExpired(token);
    } catch (_) {
      return false; // not a decodable JWT: let the handshake decide
    }
  }

  /// An unplanned socket loss. Ignored for a socket that was already
  /// replaced or intentionally closed; otherwise the connection manager
  /// schedules a jittered backoff reconnect.
  void _onSocketLost(WebSocket socket, String reason) {
    if (_disposed || !identical(_socket, socket)) return;
    // The stream can end before dart:io updates the socket's readyState.
    unawaited(_detachSocket());
    _connectionManager.handleConnectionLost(reason);
  }

  /// Observable connection state (connecting / connected / reconnecting /
  /// offline / authRequired).
  ValueListenable<ChatConnectionState> get connectionState =>
      _connectionManager.state;

  /// Starts automatic connection management for this session: connects now
  /// and reconnects on network return, app resume and after drops.
  /// Idempotent; called by the app shell once the user is signed in.
  Future<void> startConnectionManagement() => _connectionManager.start();

  /// Connects if not connected. Never throws — a failure schedules a
  /// backoff retry instead. Prefer this over [connect] in UI code.
  Future<void> ensureConnected() =>
      _connectionManager.ensureConnected('requested');

  /// Catches up all locally cached conversations sequentially on the
  /// serialized sync queue. Called upon socket connection
  /// establishment and pull-to-refresh to recover messages missed while
  /// disconnected.
  Future<void> syncActiveConversations() async {
    if (_disposed || !isConnected) return;
    try {
      final rows = await _conversationsDao.getAllConversations();
      debugPrint(
        'CHAT_DIAG: catch-up sync started for ${rows.length} conversation(s)',
      );
      for (final row in rows) {
        if (_disposed || !isConnected) return;
        await syncConversation(row.id);
      }
      debugPrint(
        'CHAT_DIAG: catch-up sync finished for ${rows.length} conversation(s)',
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: catch-up sync error: $e');
    }
  }

  /// Reconnect outbox (contract §6.1 / §14.5–14.6): rows still PENDING are
  /// unconfirmed sends. Re-sending them with the SAME local_ids is safe —
  /// the backend dedupes on `message_processed:<local_id>` for 24h and
  /// returns the same seq_id. Per-item SEND_ACKs then advance each row to
  /// SENT/FAILED.
  ///
  /// FAILED rows are deliberately NOT re-sent: the server explicitly
  /// rejected them (INVALID_MESSAGE / INVALID_CONVERSATION / UNAUTHORIZED /
  /// STORAGE_FAILED / ENCRYPTION_FAILED); only the indeterminate
  /// INTERNAL_ERROR case needs the post-failure repair sync.
  static const int _sendBatchChunkSize = 50;

  /// The gateway closes the socket on any frame over 64 KB; frames stay
  /// below that with room to spare.
  static const int maxFrameBytes = 60 * 1024;

  /// What is left of [maxFrameBytes] for one message's text: the rest of
  /// its frame (ids, time) is well under 2 KB.
  static const int _maxTextBytes = maxFrameBytes - 2 * 1024;

  static int _encodedBytes(Object value) =>
      utf8.encode(jsonEncode(value)).length;

  /// True when [text] can never be sent as one message. Counted in encoded
  /// bytes: an Arabic letter takes two.
  static bool isTextTooLong(String text) => _encodedBytes(text) > _maxTextBytes;

  /// Splits outgoing [messages], in order, into SEND_BATCH lists of at most
  /// [_sendBatchChunkSize] that each fit in one frame.
  @visibleForTesting
  static List<List<Map<String, dynamic>>> splitIntoBatches(
    List<Map<String, dynamic>> messages,
  ) {
    const envelope = 64; // {"type":"SEND_BATCH","messages":[]}
    final batches = <List<Map<String, dynamic>>>[];
    var size = 0;
    for (final message in messages) {
      final bytes = _encodedBytes(message) + 1; // + the comma
      if (batches.isEmpty ||
          batches.last.length >= _sendBatchChunkSize ||
          size + bytes > maxFrameBytes) {
        batches.add([]);
        size = envelope;
      }
      batches.last.add(message);
      size += bytes;
    }
    return batches;
  }

  Future<void> _flushOutboxOnConnect(WebSocket socket) async {
    // A previous socket's flush may still be unwinding. Its snapshot
    // cannot replace this socket's replay of all unconfirmed rows.
    final previous = _outboxFlushInFlight;
    if (previous != null) await previous;
    if (!_disposed && identical(_socket, socket) && isConnected) {
      await _flushPendingOutbox();
    }
  }

  Future<void> _flushPendingOutbox() {
    final inFlight = _outboxFlushInFlight;
    if (inFlight != null) return inFlight;

    final attempt = _flushPendingOutboxInternal();
    _outboxFlushInFlight = attempt;
    attempt.whenComplete(() {
      if (identical(_outboxFlushInFlight, attempt)) {
        _outboxFlushInFlight = null;
      }
    });
    return attempt;
  }

  Future<void> _flushPendingOutboxInternal() async {
    if (_disposed || !isConnected) return;

    final currentUserId = (await getCurrentUserId())?.trim() ?? '';
    if (currentUserId.isEmpty || _disposed || !isConnected) {
      debugPrint(
        'CHAT_DIAG: outbox flush skipped — no authenticated senderId or disposed/disconnected',
      );
      return;
    }

    final List<MessageRow> pending;
    try {
      await _ensureDeletedUnsentIdsLoaded();
      pending = [
        for (final row
            in await _messagesDao.getAllPendingMessages(senderId: currentUserId))
          // Rows currently being sent via an individual SEND_MESSAGE:
          // putting them into a SEND_BATCH now would duplicate the
          // local_id on the wire concurrently.
          if (!_inFlightSends.contains(row.localId) &&
              !attachments.isSending(row.localId) &&
              !_sendAckTimers.containsKey(row.localId) &&
              !_deletedUnsentLocalIds.contains(row.localId))
            row,
      ];
    } catch (e) {
      debugPrint('CHAT_DIAG: outbox read error: $e');
      return;
    }

    if (pending.isEmpty || _disposed || !isConnected) return;

    // A text that fits in no frame would close the socket on every
    // reconnect and block the messages behind it: it fails instead.
    final tooLong =
        pending.where((row) => isTextTooLong(row.text ?? '')).toList();
    for (final row in tooLong) {
      try {
        await _messagesDao.markMessageFailed(row.localId);
      } catch (e) {
        debugPrint('CHAT_DIAG: marking over-long message failed: $e');
      }
      if (!_frames.isClosed) {
        _frames.add({
          'type': 'SEND_ACK',
          'local_id': row.localId,
          'status': 'FAILED',
        });
      }
    }
    pending.removeWhere(tooLong.contains);

    final batches = splitIntoBatches([
      for (final row in pending)
        {
          'local_id': row.localId,
          'conversation_id': row.conversationId,
          'text': row.text ?? '',
          'created_at': row.createdAt,
          if (row.assetId != null &&
              row.assetId!.trim().isNotEmpty &&
              !row.assetId!.trim().startsWith('local_file:'))
            'asset_id': row.assetId!.trim(),
          if (row.replyToSeqId != null) 'replied_to_seq_id': row.replyToSeqId,
          if (row.isForwarded) 'is_forwarded': true,
        },
    ]);

    debugPrint(
      'CHAT_DIAG: flushing outbox — ${pending.length} pending message(s) '
      'in ${batches.length} batch(es)',
    );

    for (final batch in batches) {
      if (_disposed || !isConnected) return;

      try {
        await sendBatch(batch);
      } catch (e) {
        // Rows stay PENDING; the next successful connect flushes them again.
        debugPrint(
          'CHAT_DIAG: outbox chunk send failed (rows stay PENDING for the '
          'next flush): $e',
        );
        return;
      }
    }

    if (_disposed) return;

    // Re-sync the affected conversations so rows the server already holds
    // (ambiguous sends whose per-item SEND_ACK was lost) are reconciled by
    // BATCH_PUSH. Sequential: syncConversation serializes via the
    // per-conversation _activeSyncs map + the global sync queue.
    final conversationIds = pending
        .map((row) => row.conversationId)
        .where((id) => id.trim().isNotEmpty)
        .toSet();

    for (final conversationId in conversationIds) {
      if (_disposed) return;
      try {
        await syncConversation(conversationId);
      } catch (e) {
        debugPrint(
          'CHAT_DIAG: post-outbox sync error conv=$conversationId: $e',
        );
      }
    }
  }

  /// One bounded, deduplicated repair sync after a FAILED SEND_ACK. A burst
  /// of failures in the same conversation triggers a single sync; the sync
  /// itself is serialized and bounded (12s page timeout + 20-page cap), so
  /// this can never loop. If BATCH_PUSH returns the message, the FAILED row is
  /// recovered to SENT by upsertOwnSyncedMessage; if it does not, the
  /// message stays FAILED and remains retryable by the user.
  Future<void> _repairSyncAfterFailedAck(String conversationId) async {
    if (conversationId.trim().isEmpty) return;
    if (_failedAckRepairSyncs.contains(conversationId)) return;

    _failedAckRepairSyncs.add(conversationId);
    try {
      if (!isConnected) return;

      debugPrint(
        'CHAT_DIAG: repair sync after FAILED ack conv=$conversationId',
      );

      await syncConversation(conversationId);
    } catch (e) {
      debugPrint(
        'CHAT_DIAG: repair sync error conv=$conversationId: $e',
      );
    } finally {
      _failedAckRepairSyncs.remove(conversationId);
    }
  }

  void _onSocketData(dynamic data) {
    try {
      final raw = data is String
          ? data
          : data is List<int>
              ? utf8.decode(data)
              : data.toString();

      if (raw.trim().isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final frame = Map<String, dynamic>.from(decoded);
      final type = _wsType(frame);

      // Sync pages are routed to the awaiting sync loop directly. This is a
      // pure completer hand-off (no DB access), so it stays OUTSIDE the
      // serialized frame chain — a sync must never stall behind frames that
      // are still being persisted.
      if (_isSyncReply(type, frame)) {
        final pending = _pendingSync;
        if (pending != null && !pending.isCompleted) {
          pending.complete(frame);
        }
      }

      // Everything else is processed strictly one frame at a time, in
      // arrival order. Serializing DB writes removes the race where, say,
      // a MESSAGE_READ lands before the PUSH_MESSAGE it refers to has been
      // persisted, and guarantees that listeners of the frame stream only
      // observe an event AFTER its state is committed locally.
      _frameChain = _frameChain.then((_) => _processFrame(frame, type));
    } catch (e) {
      debugPrint('CHAT WS PARSE ERROR: $e');
    }
  }

  Future<void> _processFrame(Map<String, dynamic> frame, String type) async {
    if (_disposed) return;

    try {
      await _handleIncomingFrame(frame, type);
    } catch (e) {
      debugPrint('PERSIST INCOMING FRAME ERROR: $e');
    }

    if (_disposed) return;

    // The broadcast reaches screens only after the frame's DB effects are
    // committed above, so a listener that immediately reloads from SQLite
    // always sees a consistent state.
    if (!_frames.isClosed) {
      _frames.add(frame);
    }
  }

  void _clearSendAckTimers() {
    for (final timer in _sendAckTimers.values) {
      timer.cancel();
    }
    _sendAckTimers.clear();
  }

  void _watchForSendAck(String localId) {
    _sendAckTimers.remove(localId)?.cancel();
    final socket = _socket;
    _sendAckTimers[localId] = Timer(_sendAckTimeout, () async {
      _sendAckTimers.remove(localId);
      // A running flush may already have taken its snapshot.
      await _outboxFlushInFlight;
      if (!_disposed && identical(_socket, socket) && isConnected) {
        await _flushPendingOutbox();
      }
    });
  }

  Future<void> _handleIncomingFrame(
    Map<String, dynamic> frame,
    String type,
  ) async {
    if (_disposed) return;

    try {
      final currentUserId = await getCurrentUserId() ?? '';
      if (_disposed) return;
      final payload = _wsPayload(frame);

      if (type == 'SEND_ACK') {
        final localId = (frame['local_id'] ??
                frame['localId'] ??
                payload['local_id'] ??
                '')
            .toString();

        if (localId.isNotEmpty && _deletedUnsentLocalIds.contains(localId)) {
          debugPrint(
            'CHAT_DIAG: SEND_ACK ignored for locally deleted unsent message local_id=$localId',
          );
          return;
        }

        final status = (frame['status'] ??
                frame['error_code'] ??
                payload['status'] ??
                '')
            .toString()
            .toUpperCase();

        final seqId = parseSeqId(
          frame['seq_id'] ?? frame['seqId'] ?? payload['seq_id'],
        );

        if (_lastSentLocalId != null && _lastSentLocalId != localId) {
          debugPrint(
            '[CHAT_DIAG] SEND_ACK local_id=$localId does not match last '
            'sent local_id=$_lastSentLocalId (out-of-order ack or a retry)',
          );
        }

        if (status.contains('FAILED')) {
          // Contract §6.2 / M3: a FAILED SEND_ACK means the server did NOT
          // confirm persistence — it is not proof of rejection. Single
          // sends carry an empty error_code (gRPC-error path); only
          // SEND_BATCH items carry definitive codes. Keep the row FAILED
          // for the UI, then schedule one bounded repair sync: if the
          // message was actually persisted, BATCH_PUSH returns it with its
          // seq_id and upsertOwnSyncedMessage recovers it to SENT.
          final errorCode = (frame['error_code'] ??
                  frame['errorCode'] ??
                  payload['error_code'] ??
                  payload['errorCode'] ??
                  '')
              .toString();

          if (localId.isNotEmpty) {
            await _messagesDao.markMessageFailed(localId);
          }

          debugPrint(
            'CHAT_DIAG: SEND_ACK FAILED local_id=$localId error_code='
            '${errorCode.isEmpty ? "NONE" : errorCode} — send UNCONFIRMED '
            '(server may still have persisted it; repair sync scheduled)',
          );

          if (localId.isNotEmpty) {
            final row = await _messagesDao.getMessageByLocalId(localId);
            if (row != null && row.conversationId.isNotEmpty) {
              unawaited(
                _repairSyncAfterFailedAck(row.conversationId),
              );
            }
          }
        } else if (seqId != null && localId.isNotEmpty) {
          String? convId;
          final row = await _messagesDao.getMessageByLocalId(localId);
          if (row != null) {
            convId = row.conversationId;
          }

          await _messagesDao.markMessageSent(
            localId,
            seqId,
            deliveredWatermark:
                convId != null ? await getDeliveredWatermark(convId) : null,
            readWatermark:
                convId != null ? await getReadWatermark(convId) : null,
          );

          // Receipts for this seq may have arrived BEFORE the SEND_ACK
          // (out-of-order frames): fold the persisted receipt rows into the
          // freshly acked row right away instead of waiting for the next
          // receipt frame.
          if (convId != null) {
            await _applyAggregatedReceipts(convId, currentUserId);
          }
        }
        if (status.contains('FAILED') || seqId != null) {
          _sendAckTimers.remove(localId)?.cancel();
        }
      } else if (type == 'PUSH_MESSAGE') {
        if (currentUserId.isEmpty) {
          debugPrint(
            'CHAT_DIAG: READ_PATH PUSH_MESSAGE skipped — currentUserId is '
            'empty, cannot classify isMe safely',
          );
          return;
        }

        final msg = messageFromWs(frame, currentUserId: currentUserId);
        // Their message arrived: they are no longer typing it.
        typingTracker.clearUser(msg.conversationId, msg.senderId);

        if (msg.localId.isNotEmpty && _deletedUnsentLocalIds.contains(msg.localId)) {
          debugPrint(
            'CHAT_DIAG: PUSH_MESSAGE ignored for locally deleted unsent message local_id=${msg.localId}',
          );
          return;
        }

        if (msg.localId.isNotEmpty) {
          if (msg.conversationId.isEmpty) return;
          // The gateway can deliver the first push before the roster event.
          final conversation =
              await _conversationsDao.getConversationById(msg.conversationId);
          if (conversation == null) {
            try {
              await _getConversation(
                msg.conversationId,
                fallbackToCache: false,
                enrich: false,
              );
            } on ChatServiceException catch (error) {
              if (error.statusCode != 403 && error.statusCode != 404) {
                _syncAfterConversationUpdate.add(msg.conversationId);
              }
              return;
            }
          }
          if (msg.isMe) {
            await _messagesDao.upsertOwnSyncedMessage(
              msg.toRow(),
              deliveredWatermark:
                  await getDeliveredWatermark(msg.conversationId),
              readWatermark: await getReadWatermark(msg.conversationId),
            );
            await _applyAggregatedReceipts(
              msg.conversationId,
              currentUserId,
            );
          } else {
            await _messagesDao.upsertIncomingMessage(
              msg.copyWith(status: ChatMessageStatus.delivered).toRow(),
              hasAuthoritativeCreatedAt: msg.hasAuthoritativeCreatedAt,
            );
            _setUnreadIndicator(true);
            String? convTitle;
            try {
              final convRow = await _conversationsDao.getConversationById(msg.conversationId);
              if (convRow != null && convRow.title != null && convRow.title!.trim().isNotEmpty) {
                convTitle = convRow.title!.trim();
              }
            } catch (_) {}
            unawaited(NotificationService.instance.handleIncomingPushMessage(
              msg,
              conversationTitle: convTitle,
            ));
          }
        }

        final pushSeqId = msg.seqId;
        if (!msg.isMe && pushSeqId != null && msg.conversationId.isNotEmpty) {
          ackDelivery(conversationId: msg.conversationId, seqId: pushSeqId);
        }
      } else if (type == 'MESSAGE_DELIVERED' || type == 'MESSAGE_READ') {
        await _applyReceiptFrame(
          type,
          frame,
          payload,
          currentUserId,
        );
      } else if (type == 'MESSAGE_DELETED') {
        final convId = (frame['conversation_id'] ??
                frame['conversationId'] ??
                payload['conversation_id'] ??
                payload['conversationId'] ??
                '')
            .toString();

        final seqId = parseSeqId(
          frame['seq_id'] ??
              frame['seqId'] ??
              payload['seq_id'] ??
              payload['seqId'],
        );

        if (convId.isNotEmpty && seqId != null) {
          // A real deletion won over any DELETE_FAILED repair marker for
          // this message, and resolves an in-flight delete request.
          _revivableTombstones.remove('$convId:$seqId');
          _pendingDeleteSnapshots.remove('$convId:$seqId');
          _clearInFlightDelete(convId, seqId);

          await _messagesDao.deleteMessagesBySeqIds(convId, [seqId]);

          // Per spec 4.5.4, DELETE_ACK clears the backend's pending
          // tombstone state. It must be sent for every MESSAGE_DELETED,
          // regardless of which screen is currently open.
          ackDelete(conversationId: convId, seqId: seqId);
          await refreshUnreadIndicator(conversationIds: [convId]);
        }
      } else if (type == 'MESSAGE_EDITED') {
        await _handleEditFrame(frame, payload);
      } else if (type == 'TYPING') {
        final convId = (frame['conversation_id'] ?? '').toString();
        final userId = (frame['user_id'] ?? '').toString();
        if (userId != currentUserId) {
          typingTracker.onTyping(convId, userId, frame['is_typing'] != false);
        }
      } else if (type == 'MESSAGE_REACTION') {
        await _handleReactionFrame(frame);
      } else if (type == 'ERROR' && isReactionErrorFrame(frame)) {
        await _handleReactionFailure(frame);
      } else if (type == 'ERROR' && isEditErrorFrame(frame)) {
        await _handleEditFailure(frame);
      } else if (type == 'DELETE_FAILED' || type == 'ERROR') {
        await _handleDeleteFailureFrame(type, frame, payload);
      } else if (type == 'CONVERSATION_UPDATED') {
        await _handleConversationUpdated(frame, payload);
      } else if (type == 'CONVERSATION_DELETED') {
        await _handleConversationDeleted(frame, payload);
      }
    } catch (e) {
      debugPrint('PERSIST INCOMING FRAME ERROR: $e');
    }
  }

  /// Applies a MESSAGE_DELIVERED / MESSAGE_READ frame as PER-MEMBER receipt
  /// state.
  ///
  /// sender_id is the MEMBER WHO ACKED (per the backend contract) — never
  /// the author of the message and never assumed to be the current user.
  /// The pre-fix code wrote one global watermark keyed by currentUserId, so
  /// in a group, any single member's ack marked the message delivered/read
  /// for everyone.
  Future<void> _applyReceiptFrame(
    String type,
    Map<String, dynamic> frame,
    Map<String, dynamic> payload,
    String currentUserId,
  ) async {
    final convId = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            payload['conversationId'] ??
            '')
        .toString();

    final seqId = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );

    final senderId = (frame['sender_id'] ??
            frame['senderId'] ??
            payload['sender_id'] ??
            payload['senderId'] ??
            '')
        .toString()
        .trim();

    if (convId.isEmpty || seqId == null || currentUserId.isEmpty) return;

    if (senderId.isEmpty) {
      // Frames without sender_id cannot be attributed to one member and
      // must NOT be treated as "everyone acked" — that corrupts group
      // receipt state. The backend always sends sender_id; ignore frames
      // that lack it rather than guess.
      debugPrint(
        'CHAT_RECEIPTS: $type frame without sender_id ignored '
        '(conv=$convId seq=$seqId)',
      );
      return;
    }

    if (senderId == currentUserId) {
      // An echo of our OWN ack: receipts only advance when OTHER members
      // ack OUR messages.
      return;
    }

    // 1) Bump the volatile per-member cursor FIRST: receipt ROWS only cover
    //    messages that already exist locally, so a receipt arriving before
    //    the SEND_ACK/SYNC page of the very message it covers would be lost
    //    without this. The cursor survives until the row exists and is
    //    merged with the persisted rows when computing aggregates.
    final deliveredCursors =
        _deliveredCursorByMember.putIfAbsent(convId, () => <String, int>{});
    deliveredCursors[senderId] = math.max(
      deliveredCursors[senderId] ?? 0,
      seqId,
    );
    if (type == 'MESSAGE_READ') {
      final readCursors =
          _readCursorByMember.putIfAbsent(convId, () => <String, int>{});
      readCursors[senderId] = math.max(
        readCursors[senderId] ?? 0,
        seqId,
      );
    }

    // 2) Persist the receipt rows (only ever for OUR OWN messages; peer messages are never converted).
    if (type == 'MESSAGE_READ') {
      await _receiptsDao.applyMemberReadReceiptTransaction(
        conversationId: convId,
        memberId: senderId,
        seqId: seqId,
        ownSenderId: currentUserId,
      );
    } else {
      await _receiptsDao.markDeliveredByMember(
        conversationId: convId,
        upToSeqId: seqId,
        memberId: senderId,
        ownSenderId: currentUserId,
      );
    }

    // 3) Recompute and advance aggregated statuses for own messages
    final audience = await _audienceMemberIds(
      convId,
      currentUserId,
    );
    if (audience.isNotEmpty) {
      await _messagesDao.applyAggregatedReceiptStatuses(
        convId,
        currentUserId,
        audienceSize: audience.length,
      );
    }
    await _applyAggregatedReceipts(convId, currentUserId);
  }

  Future<void> _applyAggregatedReceipts(
    String conversationId,
    String currentUserId,
  ) async {
    if (conversationId.isEmpty || currentUserId.isEmpty) return;

    try {
      final watermark = await getReadWatermark(conversationId);
      if (watermark > 0) {
        await _messagesDao.applyReadWatermark(
          conversationId,
          currentUserId,
          watermark,
        );
      }
    } catch (e) {
      debugPrint('CHAT_RECEIPTS: aggregate status update failed: $e');
    }
  }

  Future<void> _applyAuthoritativeRoster(
    String conversationId,
    List<ConversationMemberRow> memberRows,
    String currentUserId,
  ) async {
    final pendingCursors =
        _readCursorByMember[conversationId] ?? const <String, int>{};
    final removed = await _membersDao.replaceRoster(
      conversationId,
      memberRows,
      initialReadCursors: Map<String, int>.from(pendingCursors),
    );
    if (removed.isNotEmpty) {
      final readMap = _readCursorByMember[conversationId];
      final delMap = _deliveredCursorByMember[conversationId];
      for (final id in removed) {
        readMap?.remove(id);
        delMap?.remove(id);
      }
    }
    _completedRosters.add(conversationId);

    // Flush any deferred delivery receipts that arrived while roster was loading.
    final pendingDelivered = _deliveredCursorByMember[conversationId];
    if (pendingDelivered != null && pendingDelivered.isNotEmpty) {
      debugPrint(
        'CHAT_DIAG: flushing ${pendingDelivered.length} deferred delivery cursor(s) for conv=$conversationId',
      );
      for (final entry in pendingDelivered.entries) {
        await _receiptsDao.markDeliveredByMember(
          conversationId: conversationId,
          upToSeqId: entry.value,
          memberId: entry.key,
          ownSenderId: currentUserId,
          inferred: true,
        );
      }
      final audience = await _audienceMemberIds(conversationId, currentUserId);
      if (audience.isNotEmpty) {
        await _messagesDao.applyAggregatedReceiptStatuses(
          conversationId,
          currentUserId,
          audienceSize: audience.length,
        );
      }
      _frames.add({
        'type': 'MESSAGE_DELIVERED',
        'conversation_id': conversationId,
      });
    }

    await _applyAggregatedReceipts(conversationId, currentUserId);
  }

  /// DELETE_FAILED / ERROR: our DELETE_MESSAGE request was REJECTED — the
  /// server kept the message. The client never tombstones optimistically
  /// when sending the request, so no local restore is normally needed. The
  /// revivable marker covers the race where a MESSAGE_DELETED broadcast was
  /// applied right before the failure frame: if that row later reappears in
  /// a sync page, the DAO's tombstone early-return is bypassed for it.
  /// The screens tombstone a message optimistically right after the
  /// DELETE_MESSAGE frame is sent, so a rejection must actively repair
  /// local state:
  ///   1. mark the seq revivable (the DAO's tombstone early-return is
  ///      bypassed for it),
  ///   2. re-sync from seq-1 so the server echo restores the wiped row,
  ///   3. inject the delete's coordinates into the broadcast frame so the
  ///      open screen can revert its in-memory tombstone.
  /// Steps 1-2 run before the frame reaches listeners because this method
  /// is awaited inside the serialized frame chain.
  Future<void> _handleDeleteFailureFrame(
    String type,
    Map<String, dynamic> frame,
    Map<String, dynamic> payload,
  ) async {
    final inFlightConv = _inFlightDeleteConversationId;
    final inFlightSeq = _inFlightDeleteSeqId;
    final inFlightAt = _inFlightDeleteAt;

    // Without a fresh in-flight delete, an ERROR frame concerns another
    // operation and must not be attributed to deletion.
    if (inFlightConv == null || inFlightSeq == null || inFlightAt == null) {
      return;
    }
    if (DateTime.now().difference(inFlightAt) > _deleteInFlightTtl) {
      return;
    }

    // If the frame carries explicit coordinates they must match the
    // in-flight delete; an ERROR with no coordinates is attributed to it
    // only because no other delete is outstanding (delete requests are
    // issued one at a time).
    final frameConv = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            payload['conversationId'] ??
            '')
        .toString();
    final frameSeq = parseSeqId(
      frame['seq_id'] ??
          frame['seqId'] ??
          payload['seq_id'] ??
          payload['seqId'],
    );
    if (frameConv.isNotEmpty && frameConv != inFlightConv) return;
    if (frameSeq != null && frameSeq != inFlightSeq) return;

    debugPrint(
      'CHAT_DIAG: DELETE request REJECTED ($type) conv=$inFlightConv '
      'seq=$inFlightSeq — the message survives server-side; restoring '
      'the optimistic local tombstone via a targeted re-sync',
    );

    _revivableTombstones.add('$inFlightConv:$inFlightSeq');
    final snapshot =
        _pendingDeleteSnapshots.remove('$inFlightConv:$inFlightSeq');
    if (snapshot != null) {
      try {
        await _messagesDao.restoreMessageFromDelete(snapshot);
      } catch (e) {
        debugPrint('CHAT_DIAG: local snapshot restore failed: $e');
      }
    }
    _clearInFlightDelete(inFlightConv, inFlightSeq);

    // Give the broadcast frame the coordinates screens need to react; an
    // ERROR frame generally carries none on its own.
    frame['conversation_id'] = inFlightConv;
    frame['seq_id'] = inFlightSeq;

    // Re-pull the page that contains the rejected seq: the row was wiped
    // by the optimistic tombstone, and only the server copy can restore
    // its content. Forward-only cursor writes make this rewind safe
    // (applySyncPage never lowers last_synced_seq_id). Bounded so a dead
    // backend cannot stall the frame chain for a full page timeout.
    try {
      await syncConversation(
        inFlightConv,
        lastSeqId: math.max(0, inFlightSeq - 1),
      ).timeout(const Duration(seconds: 6));
      // Repair finished — the marker did its job. (If the server itself
      // also deleted the message, the page's deleted_seq_ids simply
      // re-tombstone it below the marker's notice.)
      _revivableTombstones.remove('$inFlightConv:$inFlightSeq');
    } catch (e) {
      // Keep the marker: the next reconnect catch-up / full sync revives
      // the row when the server echoes it again.
      debugPrint(
        'CHAT_DIAG: delete-rejection repair sync failed '
        '(row will be restored by the next full sync instead): $e',
      );
    }
  }

  void _clearInFlightDelete(String conversationId, int seqId) {
    if (_inFlightDeleteConversationId == conversationId &&
        _inFlightDeleteSeqId == seqId) {
      _inFlightDeleteConversationId = null;
      _inFlightDeleteSeqId = null;
      _inFlightDeleteAt = null;
    }
  }

  /// seq ids in [conversationId] whose local tombstones may be resurrected
  /// by a server echo (their DELETE requests were explicitly rejected).
  Set<int> _revivableSeqIdsFor(String conversationId) {
    final prefix = '$conversationId:';
    final result = <int>{};
    for (final key in _revivableTombstones) {
      if (!key.startsWith(prefix)) continue;
      final seq = int.tryParse(key.substring(prefix.length));
      if (seq != null && seq > 0) result.add(seq);
    }
    return result;
  }



  /// CONVERSATION_UPDATED: {type, conversation:{conversation_id, title,
  /// description?, type, members:[{user_id, role}], created_at?}}.
  ///
  /// The roster in this frame is authoritative — a full-roster replacement
  /// per event (contract §11) — so members absent from it are removed
  /// locally. The ACK must use the conversation id from the event itself:
  /// that is what clears the server-side obligation row (it is re-pushed on
  /// every connect until acked), never the id of whichever chat happens to
  /// be open on screen.
  Future<void> _handleConversationUpdated(
    Map<String, dynamic> frame,
    Map<String, dynamic> payload,
  ) async {
    ChatConversation? parseConversation(Map<String, dynamic> source) {
      try {
        final parsed = ChatConversation.fromJson(source);
        return parsed.id.isNotEmpty ? parsed : null;
      } catch (e) {
        debugPrint('CHAT_DIAG: CONVERSATION_UPDATED parse error: $e');
        return null;
      }
    }

    final conversation = parseConversation(frame) ?? parseConversation(payload);

    if (conversation == null) {
      debugPrint(
        'CHAT_DIAG: CONVERSATION_UPDATED ignored — no conversation id',
      );
      return;
    }

    final convId = conversation.id;

    await _conversationsDao.upsertConversation(conversation.toRow());

    final currentUserId = await getCurrentUserId() ?? '';
    await _applyAuthoritativeRoster(
      convId,
      [
        for (final member in conversation.members)
          member.toRow(convId),
      ],
      currentUserId,
    );

    debugPrint(
      'CHAT_DIAG: CONVERSATION_UPDATED applied conv=$convId '
      'members=${conversation.members.length}',
    );

    ackConversationUpdate(convId);
    if (_syncAfterConversationUpdate.remove(convId)) {
      unawaited(syncConversation(convId).then<void>(
        (_) {},
        onError: (Object error) {
          debugPrint('FIRST MESSAGE RECOVERY SYNC ERROR: $error');
        },
      ));
    }
  }

  /// CONVERSATION_DELETED: {type, conversation_id}.
  ///
  /// Hard-deletes the local conversation (members + messages cascade inside
  /// ConversationsDao.deleteConversation) and acks with the event's own
  /// conversation id. Without the ACK the server re-pushes the deletion on
  /// every future connect.
  Future<void> _handleConversationDeleted(
    Map<String, dynamic> frame,
    Map<String, dynamic> payload,
  ) async {
    final convId = (frame['conversation_id'] ??
            frame['conversationId'] ??
            payload['conversation_id'] ??
            payload['conversationId'] ??
            '')
        .toString()
        .trim();

    if (convId.isEmpty) {
      debugPrint(
        'CHAT_DIAG: CONVERSATION_DELETED ignored — no conversation id',
      );
      return;
    }

    await _conversationsDao.deleteConversation(convId);
    unawaited(VoiceDraftStore.forget(convId));
    await refreshUnreadIndicator();

    debugPrint('CHAT_DIAG: CONVERSATION_DELETED applied conv=$convId');

    ackConversationUpdate(convId);
  }

  String _wsType(Map<String, dynamic> frame) {
    return (frame['type'] ?? frame['event'] ?? frame['message_type'] ?? '')
        .toString()
        .toUpperCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
  }

  Map<String, dynamic> _wsPayload(Map<String, dynamic> frame) {
    final payload = frame['payload'] ?? frame['body'];
    if (payload is Map) {
      return Map<String, dynamic>.from(payload);
    }
    return frame;
  }

  /// A pending SYNC_CONVERSATION may only be completed by its own reply:
  /// BATCH_PUSH, or ERROR carrying code SYNC_FAILED (the codes are
  /// INVALID_FRAME / UNKNOWN_FRAME_TYPE / SYNC_FAILED / DELETE_FAILED,
  /// contract §10). An unrelated ERROR frame must NOT abort an in-flight
  /// sync — it then simply runs into the page timeout instead.
  bool _isSyncReply(String type, Map<String, dynamic> frame) {
    if (type == 'BATCH_PUSH' || type.contains('BATCH_PUSH')) return true;

    if (type == 'ERROR' || type.contains('ERROR')) {
      final payload = _wsPayload(frame);
      final code = (frame['code'] ?? payload['code'] ?? '')
          .toString()
          .toUpperCase();
      return code == 'SYNC_FAILED';
    }

    return false;
  }

  void sendFrame(Map<String, dynamic> frame) {
    final socket = _socket;

    if (socket == null || socket.readyState != WebSocket.open) {
      throw ChatTransportException(currentL10n().errorNetwork);
    }

    final encoded = jsonEncode(frame);

    // Frames carry message text: logged with content and ids' owners masked.
    debugPrint('CHAT WS OUT: ${redactForLog(encoded)}');

    socket.add(encoded);

    debugPrint(
      '[CHAT_DIAG] WS write success: type=${frame['type']}, local_id=${frame['local_id'] ?? ''}',
    );
  }

  Future<void> sendTextMessage({
    required String localId,
    required String conversationId,
    required String text,
    String? assetId,
    int? repliedToSeqId,
    int? durationMs,
    bool isForwarded = false,
    Uint8List? voiceWaveform,
  }) async {
    if (isTextTooLong(text)) {
      throw ChatServiceException(currentL10n().messageTooLong);
    }
    final senderId = await getCurrentUserId() ?? '';
    final safeText = text;
    // Sending ends this user's "typing…" in that conversation.
    _typingSender.stop(conversationId);

    debugPrint('CHAT_DIAG: SEND START');
    debugPrint(
      'CHAT_DIAG: WS STATE = ${isConnected ? "CONNECTED" : "DISCONNECTED"}',
    );
    debugPrint('CHAT_DIAG: conversationId = $conversationId');
    debugPrint('CHAT_DIAG: localId = $localId');
    debugPrint('CHAT_DIAG: textLength = ${text.length}');
    debugPrint('CHAT_DIAG: senderId = $senderId');
    debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT START');

    final pendingRow = MessageRow(
      localId: localId,
      conversationId: conversationId,
      senderId: senderId,
      text: safeText,
      assetId: assetId,
      replyToSeqId: repliedToSeqId,
      durationMs: durationMs,
      voiceWaveform: voiceWaveform,
      isForwarded: isForwarded,
      status: 'PENDING',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );

    if (!_inFlightSends.add(localId)) return;
    try {
      await _messagesDao.insertPendingMessage(pendingRow);
      debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT SUCCESS');
    } catch (e) {
      _inFlightSends.remove(localId);
      debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT FAILED');
      debugPrint('CHAT_DIAG: SQLITE ERROR TYPE = ${e.runtimeType}');
      debugPrint('CHAT_DIAG: SQLITE ERROR MESSAGE = $e');
      rethrow;
    }

    // Marked in-flight for the whole transport window so the outbox flush
    // can NEVER pick the same row for a SEND_BATCH while its SEND_MESSAGE
    // is still on the wire (that would send the same local_id twice
    // concurrently).
    try {
      await connect();

      final frame = <String, dynamic>{
        'type': frameTypeSendMessage,
        'local_id': localId,
        'conversation_id': conversationId,
        'text': safeText,
        'created_at': pendingRow.createdAt,
      };

      if (assetId != null &&
          assetId.trim().isNotEmpty &&
          !assetId.trim().startsWith('local_file:')) {
        frame['asset_id'] = assetId.trim();
      }

      if (repliedToSeqId != null) {
        frame['replied_to_seq_id'] = repliedToSeqId;
      }

      if (isForwarded) {
        frame['is_forwarded'] = true;
      }

      _lastSentLocalId = localId;

      debugPrint('CHAT_DIAG: WS SEND START');
      debugPrint('CHAT_DIAG: WS SEND TYPE = SEND_MESSAGE');
      debugPrint('CHAT_DIAG: WS SEND conversationId = $conversationId');
      debugPrint('CHAT_DIAG: WS SEND localId = $localId');

      debugPrint(
        '[CHAT_DIAG] SEND_MESSAGE frame constructed: local_id=$localId, conversation_id=$conversationId, text_length=${text.length}, has_asset=${frame.containsKey('asset_id')}, replied_to_seq_id=$repliedToSeqId',
      );

      sendFrame(frame);
      _watchForSendAck(localId);

      debugPrint('CHAT_DIAG: WS SEND SUCCESS');
    } catch (e) {
      debugPrint('CHAT_DIAG: EXCEPTION IN sendTextMessage');
      debugPrint('CHAT_DIAG: ERROR TYPE = ${e.runtimeType}');
      debugPrint('CHAT_DIAG: ERROR = $e');

      // Transport failure (connect()/sendFrame() threw): the server never
      // confirmed anything, so the send is INDETERMINATE, not rejected.
      // Keep the row PENDING — the reconnect outbox re-sends it with the
      // same local_id, which the server dedupes (contract §14.5). A
      // definitive failure only ever comes from SEND_ACK{FAILED}, handled
      // in _handleIncomingFrame.
      debugPrint(
        'CHAT_DIAG: send transport failure local_id=$localId — row kept '
        'PENDING for the outbox flush',
      );

      // Distinct type so callers can tell "the frame never provably left"
      // (row stays PENDING, outbox will retry — the UI must keep showing
      // it as pending-retryable, NOT failed) from a definite server-side
      // rejection (SEND_ACK{FAILED}).
      throw ChatTransportException(currentL10n().errorNetwork);
    } finally {
      _inFlightSends.remove(localId);
    }
  }

  // ── Typing indicator ────────────────────────────────────────────────────

  /// The user edited the message being written in [conversationId].
  /// Pulses `TYPING` at most every 2 s; stops by itself after 3 s idle.
  void notifyTyping(String conversationId) {
    if (!isConnected) return;
    _typingSender.notify(conversationId);
  }

  /// The user cleared the field or left the chat.
  void stopTyping(String conversationId) => _typingSender.stop(conversationId);

  bool _sendTypingFrame(String conversationId, bool isTyping) {
    try {
      sendFrame({
        'type': 'TYPING',
        'conversation_id': conversationId,
        'is_typing': isTyping,
      });
      return true;
    } catch (_) {
      // Ephemeral: never queued or retried.
      return false;
    }
  }

  // ── Forward ─────────────────────────────────────────────────────────────

  /// Re-sends [messages] (oldest first) to every conversation in
  /// [targetConversationIds], marked forwarded. Attachments reuse their
  /// uploaded asset; nothing is uploaded again. A send that cannot leave
  /// now stays queued in the outbox like any other message. Returns how
  /// many sends failed outright.
  Future<int> forwardMessages(
    List<ChatMessage> messages,
    List<String> targetConversationIds, {
    required String Function() newLocalId,
  }) async {
    final sendable = messages.where((m) => m.canForward).toList()
      ..sort((a, b) => (a.seqId ?? 0).compareTo(b.seqId ?? 0));
    var failed = 0;
    for (final target in targetConversationIds) {
      for (final message in sendable) {
        final assetId = message.attachment?.assetId.trim() ?? '';
        try {
          await sendTextMessage(
            localId: newLocalId(),
            conversationId: target,
            text: message.text ?? '',
            assetId: assetId.isEmpty ? null : assetId,
            durationMs: message.attachment?.duration?.inMilliseconds,
            voiceWaveform: message.voiceWaveform,
            isForwarded: true,
          );
        } on ChatTransportException {
          // Queued: the reconnect outbox sends it.
        } catch (e) {
          failed++;
          debugPrint('CHAT_DIAG: forward to $target failed: $e');
        }
      }
    }
    return failed;
  }

  // ── Reactions ───────────────────────────────────────────────────────────

  /// Adds ([add]) or removes [emoji] on the sent message [seqId].
  ///
  /// Saved locally first so the chip appears at once (the server sends no
  /// confirmation). Throws [ChatTransportException], with the local change
  /// undone, when the frame cannot be sent.
  Future<void> reactToMessage({
    required String conversationId,
    required int seqId,
    required String emoji,
    required bool add,
  }) async {
    final userId = await getCurrentUserId() ?? '';
    final trimmed = emoji.trim();
    if (userId.isEmpty || trimmed.isEmpty || seqId <= 0) return;
    final pending = _PendingReaction(
      conversationId: conversationId,
      seqId: seqId,
      userId: userId,
      emoji: trimmed,
      add: add,
      sentAt: DateTime.now(),
    );
    await _applyReaction(pending, add: add);
    try {
      await connect();
      sendFrame({
        'type': 'REACT_MESSAGE',
        'conversation_id': conversationId,
        'seq_id': seqId,
        'emoji': trimmed,
        'action': add ? 'ADD' : 'REMOVE',
      });
      _unconfirmedReactions.add(pending);
    } catch (_) {
      await _applyReaction(pending, add: !add);
      throw ChatTransportException(currentL10n().reactionFailed);
    }
  }

  /// Stored reactions of [seqIds] in [conversationId].
  Future<Map<int, List<ChatReaction>>> loadReactions(
    String conversationId,
    Iterable<int> seqIds,
  ) =>
      _reactionsDao.getReactions(conversationId, seqIds);

  /// [messages] with their stored reactions.
  Future<List<ChatMessage>> withReactions(
    String conversationId,
    List<ChatMessage> messages,
  ) async {
    final reactions = await _reactionsDao.getReactions(conversationId, [
      for (final m in messages)
        if (m.canReact) m.seqId!,
    ]);
    if (reactions.isEmpty) return messages;
    return [
      for (final m in messages)
        m.seqId != null && reactions.containsKey(m.seqId) && m.canReact
            ? m.copyWith(reactions: reactions[m.seqId])
            : m,
    ];
  }

  static bool isReactionErrorFrame(Map<String, dynamic> frame) {
    final code = (frame['code'] ?? '').toString().toUpperCase();
    return code == 'REACTION_FAILED' || code == 'INVALID_REACTION_ACTION';
  }

  Future<void> _applyReaction(_PendingReaction r, {required bool add}) async {
    if (add) {
      await _reactionsDao.addReaction(
        conversationId: r.conversationId,
        seqId: r.seqId,
        userId: r.userId,
        emoji: r.emoji,
        createdAt: r.sentAt,
      );
    } else {
      await _reactionsDao.removeReaction(
        conversationId: r.conversationId,
        seqId: r.seqId,
        userId: r.userId,
        emoji: r.emoji,
      );
    }
  }

  Future<void> _handleReactionFrame(Map<String, dynamic> frame) async {
    final convId = (frame['conversation_id'] ?? '').toString();
    final seqId = parseSeqId(frame['seq_id']);
    final userId = (frame['user_id'] ?? '').toString();
    final emoji = (frame['emoji'] ?? '').toString().trim();
    final action = (frame['action'] ?? '').toString().toUpperCase();
    if (convId.isEmpty || seqId == null || userId.isEmpty || emoji.isEmpty) {
      return;
    }
    if (action == 'ADD') {
      await _reactionsDao.addReaction(
        conversationId: convId,
        seqId: seqId,
        userId: userId,
        emoji: emoji,
        createdAt: parseServerDateTime(frame['created_at']?.toString()),
      );
    } else if (action == 'REMOVE') {
      await _reactionsDao.removeReaction(
        conversationId: convId,
        seqId: seqId,
        userId: userId,
        emoji: emoji,
      );
    }
  }

  /// A REACT_MESSAGE failed: undo it locally and tell listeners which
  /// message it was (the server's ERROR names none).
  Future<void> _handleReactionFailure(Map<String, dynamic> frame) async {
    final now = DateTime.now();
    _unconfirmedReactions.removeWhere(
      (r) => now.difference(r.sentAt) > _reactionConfirmWindow,
    );
    if (_unconfirmedReactions.isEmpty) return;
    final failed = _unconfirmedReactions.removeAt(0);
    await _applyReaction(failed, add: !failed.add);
    frame['conversation_id'] = failed.conversationId;
    frame['seq_id'] = failed.seqId;
    frame['reaction_reverted'] = true;
  }

  // ── Editing ─────────────────────────────────────────────────────────────

  /// Changes the text of this user's own sent message [seqId].
  ///
  /// Saved locally first (the server confirms nothing to the sender) and
  /// undone if the server refuses. Throws [ChatTransportException], with
  /// nothing changed, when it cannot be sent now.
  Future<void> editMessage({
    required String conversationId,
    required int seqId,
    required String text,
  }) async {
    final newText = text.trim();
    if (isTextTooLong(newText)) {
      throw ChatServiceException(currentL10n().messageTooLong);
    }
    final userId = await getCurrentUserId() ?? '';
    final original = await _messagesDao.getMessageBySeqId(
      conversationId,
      seqId,
    );
    if (newText.isEmpty ||
        original == null ||
        original.status == 'DELETED' ||
        original.senderId != userId) {
      throw ChatServiceException(currentL10n().editFailed);
    }
    if (original.text == newText) return;

    final assetId = original.assetId?.trim() ?? '';
    final pending = _PendingEdit(original: original, text: newText);
    try {
      await connect();
      await _messagesDao.applyEdit(conversationId, (
        seqId: seqId,
        text: newText,
        assetId: original.assetId,
      ));
      _unconfirmedEdits.add(pending);
      sendFrame({
        'type': 'EDIT_MESSAGE',
        'conversation_id': conversationId,
        'seq_id': seqId,
        'text': newText,
        // The backend removes the attachment when this is missing.
        if (assetId.isNotEmpty) 'asset_id': assetId,
      });
    } catch (e) {
      _unconfirmedEdits.remove(pending);
      await _messagesDao.revertEdit(original, newText);
      throw ChatTransportException(currentL10n().editOffline);
    }
    _announceEdit(conversationId, seqId);
  }

  static bool isEditErrorFrame(Map<String, dynamic> frame) =>
      (frame['code'] ?? '').toString().toUpperCase() == 'EDIT_FAILED';

  /// Another member edited a message.
  Future<void> _handleEditFrame(
    Map<String, dynamic> frame,
    Map<String, dynamic> payload,
  ) async {
    final convId =
        (frame['conversation_id'] ?? payload['conversation_id'] ?? '')
            .toString();
    final edit = _parseEdit(payload);
    if (convId.isEmpty || edit == null) return;
    await _messagesDao.applyEdit(convId, edit);
    ackEdit(conversationId: convId, seqId: edit.seqId);
  }

  /// `{seq_id, text, asset_id?}`, as in MESSAGE_EDITED and BATCH_PUSH
  /// `edited_messages`.
  static MessageEdit? _parseEdit(Map<dynamic, dynamic> json) {
    final seqId = parseSeqId(json['seq_id'] ?? json['seqId']);
    if (seqId == null || seqId <= 0) return null;
    final text = (json['text'] ?? '').toString();
    final assetId =
        (json['asset_id'] ?? json['assetId'] ?? '').toString().trim();
    if (text.isEmpty && assetId.isEmpty) return null; // never sent so
    return (
      seqId: seqId,
      text: text,
      assetId: assetId.isEmpty ? null : assetId,
    );
  }

  /// Tells the open screens that a stored message has new content.
  void _announceEdit(String conversationId, int seqId) {
    if (_frames.isClosed) return;
    _frames.add({
      'type': 'MESSAGE_EDITED',
      'conversation_id': conversationId,
      'seq_id': seqId,
    });
  }

  /// EDIT_FAILED: undoes the oldest edit it can be about, and names that
  /// message in the frame for the open screen.
  Future<void> _handleEditFailure(Map<String, dynamic> frame) async {
    final now = DateTime.now();
    _unconfirmedEdits.removeWhere(
      (e) => now.difference(e.sentAt) > _editConfirmWindow,
    );
    if (_unconfirmedEdits.isEmpty) return;
    final failed = _unconfirmedEdits.removeAt(0);
    await _messagesDao.revertEdit(failed.original, failed.text);
    final convId = failed.original.conversationId;
    final seqId = failed.original.seqId!;
    frame['conversation_id'] = convId;
    frame['seq_id'] = seqId;
    _announceEdit(convId, seqId);
  }

  void ackEdit({required String conversationId, required int seqId}) {
    if (!isConnected) {
      _pendingEditAcks.putIfAbsent(conversationId, () => <int>{}).add(seqId);
      return;
    }
    sendFrame({
      'type': 'EDIT_ACK',
      'conversation_id': conversationId,
      'seq_id': seqId,
    });
  }

  Future<void> sendBatch(List<Map<String, dynamic>> messages) async {
    await connect();

    sendFrame({
      'type': 'SEND_BATCH',
      'messages': messages,
    });
  }

  /// "Delete for me": removes [seqId] from THIS account's local history only.
  ///
  /// Purely local — no REST call, no WebSocket frame, nothing reaches the
  /// server or other participants. The canonical row stays in SQLite (hidden
  /// by a separate record), so a later sync or re-delivery cannot bring the
  /// message back. Contrast with [deleteMessage] (delete for everyone).
  /// Returns false when the message isn't stored locally.
  Future<bool> deleteMessageForMe({
    required String conversationId,
    required int seqId,
  }) =>
      _messagesDao.hideMessageForMe(conversationId, seqId);

  /// seq_ids hidden with "Delete for me" in [conversationId].
  Future<Set<int>> getLocallyDeletedSeqIds(String conversationId) =>
      _messagesDao.getLocallyDeletedSeqIds(conversationId);

  /// Drops messages hidden with "Delete for me". Messages without a seq_id
  /// (unsent) can't be hidden this way and always pass through.
  static List<ChatMessage> excludeLocallyDeleted(
    List<ChatMessage> messages,
    Set<int> hiddenSeqIds,
  ) {
    if (hiddenSeqIds.isEmpty) return messages;
    return messages
        .where((m) => m.seqId == null || !hiddenSeqIds.contains(m.seqId))
        .toList();
  }

  /// Highest seq_id the user has RECEIVED, hidden messages included — the
  /// read cursor must cover a message even after it was deleted for me.
  static int highestReceivedSeqId(
    Iterable<ChatMessage> visible,
    Set<int> hiddenSeqIds,
  ) {
    var max = 0;
    for (final message in visible) {
      final seq = message.seqId;
      if (seq != null && seq > max) max = seq;
    }
    for (final seq in hiddenSeqIds) {
      if (seq > max) max = seq;
    }
    return max;
  }


  /// The whole cached history of [conversationId]. With
  /// [resolveMissingMetadata], attachments whose name or type isn't cached
  /// are looked up on the server one by one (slow, network); without it
  /// only local metadata is used.

  Future<List<ChatMessage>> loadCachedMessages(
    String conversationId, {
    bool resolveMissingMetadata = true,
  }) async {
    await _ensureDeletedUnsentIdsLoaded();
    final currentUserId = await getCurrentUserId() ?? '';
    // Load hidden rows too: they are not shown, but a visible reply that
    // quotes one must keep its quote ("Delete for me" removes the message
    // from view, it doesn't rewrite other messages).
    final allRows = await _messagesDao.getMessagesForConversation(
      conversationId,
      includeLocallyDeleted: true,
    );
    final hiddenSeqIds = await _messagesDao.getLocallyDeletedSeqIds(
      conversationId,
    );
    final rows = hiddenSeqIds.isEmpty
        ? allRows
        : allRows
            .where((r) => r.seqId == null || !hiddenSeqIds.contains(r.seqId))
            .toList();

    if (rows.isEmpty) return const [];

    final activeRows = rows
        .where((r) => !_deletedUnsentLocalIds.contains(r.localId))
        .toList();

    if (activeRows.isEmpty) return const [];

    final senderIds = activeRows
        .map((r) => r.senderId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final names = <String, String>{};

    final senders = await _usersDao.getUsersByIds(senderIds);
    for (final id in senderIds) {
      final cached = senders[id];
      if (cached != null) {
        final display = (cached.displayName ?? '').trim();
        final username = (cached.username ?? '').trim();
        names[id] = display.isNotEmpty ? display : username;
      }
    }

    var messages = activeRows.map((r) {
      return ChatMessage.fromRow(
        r,
        currentUserId: currentUserId,
        names: names,
      );
    }).toList();

    if (hiddenSeqIds.isNotEmpty) {
      messages = _keepQuotesOfLocallyDeleted(
        messages,
        [
          for (final r in allRows)
            if (r.seqId != null && hiddenSeqIds.contains(r.seqId))
              ChatMessage.fromRow(
                r,
                currentUserId: currentUserId,
                names: names,
              ),
        ],
      );
    }

    messages = await withReactions(conversationId, messages);

    return hydrateMessagesWithAttachmentMetadata(
      messages,
      resolveMissingMetadata: resolveMissingMetadata,
    );

  }

  /// One page of cached history for paged display: like [loadCachedMessages]
  /// (same filtering, names and attachment metadata) but limited to
  /// sequenced messages below [beforeSeqId] and at or above [fromSeqId], the
  /// newest [limit] of them. Pending sends are included only on the newest
  /// page ([beforeSeqId] null). Reply quotes whose original lies outside the
  /// page are resolved here from SQLite, since the screen can only resolve
  /// quotes against what it has loaded. No network.
  /// [floorSeqId] is the lowest seq_id the page covered (hidden rows
  /// included), the cursor for the next older page; null for an empty page.
  /// With [resolveNames], names of senders not cached are looked up on the
  /// server. [account] is the signed-in user, when the caller knows it.
  Future<({List<ChatMessage> messages, bool hasOlder, int? floorSeqId})>
      loadCachedMessagesPage(
    String conversationId, {
    int? limit,
    int? beforeSeqId,
    int? fromSeqId,
    bool resolveNames = false,
    String? account,
  }) async {
    await _ensureDeletedUnsentIdsLoaded();
    final currentUserId = account ?? await getCurrentUserId() ?? '';
    final page = await _messagesDao.getMessagesPage(
      conversationId,
      limit: limit,
      beforeSeqId: beforeSeqId,
      fromSeqId: fromSeqId,
      includeUnsequenced: beforeSeqId == null,
    );
    final loaded = await _hydratePage(conversationId, currentUserId, page);
    if (!resolveNames) return loaded;
    return (
      messages: await _withSenderNames(loaded.messages),
      hasOlder: loaded.hasOlder,
      floorSeqId: loaded.floorSeqId,
    );
  }

  Future<MessageSearch> localSearch() async {
    await _ensureDeletedUnsentIdsLoaded();
    final account = await getCurrentUserId();
    if (account == null || account.isEmpty) throw StateError('Signed out');
    return MessageSearch(account, isUnsentMessageDeleted);
  }

  Future<({List<ChatMessage> messages, bool older, bool newer})?> searchWindow(
    String conversationId,
    String localId, {
    required int before,
    required int after,
    required String account,
  }) async {
    final search = await localSearch();
    if (search.account != account) return null;
    final window = await search.window(
      conversationId,
      localId,
      before: before,
      after: after,
    );
    if (window == null) return null;
    final page = await _hydratePage(
      conversationId,
      account,
      (rows: window.rows, hasOlder: window.older),
    );
    if (await getCurrentUserId() != account) return null;
    return (messages: page.messages, older: window.older, newer: window.newer);
  }

  Future<({List<ChatMessage> messages, bool hasOlder, int? floorSeqId})>
      _hydratePage(
    String conversationId,
    String currentUserId,
    ({List<MessageRow> rows, bool hasOlder}) page,
  ) async {
    final hiddenSeqIds = await _messagesDao.getLocallyDeletedSeqIds(
      conversationId,
    );

    final activeRows = page.rows
        .where((r) => r.seqId == null || !hiddenSeqIds.contains(r.seqId))
        .where((r) => !_deletedUnsentLocalIds.contains(r.localId))
        .toList();

    final pageSeqIds = {
      for (final r in page.rows)
        if (r.seqId != null) r.seqId!,
    };
    final outsideQuoted = {
      for (final r in activeRows)
        if (r.replyToSeqId != null && !pageSeqIds.contains(r.replyToSeqId))
          r.replyToSeqId!,
    };
    final quoteRows = [
      for (final r in page.rows)
        if (r.seqId != null && hiddenSeqIds.contains(r.seqId)) r,
      ...await _messagesDao.getMessagesBySeqIds(conversationId, outsideQuoted),
    ];

    final floorSeqId = pageSeqIds.isEmpty ? null : pageSeqIds.reduce(math.min);

    if (activeRows.isEmpty) {
      return (
        messages: const <ChatMessage>[],
        hasOlder: page.hasOlder,
        floorSeqId: floorSeqId,
      );
    }

    final senderIds = {
      for (final r in [...activeRows, ...quoteRows])
        if (r.senderId.isNotEmpty) r.senderId,
    }.toList();
    final names = <String, String>{};
    final senders = await _usersDao.getUsersByIds(senderIds);
    for (final id in senderIds) {
      final cached = senders[id];
      if (cached != null) {
        final display = (cached.displayName ?? '').trim();
        final username = (cached.username ?? '').trim();
        names[id] = display.isNotEmpty ? display : username;
      }
    }

    ChatMessage fromRow(MessageRow r) =>
        ChatMessage.fromRow(r, currentUserId: currentUserId, names: names);

    var messages = activeRows.map(fromRow).toList();
    if (quoteRows.isNotEmpty) {
      messages = _keepQuotesOfLocallyDeleted(
        messages,
        quoteRows.map(fromRow).toList(),
      );
    }
    messages = await withReactions(conversationId, messages);

    return (
      // Local metadata only: this page is what a chat shows the moment it
      // opens, so it must never wait on the network. Attachments whose name
      // or type isn't cached yet are resolved (and cached) by the chat
      // screen after its sync, in the background.
      messages: await hydrateMessagesWithAttachmentMetadata(
        messages,
        resolveMissingMetadata: false,
      ),
      hasOlder: page.hasOlder,
      floorSeqId: floorSeqId,
    );

  }

  /// A visible reply to a message the user deleted "for me" keeps showing
  /// that message's quote. The screen resolves quotes from the visible list
  /// only, so the quote is resolved here against the hidden originals.
  static List<ChatMessage> _keepQuotesOfLocallyDeleted(
    List<ChatMessage> visible,
    List<ChatMessage> hidden,
  ) {
    final hiddenBySeq = <int, ChatMessage>{
      for (final message in hidden)
        if (message.seqId != null) message.seqId!: message,
    };

    return visible.map((message) {
      final quotedSeq = message.replyTo?.seqId;
      final original = quotedSeq == null ? null : hiddenBySeq[quotedSeq];
      if (original == null) return message;
      return message.copyWith(replyTo: ChatReplyPreview.fromMessage(original));
    }).toList();
  }

  /// Fetches what [conversationId] missed and stores it. Callers read what
  /// they show from SQLite afterwards (a page, not the whole history).
  /// [priority] is for the chat on screen: it does not wait for the
  /// catch-up of the other conversations.
  Future<void> syncConversation(
    String conversationId, {
    int lastSeqId = 0,
    bool priority = false,
  }) {
    final active = _activeSyncs[conversationId];
    if (active != null) {
      if (priority && _waitingSyncs.remove(active)) {
        active.priority = true;
        _waitingSyncs.insert(0, active);
      }
      return active.done.future;
    }
    if (_disposed) return Future.value();

    final sync = _QueuedSync(conversationId, lastSeqId, priority: priority);
    _activeSyncs[conversationId] = sync;
    priority ? _waitingSyncs.insert(0, sync) : _waitingSyncs.add(sync);
    unawaited(_runWaitingSyncs());
    return sync.done.future;
  }

  Future<void> _runWaitingSyncs() async {
    if (_syncQueueRunning) return;
    _syncQueueRunning = true;
    try {
      while (_waitingSyncs.isNotEmpty) {
        await _runSync(_waitingSyncs.removeAt(0));
      }
    } finally {
      _syncQueueRunning = false;
    }
  }

  /// Runs one sync. A failing one never holds up the queue behind it.
  Future<void> _runSync(_QueuedSync sync) async {
    try {
      await _performSync(sync);
      if (!sync.done.isCompleted) sync.done.complete();
    } catch (e, stack) {
      if (!sync.done.isCompleted) sync.done.completeError(e, stack);
    } finally {
      if (identical(_activeSyncs[sync.conversationId], sync)) {
        _activeSyncs.remove(sync.conversationId);
      }
    }
  }

  void _cancelWaitingSyncs() {
    for (final sync in _waitingSyncs) {
      if (!sync.done.isCompleted) sync.done.complete();
    }
    _waitingSyncs.clear();
  }

  Future<void> _performSync(_QueuedSync sync) async {
    final conversationId = sync.conversationId;
    if (_disposed) return;

    try {
      await connect();
    } catch (e) {
      debugPrint('CHAT_DIAG: syncConversation connect failed: $e');
    }

    if (_disposed) return;

    final currentUserId = await getCurrentUserId() ?? '';

    if (currentUserId.isEmpty) {
      debugPrint(
        'CHAT_DIAG: READ_PATH SYNC_CONVERSATION aborted — currentUserId is '
        'empty, cannot classify senders or resolve the sync cursor safely '
        '(conversationId=$conversationId)',
      );
      return;
    }

    var cursor = sync.lastSeqId;

    if (cursor == 0) {
      cursor = await _membersDao.getLastSyncedSeqId(
        conversationId,
        currentUserId,
      );
    }

    final int initialSyncCursor = cursor;

    var anyRowsMutated = false;

    try {
      debugPrint(
        'CHAT_DIAG: SYNC START conversationId=$conversationId cursor=$cursor',
      );

      var hasMore = true;
      var pages = 0;
      var pageRetries = 0;

      while (hasMore && pages < 20) {
        if (_disposed) return;
        pages++;
        final completer = Completer<Map<String, dynamic>>();
        _pendingSync = completer;

        debugPrint('CHAT_DIAG: PENDING SYNC CREATED');

        Map<String, dynamic> batch;

        try {
          sendFrame({
            'type': 'SYNC_CONVERSATION',
            'conversation_id': conversationId,
            'last_seq_id': cursor,
          });
          batch = await completer.future.timeout(
            const Duration(seconds: 12),
          );
          pageRetries = 0;
        } on TimeoutException {
          if (_disposed) return;
          debugPrint(
            'CHAT SYNC TIMEOUT conversation=$conversationId last_seq_id=$cursor',
          );

          // SYNC_FAILED causes and timeouts are transient (contract §10).
          // Retry the same page (same cursor) at most twice before giving
          // up and falling back to the local cache. Retries count towards
          // the 20-page safety budget above.
          pageRetries++;
          if (pageRetries <= 2) {
            debugPrint(
              'CHAT_DIAG: SYNC page retry $pageRetries/2 after timeout '
              'conv=$conversationId cursor=$cursor',
            );
            continue;
          }
          break;
        } catch (e) {
          if (_disposed) return;
          debugPrint('CHAT SYNC COMPLETER ERROR: $e');
          break;
        } finally {
          if (identical(_pendingSync, completer)) {
            _pendingSync = null;
          }
        }

        if (_disposed) return;

        final type = _wsType(batch);
        final payload = _wsPayload(batch);

        if (type == 'ERROR' ||
            type.contains('ERROR') ||
            type.contains('FAIL')) {
          final code = (batch['code'] ?? payload['code'] ?? 'UNKNOWN').toString();

          final message = (batch['message'] ??
                  payload['message'] ??
                  'Failed to synchronize conversation.')
              .toString();

          debugPrint('CHAT SYNC ERROR (code=$code): $message');

          pageRetries++;
          if (pageRetries <= 2) {
            debugPrint(
              'CHAT_DIAG: SYNC page retry $pageRetries/2 after ERROR '
              'code=$code conv=$conversationId cursor=$cursor',
            );
            continue;
          }
          break;
        }

        final rawMessages = payload['messages'] ??
            batch['messages'] ??
            payload['data'] ??
            batch['data'];

        final list = rawMessages is List ? rawMessages : const [];
        final pageItems = <ChatMessage>[];
        final ownRows = <MessageRow>[];
        final incomingRows = <MessageRow>[];
        final authoritativeIncomingLocalIds = <String>{};

        for (final item in list.whereType<Map>()) {
          final incoming = messageFromWs(
            Map<String, dynamic>.from(item),
            currentUserId: currentUserId,
          );

          if (incoming.localId.isNotEmpty &&
              _deletedUnsentLocalIds.contains(incoming.localId)) {
            continue;
          }

          pageItems.add(incoming);

          if (incoming.isMe) {
            ownRows.add(incoming.toRow());
          } else {
            final row =
                incoming.copyWith(status: ChatMessageStatus.delivered).toRow();
            incomingRows.add(row);
            if (incoming.hasAuthoritativeCreatedAt) {
              authoritativeIncomingLocalIds.add(row.localId);
            }
          }
        }

        final deleted = payload['deleted_seq_ids'] ??
            payload['deletedSeqIds'] ??
            batch['deleted_seq_ids'] ??
            batch['deletedSeqIds'];

        final deletedIds = <int>[];

        if (deleted is List) {
          for (final value in deleted) {
            final seq = parseSeqId(value);
            if (seq != null) deletedIds.add(seq);
          }
        }

        final edited =
            payload['edited_messages'] ?? batch['edited_messages'];
        final edits = <MessageEdit>[
          if (edited is List)
            for (final item in edited.whereType<Map>()) ?_parseEdit(item),
        ];

        final reads = payload['messages_reads'] ??
            payload['messagesReads'] ??
            batch['messages_reads'] ??
            batch['messagesReads'];

        final messagesReads = <({String userId, int lastReadSeqId})>[];

        if (reads is List) {
          for (final item in reads.whereType<Map>()) {
            final uid = (item['user_id'] ?? item['userId'] ?? '')
                .toString()
                .trim();
            final seq = parseSeqId(
              item['last_read_seq_id'] ?? item['lastReadSeqId'],
            );
            if (uid.isNotEmpty && seq != null && seq > 0) {
              messagesReads.add((userId: uid, lastReadSeqId: seq));
            }
          }
        }

        // messages_delivered: [{user_id, last_synced_seq_id}] — the highest
        // seq each member's device has received (backend PR #94). Recovers
        // double ticks missed while this device was offline. Our own entry
        // is skipped: receipts only count OTHER members.
        final delivers = payload['messages_delivered'] ??
            payload['messagesDelivered'] ??
            batch['messages_delivered'] ??
            batch['messagesDelivered'];

        final messagesDelivered = <({String userId, int lastSyncedSeqId})>[];

        if (delivers is List) {
          for (final item in delivers.whereType<Map>()) {
            final uid = (item['user_id'] ?? item['userId'] ?? '')
                .toString()
                .trim();
            final seq = parseSeqId(
              item['last_synced_seq_id'] ?? item['lastSyncedSeqId'],
            );
            if (uid.isNotEmpty &&
                uid != currentUserId &&
                seq != null &&
                seq > 0) {
              messagesDelivered.add((userId: uid, lastSyncedSeqId: seq));
            }
          }
        }

        // Same forward-only per-member cursor a live MESSAGE_DELIVERED frame
        // advances, so a later SEND_ACK is boosted consistently.
        if (messagesDelivered.isNotEmpty) {
          final cursors = _deliveredCursorByMember.putIfAbsent(
            conversationId,
            () => <String, int>{},
          );
          for (final delivered in messagesDelivered) {
            cursors[delivered.userId] = math.max(
              cursors[delivered.userId] ?? 0,
              delivered.lastSyncedSeqId,
            );
          }
        }

        var maxSeq = cursor;

        for (final message in pageItems) {
          final seq = message.seqId;
          if (seq != null && seq > maxSeq) maxSeq = seq;
        }

        // Each page message carries its complete reaction list (omitted
        // when it has none). A reaction this device just sent and the
        // server may not have stored yet is not overwritten.
        final unconfirmedSeqIds = {
          for (final pending in _unconfirmedReactions)
            if (pending.conversationId == conversationId) pending.seqId,
        };
        final reactionsBySeqId = <int, List<ChatReaction>>{
          for (final message in pageItems)
            if (message.seqId != null &&
                !message.isDeleted &&
                !unconfirmedSeqIds.contains(message.seqId))
              message.seqId!: message.reactions,
        };

        if (ownRows.isNotEmpty ||
            incomingRows.isNotEmpty ||
            deletedIds.isNotEmpty ||
            edits.isNotEmpty ||
            messagesReads.isNotEmpty ||
            messagesDelivered.isNotEmpty) {
          anyRowsMutated = true;
        }

        // ONE transaction for the whole page: message upserts, tombstones,
        // messages_reads cursor-to-receipt translation, and forward-only cursor move.
        // SYNC_ACK below is sent strictly AFTER the commit.
        await _messagesDao.applySyncPage(
          conversationId,
          currentUserId,
          ownMessages: ownRows,
          incomingMessages: incomingRows,
          deletedSeqIds: deletedIds,
          edits: edits,
          messagesReads: messagesReads,
          messagesDelivered: messagesDelivered,
          newCursorSeqId: maxSeq > cursor ? maxSeq : null,
          deliveredWatermark: await getDeliveredWatermark(conversationId),
          readWatermark: await getReadWatermark(conversationId),
          revivableDeletedSeqIds: _revivableSeqIdsFor(conversationId),
          authoritativeCreatedAtLocalIds: authoritativeIncomingLocalIds,
          reactionsBySeqId: reactionsBySeqId,
        );

        if (_disposed) return;

        final genuinelyMissed = pageItems
            .where((m) =>
                !m.isMe &&
                !m.isDeleted &&
                m.kind != ChatMessageKind.deleted &&
                m.seqId != null &&
                m.seqId! > initialSyncCursor)
            .toList();

        // In a background task FCM has already shown the notification.
        if (genuinelyMissed.isNotEmpty && !backgroundTask) {
          String? convTitle;
          try {
            final convRow = await _conversationsDao.getConversationById(conversationId);
            if (convRow != null && convRow.title != null && convRow.title!.trim().isNotEmpty) {
              convTitle = convRow.title!.trim();
            }
          } catch (_) {}
          await NotificationService.instance.handleRecoveredSyncMessages(
            conversationId,
            genuinelyMissed,
            conversationTitle: convTitle,
          );
        }

        // Freshly persisted rows or receipts from messages_reads:
        // fold into aggregated statuses immediately.
        final syncAudience =
            await _audienceMemberIds(conversationId, currentUserId);
        if (syncAudience.isNotEmpty) {
          await _messagesDao.applyAggregatedReceiptStatuses(
            conversationId,
            currentUserId,
            audienceSize: syncAudience.length,
          );
        }
        await _applyAggregatedReceipts(conversationId, currentUserId);

        int? deliveredSeqId;
        for (final message in pageItems) {
          if (message.isMe || message.seqId == null) continue;
          if (deliveredSeqId == null || message.seqId! > deliveredSeqId) {
            deliveredSeqId = message.seqId;
          }
        }

        if (_disposed) return;

        if (deliveredSeqId != null) {
          debugPrint(
            '[CHAT_DIAG] Acking delivery for synced messages: conv=$conversationId seq=$deliveredSeqId',
          );
          ackDelivery(conversationId: conversationId, seqId: deliveredSeqId);
        }

        hasMore = payload['has_more'] == true ||
            payload['hasMore'] == true ||
            batch['has_more'] == true ||
            batch['hasMore'] == true;

        if (_disposed) return;

        sendFrame({
          'type': 'SYNC_ACK',
          'conversation_id': conversationId,
          'updated_last_seq_id': maxSeq,
          'acked_deleted_seq_ids': deletedIds,
          'acked_edited_seq_ids': [for (final edit in edits) edit.seqId],
        });

        // A sync reaches screens as a whole; edits change messages already
        // on screen, so each is announced like a live one.
        for (final edit in edits) {
          _announceEdit(conversationId, edit.seqId);
        }

        cursor = maxSeq;

        if (list.isEmpty) hasMore = false;

        // The user opened a chat while this one catches up: it goes first.
        // Only here, where no reply of this sync is outstanding.
        while (hasMore &&
            !sync.priority &&
            _waitingSyncs.isNotEmpty &&
            _waitingSyncs.first.priority) {
          await _runSync(_waitingSyncs.removeAt(0));
        }
      }
    } catch (e) {
      debugPrint('SYNC CONVERSATION ERROR: $e');
    } finally {
      if (!_disposed) {
        await refreshUnreadIndicator(conversationIds: [conversationId]);
        if (anyRowsMutated && !_frames.isClosed) {
          _frames.add({
            'type': 'CONVERSATION_SYNCED',
            'conversation_id': conversationId,
          });
        }
      }
    }
  }

  Future<List<ChatMessage>> _withSenderNames(List<ChatMessage> messages) async {
    final ids = messages
        .map((m) => m.senderId.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (ids.isEmpty) return messages;

    final names = await getUserNamesBatch(ids);

    if (names.isEmpty) return messages;

    return messages.map((message) {
      final name = names[message.senderId];
      if (name == null || name.trim().isEmpty) return message;
      return message.copyWith(senderName: name);
    }).toList();
  }

  ChatMessage messageFromWs(
    Map<String, dynamic> json, {
    required String currentUserId,
    Map<String, String> names = const {},
  }) {
    final message = ChatMessage.fromGatewayMessage(
      json,
      currentUserId: currentUserId,
      status: ChatMessageStatus.sent,
    );

    final name = names[message.senderId];

    if (name == null || name.trim().isEmpty) return message;

    return message.copyWith(senderName: name);
  }

  void ackDelivery({
    required String conversationId,
    required int seqId,
  }) {
    if (!isConnected) {
      debugPrint(
        '[CHAT_DIAG] ACK_DELIVERY queued (socket not connected): conv=$conversationId seq=$seqId',
      );
      _queueAck(_pendingDeliveryAcks, conversationId, seqId);
      return;
    }

    debugPrint('[CHAT_DIAG] ACK_DELIVERY sent: conv=$conversationId seq=$seqId');

    sendFrame({
      'type': 'ACK_DELIVERY',
      'conversation_id': conversationId,
      'seq_id': seqId,
    });
  }

  void ackRead({
    required String conversationId,
    required int lastReadSeqId,
  }) {
    if (!isConnected) {
      debugPrint(
        '[CHAT_DIAG] ACK_READ queued (socket not connected): conv=$conversationId seq=$lastReadSeqId',
      );
      _queueAck(_pendingReadAcks, conversationId, lastReadSeqId);
      return;
    }

    debugPrint(
      '[CHAT_DIAG] ACK_READ sent: conv=$conversationId seq=$lastReadSeqId',
    );

    sendFrame({
      'type': 'ACK_READ',
      'conversation_id': conversationId,
      'last_read_seq_id': lastReadSeqId,
    });
  }

  Future<void> markConversationRead(String conversationId, int seqId) async {
    if (conversationId.trim().isEmpty) return;

    final currentUserId = await getCurrentUserId() ?? '';
    if (currentUserId.isEmpty) return;

    await _membersDao.updateLastReadSeqId(conversationId, currentUserId, seqId);
    await refreshUnreadIndicator();
    // For the chat list, which counts from what was just stored.
    if (!_frames.isClosed) {
      _frames.add({
        'type': 'CONVERSATION_READ',
        'conversation_id': conversationId,
      });
    }
  }

  /// Marks everything stored of [conversationId] as read without opening it
  /// (from the chat list or a notification). The sender is told under the
  /// same rule as in the chat: always in groups, else by the user's setting.
  Future<void> markAllRead(String conversationId) async {
    final newest = await _messagesDao.getMessagesPage(conversationId, limit: 1);
    final seqId = newest.rows.lastOrNull?.seqId;
    if (seqId == null) return;
    await markConversationRead(conversationId, seqId);

    final row = await _conversationsDao.getConversationById(conversationId);
    final group = row?.type.toUpperCase() == 'GROUP';
    if (!group) await PrivacySettingsStore.ensureLoaded();
    if (group || PrivacySettingsStore.readReceiptsEnabled) {
      ackRead(conversationId: conversationId, lastReadSeqId: seqId);
    }
  }

  /// The current user's own read cursor in [conversationId] as stored on
  /// this phone: every message up to it has been seen. 0 when unknown.
  Future<int> ownReadCursor(String conversationId, {String? account}) async {
    final currentUserId = account ?? await getCurrentUserId() ?? '';
    if (currentUserId.isEmpty || conversationId.isEmpty) return 0;
    final row = await _membersDao.getMember(conversationId, currentUserId);
    return row?.lastReadSeqId ?? 0;
  }

  Future<Map<String, int>> getUnreadCounts(List<String> conversationIds) async {
    final currentUserId = await getCurrentUserId() ?? '';
    final ids = conversationIds.where((id) => id.isNotEmpty).toList();

    if (currentUserId.isEmpty || ids.isEmpty) return {};

    final memberships = await _membersDao.getMembershipsOf(currentUserId, ids);
    final lastReadSeqIds = <String, int>{
      for (final id in ids) id: memberships[id]?.lastReadSeqId ?? 0,
    };

    return _messagesDao.getUnreadCounts(lastReadSeqIds, currentUserId);
  }

  /// Recomputes the Chats-tab unread dot.
  ///
  /// [conversationIds] names the conversations that just changed; the dot
  /// itself is "any conversation has unread messages", so it is always
  /// decided over every conversation. (Deciding it from the changed ones
  /// alone cleared the dot whenever a read conversation synced or received
  /// a frame while another one still had unread messages.) The counts are
  /// one batched statement per 100 conversations, so this stays cheap.
  Future<void> refreshUnreadIndicator({List<String>? conversationIds}) async {
    try {
      final rows = await _conversationsDao.getAllConversations();
      final ids = rows
          .map((row) => row.id.trim())
          .where((id) => id.isNotEmpty)
          .toList();

      if (ids.isEmpty) {
        _setUnreadIndicator(false);
        return;
      }

      final counts = await getUnreadCounts(ids);
      _setUnreadIndicator(counts.values.any((count) => count > 0));
    } catch (e) {
      debugPrint('CHAT UNREAD INDICATOR REFRESH ERROR: $e');
    }
  }

  /// Sends a DELETE_MESSAGE request for one seq id.
  ///
  /// There is NO client-side deletion window anymore: the backend is the
  /// single authority on whether a message may still be deleted and answers
  /// with the MESSAGE_DELETED broadcast (success — applied like any other
  /// member's delete) or DELETE_FAILED / ERROR (rejection — handled by
  /// [_handleDeleteFailureFrame]). The request is recorded as in-flight so
  /// exactly one outstanding delete can be attributed to such a rejection.
  Future<void> deleteMessage({
    required String conversationId,
    required int seqId,
  }) async {
    if (conversationId.trim().isEmpty) {
      throw ChatServiceException(currentL10n().somethingWentWrongTryAgain);
    }

    if (seqId <= 0) {
      throw ChatServiceException(currentL10n().messageStillSending);
    }

    // Cache pre-deletion snapshot for local rollback if DELETE_FAILED occurs
    final snapshot = await _messagesDao.getMessageBySeqId(
      conversationId.trim(),
      seqId,
    );
    if (snapshot != null) {
      _pendingDeleteSnapshots['${conversationId.trim()}:$seqId'] = snapshot;
    }

    await connect();

    _inFlightDeleteConversationId = conversationId.trim();
    _inFlightDeleteSeqId = seqId;
    _inFlightDeleteAt = DateTime.now();

    sendFrame({
      'type': 'DELETE_MESSAGE',
      'conversation_id': conversationId.trim(),
      'seq_id': seqId,
    });
  }

  /// Safely deletes a local unsent or failed message by [localId].
  ///
  /// Prevents the message from being sent or retried by removing it from the
  /// in-flight sends set, local outbox, and SQLite database. Any delayed
  /// or late server frames (SEND_ACK / PUSH_MESSAGE) for this [localId] are
  /// dropped to avoid reviving the deleted draft.
  Future<void> deleteUnsentMessage(String localId) async {
    final trimmedId = localId.trim();
    if (trimmedId.isEmpty) return;

    await _ensureDeletedUnsentIdsLoaded();
    _deletedUnsentLocalIds.add(trimmedId);
    unawaited(_persistDeletedUnsentIds());

    _inFlightSends.remove(trimmedId);

    try {
      await _messagesDao.deleteMessage(trimmedId);
    } catch (e) {
      debugPrint('CHAT_DIAG: deleteUnsentMessage error for $trimmedId: $e');
    }
  }

  void ackDelete({
    required String conversationId,
    required int seqId,
  }) {
    if (!isConnected) {
      debugPrint(
        '[CHAT_DIAG] DELETE_ACK queued (socket not connected): conv=$conversationId seq=$seqId',
      );
      _queueDeleteAck(conversationId, seqId);
      return;
    }

    debugPrint('[CHAT_DIAG] DELETE_ACK sent: conv=$conversationId seq=$seqId');

    sendFrame({
      'type': 'DELETE_ACK',
      'conversation_id': conversationId,
      'seq_id': seqId,
    });
  }

  void ackConversationUpdate(String conversationId) {
    if (!isConnected) return;

    sendFrame({
      'type': 'ACK_CONVERSATION_UPDATE',
      'conversation_id': conversationId,
    });
  }

  Future<void> disconnect() {
    _connectionManager.cancelPendingRetry();
    return _detachSocket();
  }

  Future<void> _detachSocket() async {
    final socket = _socket;
    final subscription = _socketSub;
    _socket = null;
    _socketSub = null;
    _clearSendAckTimers();
    // No pulse can arrive or leave any more; receivers expire ours.
    typingTracker.clearAll();
    _typingSender.reset();

    final pendingSync = _pendingSync;
    _pendingSync = null;
    if (pendingSync != null && !pendingSync.isCompleted) {
      pendingSync.completeError(ChatTransportException(currentL10n().errorNetwork));
    }

    try {
      await subscription?.cancel();
    } catch (_) {}
    try {
      await socket?.close();
    } catch (_) {}
  }

  /// Runs a REST call and, on HTTP 401, refreshes the access token once
  /// and retries the call once (P-08).
  ///
  /// The WS socket survives access-token expiry (JWT auth happens only at
  /// the upgrade handshake), so chat keeps flowing while every REST call
  /// starts failing 401 — without this wrapper the service silently
  /// degrades to cached data until the user re-logs in.
  ///
  /// [run] MUST build its headers via _authHeaders() on every invocation
  /// so the retry picks up the refreshed token.
  Future<http.Response> _withAuthRefresh(
    Future<http.Response> Function() run,
  ) async {
    final response = await run();

    if (response.statusCode != 401) return response;

    debugPrint(
      'CHAT_DIAG: REST 401 — refreshing the access token and retrying once',
    );

    final refreshed =
        await _refreshAccessTokenOnce() == RefreshResult.refreshed;
    if (!refreshed) {
      // Surface the original 401 to the caller's normal error handling.
      return response;
    }

    return run();
  }

  /// One shared refresh attempt, coordinated app-wide by [AuthSession] so the
  /// chat socket never races a REST-triggered refresh of the single-use
  /// refresh token.
  Future<RefreshResult> _refreshAccessTokenOnce() async {
    // Never from a background isolate: it cannot share the app's in-flight
    // refresh, and a second use of the rotated refresh token fails and
    // signs the user out. The app refreshes when it is opened.
    if (backgroundTask) return RefreshResult.temporaryFailure;
    final result = await _authSession.refresh();
    debugPrint('CHAT_DIAG: access token refresh result: ${result.name}');
    return result;
  }

  Future<Map<String, String>> _authHeaders() async {
    final accessToken = await _tokenStorage.getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      throw ChatServiceException(
        currentL10n().errorSessionExpired,
      );
    }

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $accessToken',
    };
  }

  Map<String, dynamic> _decodeMap(http.Response response) {
    if (response.body.isEmpty) return <String, dynamic>{};

    final decoded = jsonDecode(response.body);

    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);

    throw ChatServiceException(currentL10n().errorServer);
  }

  String _extractError(http.Response response) {
    try {
      if (response.body.isEmpty) {
        return 'Request failed (${response.statusCode})';
      }

      final decoded = jsonDecode(response.body);

      if (decoded is Map) {
        final error = decoded['error'] ?? decoded['message'];

        if (error != null && error.toString().isNotEmpty) {
          return error.toString();
        }
      }
    } catch (_) {}

    return 'Request failed (${response.statusCode})';
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ChatServiceException(
        _extractError(response),
        statusCode: response.statusCode,
      );
    }
  }

  void _debugResponse(String operation, http.Response response) {
    debugPrint('$operation STATUS: ${response.statusCode}');
    // Bodies carry message content, personal data and presigned URLs:
    // debug builds only.
    if (kDebugMode) {
      debugPrint('$operation BODY: ${redactForLog(_printableBody(response))}');
    }
  }

  String _printableBody(http.Response response) {
    final bytes = response.bodyBytes;
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();

    if (bytes.isEmpty) return '<empty>';

    final isImage = contentType.contains('image/') ||
        (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) ||
        (bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50);

    final isBinary = isImage ||
        contentType.contains('octet-stream') ||
        contentType.contains('gzip') ||
        contentType.contains('protobuf');

    if (isBinary) {
      return '<${contentType.isEmpty ? 'binary' : contentType} ${bytes.length} bytes>';
    }

    final body = response.body;

    if (body.length > 2000) {
      return '${body.substring(0, 2000)}… (${body.length} chars)';
    }

    return body;
  }

  Future<void> dispose() async {
    _disposed = true;
    _connectionManager.dispose();
    await disconnect();
    typingTracker.dispose();

    if (!_frames.isClosed) {
      await _frames.close();
    }

    _client.close();
    _workspace.dispose();
  }
}

class _PendingEdit {
  /// The message as it was before the edit.
  final MessageRow original;
  final String text;
  final DateTime sentAt = DateTime.now();

  _PendingEdit({required this.original, required this.text});
}

class _PendingReaction {
  final String conversationId;
  final int seqId;
  final String userId;
  final String emoji;
  final bool add;
  final DateTime sentAt;

  const _PendingReaction({
    required this.conversationId,
    required this.seqId,
    required this.userId,
    required this.emoji,
    required this.add,
    required this.sentAt,
  });
}

/// Kept so older screens that still construct LocalChatService compile.
class LocalChatService extends ChatService {
  LocalChatService({super.client, super.workspace});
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

String _extensionOf(String fileName) {
  final text = fileName.trim().toLowerCase();

  if (!text.contains('.')) return '';

  final ext = text.split('.').last.trim();

  if (ext.contains('/') || ext.contains('\\')) return '';

  return ext;
}

/// The fewest waveform bars the assets service accepts.
const minUploadWaveformBars = 16;

/// The extra upload field for a voice note: `metadata.audio` with its
/// length and waveform, stored by the backend in `assets.metadata` so
/// receivers can draw the note before downloading it. Nothing for other
/// files, or when neither value is usable.
///
/// The backend rejects the whole upload (400) for a waveform under 16 or
/// over 128 bytes, so a short note's few bars are stretched to 16.
Map<String, Object> voiceUploadFields({
  required String mimeType,
  Duration? duration,
  Uint8List? waveform,
}) {
  if (!mimeType.toLowerCase().startsWith('audio/')) return const {};
  final bars = _uploadWaveform(waveform);
  final audio = <String, Object>{
    if (duration != null &&
        duration > Duration.zero &&
        duration <= const Duration(hours: 1))
      'duration_ms': duration.inMilliseconds,
    if (bars != null) 'waveform': base64Encode(bars),
  };
  if (audio.isEmpty) return const {};
  return {
    'metadata': {
      'audio': {...audio, 'is_voice_note': true},
    },
  };
}

/// What each photo and video type is called in `metadata`. Sent along: left
/// out, the backend takes it from the file's name and rejects the upload
/// (400) when a JPEG is called ".png".
const _pictureExtensions = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/quicktime': 'mov',
  'video/x-msvideo': 'avi',
};

/// The extra upload field for a photo or video: its size, and a video's
/// length, so receivers give it the right frame before downloading it.
/// Nothing for other files, or for values outside what the backend accepts
/// (it would reject the whole upload).
Map<String, Object> pictureUploadFields({
  required String mimeType,
  int? width,
  int? height,
  Duration? duration,
}) {
  final extension = _pictureExtensions[mimeType];
  if (extension == null) return const {};
  final isVideo = mimeType.startsWith('video/');
  final sized = isPictureSize(width, height);
  final timed =
      isVideo &&
      duration != null &&
      duration.inMilliseconds > 0 &&
      duration <= maxVideoLength;
  if (!sized && !timed) return const {};
  return {
    'metadata': {
      isVideo ? 'video' : 'image': {
        'extension': extension,
        if (sized) 'width': width!,
        if (sized) 'height': height!,
        if (timed) 'duration_ms': duration.inMilliseconds,
      },
    },
  };
}

/// [waveform] at 16 to 64 bars, or null when there is nothing to send.
Uint8List? _uploadWaveform(Uint8List? waveform) {
  if (waveform == null || waveform.isEmpty || waveform.length > 64) {
    return null;
  }
  if (waveform.length >= minUploadWaveformBars) return waveform;
  return Uint8List.fromList([
    for (var i = 0; i < minUploadWaveformBars; i++)
      waveform[i * waveform.length ~/ minUploadWaveformBars],
  ]);
}
