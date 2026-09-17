import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../local_storage/daos/asset_cache_dao.dart';
import '../local_storage/daos/conversation_members_dao.dart';
import '../local_storage/daos/conversations_dao.dart';
import '../local_storage/daos/messages_dao.dart';
import '../local_storage/daos/users_dao.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/message_row.dart';
import '../local_storage/models/user_row.dart';
import '../models/chat_models.dart';
import '../models/workspace_model.dart';
import 'auth_service.dart';
import 'token_storage.dart';
import 'workspace_service.dart';

const String frameTypeSendMessage = 'SEND_MESSAGE';

// Alias to keep backward compatibility with PascalCase usage.
// ignore: constant_identifier_names
const String FrameTypeSendMessage = frameTypeSendMessage;

class ChatServiceException implements Exception {
  final String message;

  ChatServiceException(this.message);

  @override
  String toString() => message;
}

/// REST: /api/v1/conversations
/// WS:   ws://10.0.2.2:8081/ws  (messages, sync, receipts)
/// DB:   nexus_sqlite_local_storage (local SQLite database cache)
class ChatService {
  static const String baseUrl = WorkspaceService.baseUrl;
  static const String wsUrl = 'ws://10.0.2.2:8081/ws';

  /// Client-side delete window requested by product.
  ///
  /// The provided Messaging/WebSocket docs only define DELETE_MESSAGE as a
  /// frame containing conversation_id + seq_id; they do not document a server
  /// time limit. The app enforces the one-hour limit before sending that frame.
  static const Duration messageDeletionWindow = Duration(hours: 1);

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

  WebSocket? _socket;
  StreamSubscription? _socketSub;

  /// Auto-reconnect state. The socket's onDone/onError schedule a bounded
  /// exponential backoff retry; a successful connect resets the counter.
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _disposed = false;

  /// Guards the one-per-conversation repair sync scheduled after a
  /// FAILED SEND_ACK (see _repairSyncAfterFailedAck).
  final Set<String> _failedAckRepairSyncs = {};

  /// Single-flight access-token refresh. The backend's refresh token is
  /// single-use — `RefreshToken` sets `revoked_at` on it before issuing a
  /// new pair — so two concurrent 401 handlers must share ONE refresh
  /// attempt: the loser of a race would fail with the just-rotated token,
  /// and AuthService.refreshToken() clears the stored tokens on failure
  /// (forced logout).
  Future<bool>? _tokenRefreshInFlight;

  final StreamController<Map<String, dynamic>> _frames =
      StreamController<Map<String, dynamic>>.broadcast();

  Completer<Map<String, dynamic>>? _pendingSync;
  int _activeSyncCount = 0;
  bool _isSyncing = false;
  String? _lastSentLocalId;

  final Map<String, int> _pendingDeliveryAcks = {};
  final Map<String, int> _pendingReadAcks = {};
  final Map<String, Set<int>> _pendingDeleteAcks = {};

  static final Map<String, int> _deliveredWatermarks = {};
  static final Map<String, int> _readWatermarks = {};

  ChatService({
    http.Client? client,
    WorkspaceService? workspace,
    ConversationsDao? conversationsDao,
    ConversationMembersDao? membersDao,
    MessagesDao? messagesDao,
    UsersDao? usersDao,
    AssetCacheDao? assetCacheDao,
  })  : _client = client ?? http.Client(),
        _workspace = workspace ?? WorkspaceService(),
        _conversationsDao = conversationsDao ?? const ConversationsDao(),
        _membersDao = membersDao ?? const ConversationMembersDao(),
        _messagesDao = messagesDao ?? const MessagesDao(),
        _usersDao = usersDao ?? const UsersDao(),
        _assetCacheDao = assetCacheDao ?? const AssetCacheDao();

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

  int? getDeliveredWatermark(String conversationId) {
    return _deliveredWatermarks[conversationId];
  }

  int? getReadWatermark(String conversationId) {
    return _readWatermarks[conversationId];
  }

  static String? _cachedUserId;

  static void clearAllCachedIdentities() {
    _cachedUserId = null;
    _deliveredWatermarks.clear();
    _readWatermarks.clear();
    unreadChatIndicatorNotifier.value = false;
    debugPrint('CHAT_DIAG: Stored identities, watermarks, and unread state cleared');
  }

  static bool isWithinMessageDeletionWindow(
    DateTime sentAt, {
    DateTime? now,
  }) {
    final age = (now ?? DateTime.now()).difference(sentAt);
    return age.isNegative || age <= messageDeletionWindow;
  }

  static bool canRequestMessageDeletionFromClient(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return false;
    }

    if (message.seqId == null) {
      return false;
    }

    return isWithinMessageDeletionWindow(message.createdAt);
  }

  static String deleteMessageUnavailableReason(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return 'This message was already deleted.';
    }

    if (message.seqId == null) {
      return 'Only sent messages can be deleted after the server assigns a sequence id.';
    }

    if (!isWithinMessageDeletionWindow(message.createdAt)) {
      return 'Messages can only be deleted within 1 hour of sending.';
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
  }

  Future<String?> getCurrentUserId() async {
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
    return resolved;
  }

  Future<UserPublicInfo> getUserPublicInfo(String userId) {
    return _workspace.getUserPublicInfo(userId);
  }

  Future<Map<String, String>> getUserNamesBatch(List<String> userIds) {
    return _workspace.getUserNamesBatch(userIds);
  }

  Future<Uint8List?> fetchUserAvatarBytes(String userId) {
    return _workspace.fetchUserAvatarBytes(userId);
  }

  Future<List<ChatMember>> enrichMembers(List<ChatMember> members) async {
    final result = <ChatMember>[];

    for (final member in members) {
      if (member.userId.trim().isEmpty) {
        result.add(member);
        continue;
      }

      final cachedUser = await _usersDao.getUserById(member.userId.trim());
      final isStale = await _usersDao.isProfileStale(
        member.userId.trim(),
        const Duration(minutes: 30),
      );

      if (cachedUser != null && !isStale) {
        final username = cachedUser.username ?? member.username;
        final display = cachedUser.displayName ?? member.displayName;
        final email = cachedUser.email ?? member.email;
        final bio = cachedUser.bio ?? member.bio;

        result.add(
          member.copyWith(
            username: username.isEmpty ? member.username : username,
            displayName: display.isEmpty ? member.displayName : display,
            email: email,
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

        await _usersDao.upsertUser(
          UserRow(
            id: member.userId.trim(),
            username: username,
            displayName: display,
            email: email,
            bio: bio,
            fetchedAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );

        result.add(
          member.copyWith(
            username: username.isEmpty ? member.username : username,
            displayName: display.isEmpty ? member.displayName : display,
            email: email,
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
              bio: cachedUser.bio ?? member.bio,
            ),
          );
        } else {
          result.add(member);
        }
      }
    }

    return result;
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

    for (final message in messages) {
      hydrated.add(
        await hydrateMessageWithAttachmentMetadata(
          message,
          resolveMissingMetadata: resolveMissingMetadata,
        ),
      );
    }

    return hydrated;
  }

  Future<ChatMessage> hydrateMessageWithAttachmentMetadata(
    ChatMessage message, {
    bool resolveMissingMetadata = true,
  }) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return message.copyWith(kind: ChatMessageKind.deleted, isDeleted: true);
    }

    final attachment = message.attachment;
    if (attachment == null) return message;

    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return message;

    String fileName = attachment.fileName.trim();
    String mimeType = attachment.mimeType.trim();
    int sizeBytes = attachment.sizeBytes;

    AssetCacheRow? cached;

    try {
      cached = await _assetCacheDao.getAssetCache(assetId);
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
    if ((fileName.isEmpty || fileName == assetId) && textFileName.isNotEmpty) {
      fileName = textFileName;
    }

    final missingMetadata =
        fileName.isEmpty || fileName == assetId || mimeType.isEmpty;

    if (resolveMissingMetadata && missingMetadata && message.seqId != null) {
      try {
        final info = await downloadConversationAsset(
          conversationId: message.conversationId,
          assetId: assetId,
          seqId: message.seqId,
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
      } catch (e) {
        debugPrint('HYDRATE CHAT ASSET METADATA ERROR: $e');
      }
    }

    if (fileName.isEmpty) {
      fileName = assetId;
    }

    final hydratedAttachment = attachment.copyWith(
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      uploadState: attachment.uploadState == ChatUploadState.uploading
          ? ChatUploadState.uploading
          : ChatUploadState.uploaded,
      uploadProgress: attachment.uploadState == ChatUploadState.uploading
          ? attachment.uploadProgress
          : 1,
    );

    final kind = message.kind == ChatMessageKind.voice ||
            _metadataLooksAudio(mimeType, fileName)
        ? ChatMessageKind.voice
        : parseChatMessageKind(null, attachment: hydratedAttachment);

    return message.copyWith(
      attachment: hydratedAttachment,
      kind: kind,
    );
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
  }) async {
    if (conversationId.trim().isEmpty) {
      throw ChatServiceException('Conversation id is missing.');
    }

    if (bytes.isEmpty) {
      throw ChatServiceException('The file is empty.');
    }

    final mime =
        mimeType.trim().isEmpty ? 'application/octet-stream' : mimeType.trim();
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
                'size_bytes': bytes.length,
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
        throw ChatServiceException('The server did not return an upload URL.');
      }

      await _workspace.putPresignedBytes(
        uploadUrl: uploadUrl,
        mimeType: mime,
        bytes: bytes,
      );

      await _cacheAssetMetadata(
        assetId: assetId,
        fileName: name,
        mimeType: mime,
        sizeBytes: bytes.length,
      );

      return ChatAttachment(
        assetId: assetId,
        fileName: name,
        mimeType: mime,
        sizeBytes: bytes.length,
        uploadProgress: 1,
        uploadState: ChatUploadState.uploaded,
      );
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message);
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CHAT UPLOAD ERROR: $e');
      throw ChatServiceException('Could not upload the file.');
    }
  }

  Future<WorkspaceAssetDownload> downloadConversationAsset({
    required String conversationId,
    required String assetId,
    int? seqId,
  }) async {
    if (conversationId.trim().isEmpty || assetId.trim().isEmpty) {
      throw ChatServiceException('Asset download information is missing.');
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
                'seq_id': ?seqId,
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

      final url = (decoded['download_url'] ??
              decoded['downloadUrl'] ??
              nestedMap['download_url'] ??
              nestedMap['downloadUrl'] ??
              '')
          .toString()
          .trim();

      if (url.isEmpty) {
        throw ChatServiceException('The server did not return a download URL.');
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
      );

      await _cacheAssetMetadata(
        assetId: info.assetId.isNotEmpty ? info.assetId : assetId.trim(),
        fileName: info.fileName,
        mimeType: info.fileType,
        sizeBytes: info.sizeBytes,
      );

      return info;
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message);
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CHAT DOWNLOAD ERROR: $e');
      throw ChatServiceException('Could not download the file.');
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

  // ============================================================
  // USER SEARCH
  // POST /api/v1/users/search  { query, page, page_size }
  // ============================================================

  Future<List<ChatUserSummary>> searchUsers(
    String query, {
    int page = 1,
    int pageSize = 20,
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

      return raw
          .whereType<Map>()
          .map((e) => ChatUserSummary.fromJson(Map<String, dynamic>.from(e)))
          .where((u) => u.id.isNotEmpty)
          .toList();
    } on ChatServiceException {
      rethrow;
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message);
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('SEARCH USERS ERROR: $e');
      throw ChatServiceException('Could not search users.');
    }
  }

  // ============================================================
  // CREATE CONVERSATION
  // POST /api/v1/conversations
  // ============================================================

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

    Map<String, dynamic> buildBody({
      required String typeKey,
      required String typeValue,
      required bool includeTitle,
    }) {
      return {
        typeKey: typeValue,
        if (includeTitle && trimmedTitle.isNotEmpty) 'title': trimmedTitle,
        if (isGroup && trimmedDescription.isNotEmpty)
          'description': trimmedDescription,
        'members_ids': ids,
      };
    }

    final bodies = <Map<String, dynamic>>[
      buildBody(
        typeKey: 'conversation_type',
        typeValue: chatTypeToApi(type),
        includeTitle: isGroup,
      ),
      buildBody(
        typeKey: 'conversationType',
        typeValue: isGroup ? 'group' : 'direct',
        includeTitle: isGroup,
      ),
      if (!isGroup && trimmedTitle.isNotEmpty)
        buildBody(
          typeKey: 'conversation_type',
          typeValue: chatTypeToApi(type),
          includeTitle: true,
        ),
    ];

    try {
      http.Response? last;

      for (final body in bodies) {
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
        last = response;

        final id = _conversationIdFromResponse(response);
        if (id.isNotEmpty) return id;

        final retryable = response.statusCode == 400 ||
            response.statusCode == 409 ||
            response.statusCode == 422;
        if (retryable && body != bodies.last) {
          continue;
        }
        break;
      }

      _ensureSuccess(last!);
      throw ChatServiceException('Could not create the conversation.');
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CREATE CONVERSATION ERROR: $e');
      throw ChatServiceException('Could not create the conversation.');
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

    return conversations.map((conversation) {
      final row = latestMessages[conversation.id];
      if (row == null) return conversation;

      final preview = ChatMessage.fromRow(row, currentUserId: '').previewText;
      final timestamp = DateTime.tryParse(row.updatedAt) ??
          DateTime.tryParse(row.createdAt) ??
          conversation.timestamp;

      return conversation.copyWith(lastMessage: preview, timestamp: timestamp);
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

      for (final row in rows) {
        final memberRows = await _membersDao.getMembers(row.id);
        final names = <String, String>{};

        for (final m in memberRows) {
          final cachedUser = await _usersDao.getUserById(m.userId);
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

      final conversations = <ChatConversation>[];

      for (final item in raw) {
        if (item is! Map) continue;

        try {
          final conversation = ChatConversation.fromJson(
            Map<String, dynamic>.from(item),
          );

          if (conversation.id.isNotEmpty) {
            conversations.add(conversation);
            await _conversationsDao.upsertConversation(conversation.toRow());

            for (final member in conversation.members) {
              await _membersDao.upsertMember(member.toRow(conversation.id));
            }
          }
        } catch (e) {
          debugPrint('SKIP CONVERSATION PARSE ERROR: $e');
        }
      }

      // The server list is the authoritative membership set — GET
      // /conversations returns ALL conversations of the user with NO
      // pagination (contract §3) — so a local conversation absent from a
      // successful response was deleted (or we were removed) server-side.
      // Prune it so it does not linger as a ghost with stale unread state.
      // Only runs on a well-formed non-empty response: an empty list is
      // deliberately NOT treated as "delete everything locally" — that
      // would cascade-delete cached history on any malformed-but-2xx body.
      final serverIds = conversations
          .map((c) => c.id)
          .where((id) => id.isNotEmpty)
          .toSet();

      if (serverIds.isNotEmpty) {
        final localRows = await _conversationsDao.getAllConversations();
        for (final row in localRows) {
          if (!serverIds.contains(row.id)) {
            debugPrint(
              'CHAT_DIAG: pruning local conversation absent from the '
              'server list conv=${row.id}',
            );
            await _conversationsDao.deleteConversation(row.id);
          }
        }
      }

      return conversations;
    } on ChatServiceException {
      rethrow;
    } catch (e) {
      debugPrint('GET CONVERSATIONS ERROR (falling back to cache): $e');

      final cached = await getCachedConversations();
      if (cached.isNotEmpty) return cached;

      throw ChatServiceException('Could not load conversations.');
    }
  }

  Future<ChatData> fetchChats() async {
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

  Future<ChatConversation> getConversation(String id) async {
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
      await _conversationsDao.upsertConversation(conversation.toRow());

      for (final member in conversation.members) {
        await _membersDao.upsertMember(member.toRow(conversation.id));
      }

      final currentUserId = await getCurrentUserId() ?? '';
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

      throw ChatServiceException('Could not load the conversation.');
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
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE CONVERSATION ERROR: $e');
      throw ChatServiceException('Could not update the conversation.');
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
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE CONVERSATION ERROR: $e');
      throw ChatServiceException('Could not delete the conversation.');
    }

    // Mirror the server state locally only after it confirmed the delete.
    // The previous `finally` wipe destroyed the local history even when the
    // REST call failed — e.g. a direct-chat member always gets 403 (only
    // admin/owner may delete, contract §3). ConversationsDao cascades
    // members + messages.
    await _conversationsDao.deleteConversation(id);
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
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('ADD CONVERSATION USERS ERROR: $e');
      throw ChatServiceException('Could not add members.');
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
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('REMOVE CONVERSATION USERS ERROR: $e');
      throw ChatServiceException('Could not remove members.');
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
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE CONVERSATION MEMBER ROLE ERROR: $e');
      throw ChatServiceException('Could not change the role.');
    }
  }

  // ============================================================
  // WEBSOCKET
  // ============================================================

  Future<void> connect() async {
    if (isConnected) return;

    final token = await _tokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      throw ChatServiceException(
        'Authentication token was not found. Please login again.',
      );
    }

    try {
      debugPrint('CHAT_DIAG: CONNECT START');
      debugPrint('CHAT_DIAG: AUTH TOKEN AVAILABLE = ${token.isNotEmpty}');
      debugPrint('CHAT_DIAG: WS URL = $wsUrl');

      _socket = await WebSocket.connect(
        wsUrl,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      debugPrint('CHAT_DIAG: WS CONNECTED');
    } on SocketException {
      throw ChatServiceException(
        'Could not connect to the chat server (ws://10.0.2.2:8081/ws).',
      );
    } on TimeoutException {
      throw ChatServiceException('Chat connection timed out.');
    } catch (e, stack) {
      debugPrint('CHAT WS CONNECT ERROR: $e');
      debugPrint('CHAT_DIAG: ORIGINAL EXCEPTION = $e');
      debugPrint('CHAT_DIAG: ORIGINAL STACK TRACE = $stack');

      final errStr = e.toString();

      if (errStr.contains('401') || errStr.contains('UNAUTHENTICATED')) {
        // Single-flight refresh: the backend rotates (single-use) refresh
        // tokens, so this must never race a REST-triggered refresh — the
        // loser's failure clears the stored tokens (forced logout).
        if (await _refreshAccessTokenOnce()) {
          await connect();
          return;
        }
      }

      throw ChatServiceException('Could not open the chat connection.');
    }

    _socketSub = _socket!.listen(
      _onSocketData,
      onError: (error) {
        debugPrint('CHAT WS ERROR: $error');
        _scheduleReconnect();
      },
      onDone: () {
        debugPrint(
          'CHAT WS CLOSED: ${_socket?.closeCode} ${_socket?.closeReason}',
        );
        _scheduleReconnect();
      },
      cancelOnError: false,
    );

    _flushPendingAcks();

    // Contract §14.6: on (re)connect — after the ack backlog flush — send
    // everything still PENDING via SEND_BATCH with the original local_ids.
    // Runs in the background so callers of connect() are not delayed.
    unawaited(_flushPendingOutbox());
  }

  /// Bounded exponential backoff for an unplanned socket loss: 2s, 4s, 8s,
  /// 16s, then 30s. Cancelled by disconnect()/dispose() so an intentional
  /// close never resurrects the socket.
  void _scheduleReconnect() {
    if (_disposed) return;

    _reconnectTimer?.cancel();
    _reconnectAttempts++;

    final backoffSeconds =
        math.min(30, math.pow(2, _reconnectAttempts).toInt());

    debugPrint(
      'CHAT_DIAG: RECONNECT scheduled in ${backoffSeconds}s '
      '(attempt=$_reconnectAttempts)',
    );

    _reconnectTimer = Timer(Duration(seconds: backoffSeconds), () {
      unawaited(_reconnect());
    });
  }

  Future<void> _reconnect() async {
    if (_disposed) return;

    try {
      await connect();
      _reconnectAttempts = 0;
    } catch (e) {
      debugPrint('CHAT_DIAG: RECONNECT failed: $e');
      _scheduleReconnect();
    }
  }

  /// Reconnect outbox (contract §6.1 / §14.5–14.6): rows still PENDING are
  /// unconfirmed sends. Re-sending them with the SAME local_ids is safe —
  /// the backend dedupes on message_processed:<local_id> for 24h and
  /// returns the same seq_id. Per-item SEND_ACKs then advance each row to
  /// SENT/FAILED.
  ///
  /// FAILED rows are deliberately NOT re-sent: the server explicitly
  /// rejected them (INVALID_MESSAGE / INVALID_CONVERSATION / UNAUTHORIZED /
  /// STORAGE_FAILED / ENCRYPTION_FAILED); only the indeterminate
  /// INTERNAL_ERROR case needs the post-failure repair sync.
  static const int _sendBatchChunkSize = 50;

  Future<void> _flushPendingOutbox() async {
    if (!isConnected) return;

    final List<MessageRow> pending;
    try {
      pending = await _messagesDao.getAllPendingMessages();
    } catch (e) {
      debugPrint('CHAT_DIAG: outbox read error: $e');
      return;
    }

    if (pending.isEmpty) return;

    debugPrint(
      'CHAT_DIAG: flushing outbox — ${pending.length} pending message(s) '
      'in chunks of $_sendBatchChunkSize',
    );

    for (var i = 0; i < pending.length; i += _sendBatchChunkSize) {
      final chunk = pending.skip(i).take(_sendBatchChunkSize).toList();

      try {
        await sendBatch([
          for (final row in chunk)
            {
              'local_id': row.localId,
              'conversation_id': row.conversationId,
              'text': row.text ?? '',
              if (row.assetId != null && row.assetId!.trim().isNotEmpty)
                'asset_id': row.assetId!.trim(),
              if (row.replyToSeqId != null)
                'replied_to_seq_id': row.replyToSeqId,
            }
        ]);
      } catch (e) {
        // Rows stay PENDING; the next successful connect flushes them again.
        debugPrint(
          'CHAT_DIAG: outbox chunk send failed (rows stay PENDING for the '
          'next flush): $e',
        );
        return;
      }
    }

    // Re-sync the affected conversations so rows the server already holds
    // (ambiguous sends whose per-item SEND_ACK was lost) are reconciled by
    // BATCH_PUSH. Sequential: syncConversation is guarded by a single
    // _isSyncing flag.
    final conversationIds = pending
        .map((row) => row.conversationId)
        .where((id) => id.trim().isNotEmpty)
        .toSet();

    for (final conversationId in conversationIds) {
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
  /// itself is guarded (_isSyncing + 12s page timeout + page cap), so this
  /// can never loop. If BATCH_PUSH returns the message, the FAILED row is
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

      if (type == 'MESSAGE_DELIVERED' || type == 'MESSAGE_READ') {
        final payload = _wsPayload(frame);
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
          _deliveredWatermarks[convId] = math.max(
            _deliveredWatermarks[convId] ?? 0,
            seqId,
          );
          if (type == 'MESSAGE_READ') {
            _readWatermarks[convId] = math.max(
              _readWatermarks[convId] ?? 0,
              seqId,
            );
          }
        }
      }

      unawaited(_handleIncomingFrame(frame, type));

      if (_isSyncReply(type, frame)) {
        final pending = _pendingSync;
        if (pending != null && !pending.isCompleted) {
          pending.complete(frame);
        }
      }

      if (!_frames.isClosed) {
        _frames.add(frame);
      }
    } catch (e) {
      debugPrint('CHAT WS PARSE ERROR: $e');
    }
  }

  Future<void> _handleIncomingFrame(
    Map<String, dynamic> frame,
    String type,
  ) async {
    try {
      final currentUserId = await getCurrentUserId() ?? '';
      final payload = _wsPayload(frame);

      if (type == 'SEND_ACK') {
        final localId = (frame['local_id'] ??
                frame['localId'] ??
                payload['local_id'] ??
                '')
            .toString();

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
                convId != null ? _deliveredWatermarks[convId] : null,
            readWatermark: convId != null ? _readWatermarks[convId] : null,
          );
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

        if (msg.localId.isNotEmpty) {
          if (msg.isMe) {
            await _messagesDao.upsertOwnSyncedMessage(
              msg.toRow(),
              deliveredWatermark: _deliveredWatermarks[msg.conversationId],
              readWatermark: _readWatermarks[msg.conversationId],
            );
          } else {
            await _messagesDao.upsertIncomingMessage(
              msg.copyWith(status: ChatMessageStatus.delivered).toRow(),
            );
            _setUnreadIndicator(true);
          }
        }

        final pushSeqId = msg.seqId;
        if (!msg.isMe && pushSeqId != null && msg.conversationId.isNotEmpty) {
          ackDelivery(conversationId: msg.conversationId, seqId: pushSeqId);
        }
      } else if (type == 'MESSAGE_DELIVERED') {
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

        if (convId.isNotEmpty && seqId != null && currentUserId.isNotEmpty) {
          _deliveredWatermarks[convId] = math.max(
            _deliveredWatermarks[convId] ?? 0,
            seqId,
          );

          final rows = await _messagesDao.markMessagesDelivered(
            convId,
            seqId,
            currentUserId,
          );

          debugPrint(
            'CHAT_DIAG: READ_PATH MESSAGE_DELIVERED applied conversationId=$convId '
            'seqId=$seqId currentUserId=$currentUserId rows_affected=$rows',
          );
        }
      } else if (type == 'MESSAGE_READ') {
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

        if (convId.isNotEmpty && seqId != null && currentUserId.isNotEmpty) {
          _readWatermarks[convId] = math.max(
            _readWatermarks[convId] ?? 0,
            seqId,
          );

          final rows = await _messagesDao.markMessagesRead(
            convId,
            seqId,
            currentUserId,
          );

          debugPrint(
            'CHAT_DIAG: READ_PATH MESSAGE_READ applied conversationId=$convId '
            'seqId=$seqId currentUserId=$currentUserId rows_affected=$rows',
          );
        }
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
          await _messagesDao.deleteMessagesBySeqIds(convId, [seqId]);

          // Per spec 4.5.4, DELETE_ACK clears the backend's pending
          // tombstone state. It must be sent for every MESSAGE_DELETED,
          // regardless of which screen is currently open.
          ackDelete(conversationId: convId, seqId: seqId);
          await refreshUnreadIndicator(conversationIds: [convId]);
        }
      } else if (type == 'CONVERSATION_UPDATED') {
        await _handleConversationUpdated(frame, payload);
      } else if (type == 'CONVERSATION_DELETED') {
        await _handleConversationDeleted(frame, payload);
      }
    } catch (e) {
      debugPrint('PERSIST INCOMING FRAME ERROR: $e');
    }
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

    for (final member in conversation.members) {
      await _membersDao.upsertMember(member.toRow(convId));
    }

    // Full-roster replacement: drop local member rows the server no longer
    // reports. upsertMember preserves last_read_seq_id / last_synced_seq_id
    // for the members that stay.
    if (conversation.members.isNotEmpty) {
      final rosterIds = conversation.members
          .map((m) => m.userId.trim())
          .where((id) => id.isNotEmpty)
          .toSet();

      final localMembers = await _membersDao.getMembers(convId);
      for (final local in localMembers) {
        if (!rosterIds.contains(local.userId.trim())) {
          await _membersDao.removeMember(convId, local.userId);
        }
      }
    }

    debugPrint(
      'CHAT_DIAG: CONVERSATION_UPDATED applied conv=$convId '
      'members=${conversation.members.length}',
    );

    ackConversationUpdate(convId);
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
      throw ChatServiceException('Chat is not connected.');
    }

    final encoded = jsonEncode(frame);

    debugPrint('CHAT WS OUT: $encoded');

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
  }) async {
    final senderId = await getCurrentUserId() ?? '';
    final safeText = text;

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
      status: 'PENDING',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );

    try {
      await _messagesDao.insertPendingMessage(pendingRow);
      debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT SUCCESS');
    } catch (e) {
      debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT FAILED');
      debugPrint('CHAT_DIAG: SQLITE ERROR TYPE = ${e.runtimeType}');
      debugPrint('CHAT_DIAG: SQLITE ERROR MESSAGE = $e');
      rethrow;
    }

    try {
      await connect();

      final frame = <String, dynamic>{
        'type': frameTypeSendMessage,
        'local_id': localId,
        'conversation_id': conversationId,
        'text': safeText,
      };

      if (assetId != null && assetId.trim().isNotEmpty) {
        frame['asset_id'] = assetId.trim();
      }

      if (repliedToSeqId != null) {
        frame['replied_to_seq_id'] = repliedToSeqId;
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
      rethrow;
    }
  }

  Future<void> sendBatch(List<Map<String, dynamic>> messages) async {
    await connect();

    sendFrame({
      'type': 'SEND_BATCH',
      'messages': messages,
    });
  }

  Future<List<ChatMessage>> loadCachedMessages(String conversationId) async {
    final currentUserId = await getCurrentUserId() ?? '';
    final rows = await _messagesDao.getMessagesForConversation(conversationId);

    if (rows.isEmpty) return const [];

    final senderIds = rows
        .map((r) => r.senderId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final names = <String, String>{};

    for (final id in senderIds) {
      final cached = await _usersDao.getUserById(id);
      if (cached != null) {
        final display = (cached.displayName ?? '').trim();
        final username = (cached.username ?? '').trim();
        names[id] = display.isNotEmpty ? display : username;
      }
    }

    final messages = rows.map((r) {
      return ChatMessage.fromRow(
        r,
        currentUserId: currentUserId,
        names: names,
      );
    }).toList();

    return hydrateMessagesWithAttachmentMetadata(messages);
  }

  Future<List<ChatMessage>> fetchConversationMessages(
    ChatConversation chat,
  ) async {
    return syncConversation(chat.id, lastSeqId: 0);
  }

  Future<List<ChatMessage>> syncConversation(
    String conversationId, {
    int lastSeqId = 0,
  }) async {
    try {
      await connect();
    } catch (e) {
      debugPrint('CHAT_DIAG: syncConversation connect failed: $e');
    }

    final currentUserId = await getCurrentUserId() ?? '';

    if (currentUserId.isEmpty) {
      debugPrint(
        'CHAT_DIAG: READ_PATH SYNC_CONVERSATION aborted — currentUserId is '
        'empty, cannot classify senders or resolve the sync cursor safely '
        '(conversationId=$conversationId)',
      );
      return loadCachedMessages(conversationId);
    }

    var cursor = lastSeqId;

    if (cursor == 0) {
      cursor = await _membersDao.getLastSyncedSeqId(
        conversationId,
        currentUserId,
      );
    }

    if (_isSyncing) {
      debugPrint('CHAT SYNC SKIPPED: already syncing.');
      // A sync is already in flight; returning an empty list would make
      // callers render an empty conversation. Return the current cache —
      // the running sync refreshes the DB behind it.
      return _withSenderNames(await loadCachedMessages(conversationId));
    }

    _isSyncing = true;

    try {
      debugPrint(
        'CHAT_DIAG: SYNC START conversationId=$conversationId cursor=$cursor',
      );

      _activeSyncCount++;
      debugPrint('CHAT_DIAG: ACTIVE SYNC COUNT = $_activeSyncCount');

      if (_activeSyncCount > 1) {
        debugPrint('CHAT_DIAG: WARNING overlapping sync detected');
      }

      final collected = <ChatMessage>[];
      var hasMore = true;
      var pages = 0;
      var pageRetries = 0;

      while (hasMore && pages < 20) {
        pages++;
        _pendingSync = Completer<Map<String, dynamic>>();

        debugPrint('CHAT_DIAG: PENDING SYNC CREATED');

        sendFrame({
          'type': 'SYNC_CONVERSATION',
          'conversation_id': conversationId,
          'last_seq_id': cursor,
        });

        Map<String, dynamic> batch;

        try {
          batch = await _pendingSync!.future.timeout(
            const Duration(seconds: 12),
          );
          pageRetries = 0;
        } on TimeoutException {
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
        } finally {
          _pendingSync = null;
        }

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

        for (final item in list.whereType<Map>()) {
          final incoming = messageFromWs(
            Map<String, dynamic>.from(item),
            currentUserId: currentUserId,
          );

          pageItems.add(incoming);

          if (incoming.isMe) {
            await _messagesDao.upsertOwnSyncedMessage(
              incoming.toRow(),
              deliveredWatermark: _deliveredWatermarks[conversationId],
              readWatermark: _readWatermarks[conversationId],
            );
          } else {
            await _messagesDao.upsertIncomingMessage(
              incoming.copyWith(status: ChatMessageStatus.delivered).toRow(),
            );
          }
        }

        collected.addAll(pageItems);

        int? deliveredSeqId;
        for (final message in pageItems) {
          if (message.isMe || message.seqId == null) continue;
          if (deliveredSeqId == null || message.seqId! > deliveredSeqId) {
            deliveredSeqId = message.seqId;
          }
        }

        if (deliveredSeqId != null) {
          debugPrint(
            '[CHAT_DIAG] Acking delivery for synced messages: conv=$conversationId seq=$deliveredSeqId',
          );
          ackDelivery(conversationId: conversationId, seqId: deliveredSeqId);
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

        if (deletedIds.isNotEmpty) {
          await _messagesDao.deleteMessagesBySeqIds(
            conversationId,
            deletedIds,
          );
        }

        hasMore = payload['has_more'] == true ||
            payload['hasMore'] == true ||
            batch['has_more'] == true ||
            batch['hasMore'] == true;

        var maxSeq = cursor;

        for (final message in pageItems) {
          final seq = message.seqId;
          if (seq != null && seq > maxSeq) maxSeq = seq;
        }

        if (maxSeq > cursor) {
          await _membersDao.updateLastSyncedSeqId(
            conversationId,
            currentUserId,
            maxSeq,
          );
        }

        sendFrame({
          'type': 'SYNC_ACK',
          'conversation_id': conversationId,
          'updated_last_seq_id': maxSeq,
          'acked_deleted_seq_ids': deletedIds,
        });

        cursor = maxSeq;

        if (list.isEmpty) hasMore = false;
      }
    } catch (e) {
      debugPrint('SYNC CONVERSATION ERROR: $e');
    } finally {
      _activeSyncCount--;
      debugPrint('CHAT_DIAG: ACTIVE SYNC COUNT = $_activeSyncCount');

      if (_activeSyncCount < 0) {
        debugPrint('CHAT_DIAG: WARNING active sync count negative');
      }

      _isSyncing = false;
      await refreshUnreadIndicator(conversationIds: [conversationId]);
    }

    final allCached = await loadCachedMessages(conversationId);
    return _withSenderNames(allCached);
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
  }

  Future<Map<String, int>> getUnreadCounts(List<String> conversationIds) async {
    final currentUserId = await getCurrentUserId() ?? '';
    final ids = conversationIds.where((id) => id.isNotEmpty).toList();

    if (currentUserId.isEmpty || ids.isEmpty) return {};

    final lastReadSeqIds = <String, int>{};

    for (final id in ids) {
      final member = await _membersDao.getMember(id, currentUserId);
      lastReadSeqIds[id] = member?.lastReadSeqId ?? 0;
    }

    return _messagesDao.getUnreadCounts(lastReadSeqIds, currentUserId);
  }

  Future<void> refreshUnreadIndicator({List<String>? conversationIds}) async {
    try {
      var ids = conversationIds
          ?.map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toList();

      if (ids == null || ids.isEmpty) {
        final rows = await _conversationsDao.getAllConversations();
        ids = rows
            .map((row) => row.id.trim())
            .where((id) => id.isNotEmpty)
            .toList();
      }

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

  Future<void> deleteMessage({
    required String conversationId,
    required int seqId,
    DateTime? sentAt,
  }) async {
    if (conversationId.trim().isEmpty) {
      throw ChatServiceException('Conversation id is missing.');
    }

    if (seqId <= 0) {
      throw ChatServiceException(
        'Only sent messages can be deleted after the server assigns a sequence id.',
      );
    }

    if (sentAt != null && !isWithinMessageDeletionWindow(sentAt)) {
      throw ChatServiceException(
        'Messages can only be deleted within 1 hour of sending.',
      );
    }

    await connect();

    sendFrame({
      'type': 'DELETE_MESSAGE',
      'conversation_id': conversationId.trim(),
      'seq_id': seqId,
    });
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

  Future<void> disconnect() async {
    // Cancel any pending auto-reconnect first so a scheduled retry cannot
    // fire after an intentional close.
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;

    await _socketSub?.cancel();
    _socketSub = null;

    try {
      await _socket?.close();
    } catch (_) {}

    _socket = null;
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

    final refreshed = await _refreshAccessTokenOnce();
    if (!refreshed) {
      // Surface the original 401 to the caller's normal error handling.
      return response;
    }

    return run();
  }

  /// One shared refresh attempt for concurrent callers (single-flight).
  Future<bool> _refreshAccessTokenOnce() {
    final inFlight = _tokenRefreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _performTokenRefresh();
    _tokenRefreshInFlight = future;
    unawaited(future.whenComplete(() => _tokenRefreshInFlight = null));
    return future;
  }

  Future<bool> _performTokenRefresh() async {
    try {
      final authService = AuthService();
      try {
        // Saves the rotated pair itself on success; on failure it clears
        // the stored tokens (the user must re-login) — which is exactly
        // why this must never race a second refresh.
        await authService.refreshToken();
      } finally {
        authService.dispose();
      }
      debugPrint('CHAT_DIAG: access token refreshed');
      return true;
    } catch (e) {
      debugPrint('CHAT_DIAG: access token refresh failed: $e');
      return false;
    }
  }

  Future<Map<String, String>> _authHeaders() async {
    final accessToken = await _tokenStorage.getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      throw ChatServiceException(
        'Authentication token was not found. Please login again.',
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

    throw ChatServiceException('Invalid response received from the server.');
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
      throw ChatServiceException(_extractError(response));
    }
  }

  void _debugResponse(String operation, http.Response response) {
    debugPrint('$operation STATUS: ${response.statusCode}');
    debugPrint('$operation BODY: ${_printableBody(response)}');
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
    await disconnect();

    if (!_frames.isClosed) {
      await _frames.close();
    }

    _client.close();
    _workspace.dispose();
  }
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