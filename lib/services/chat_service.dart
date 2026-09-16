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
import '../local_storage/models/message_row.dart';
import '../local_storage/models/user_row.dart';
import '../models/chat_models.dart';
import '../models/workspace_model.dart';
import 'token_storage.dart';
import 'workspace_service.dart';
import 'auth_service.dart';


const String frameTypeSendMessage = 'SEND_MESSAGE';
// Alias to keep backward compatibility with PascalCase usage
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
  final StreamController<Map<String, dynamic>> _frames =
      StreamController<Map<String, dynamic>>.broadcast();

  Completer<Map<String, dynamic>>? _pendingSync;
  int _activeSyncCount = 0; // Diagnostic overlap counter
  bool _isSyncing = false; // Prevent overlapping sync calls
  String? _lastSentLocalId; // Last sent local ID for ACK matching diagnostics

  // Cumulative, so only the highest seqId per conversation needs to be
  // retained. Populated when an ACK_DELIVERY/ACK_READ cannot be sent
  // immediately (socket not connected at that instant), and flushed as
  // soon as the connection is re-established. Without this, a delivery/
  // read event that genuinely happened locally could be silently lost
  // forever if the socket was mid-reconnect at that moment — leaving the
  // sender stuck showing a single checkmark even though the recipient
  // has the message.
  final Map<String, int> _pendingDeliveryAcks = {};
  final Map<String, int> _pendingReadAcks = {};

  // Highest delivery and read sequence watermarks received from the server
  // per conversation for other members' receipts of OUR messages.
  // Used to reconcile the race where MESSAGE_DELIVERED or MESSAGE_READ
  // arrives before SEND_ACK confirms the local message's seq_id.
  static final Map<String, int> _deliveredWatermarks = {};
  static final Map<String, int> _readWatermarks = {};

  int? getDeliveredWatermark(String conversationId) =>
      _deliveredWatermarks[conversationId];
  int? getReadWatermark(String conversationId) =>
      _readWatermarks[conversationId];

  // DELETE_ACK is NOT cumulative the way ACK_DELIVERY/ACK_READ are: per
  // spec 4.5.4 the backend clears one pending tombstone per seq_id, so
  // collapsing this queue to the highest seq_id would silently drop the
  // others and leave those tombstones retransmitting forever. Hence a
  // Set of seq_ids per conversation instead of a single int.
  final Map<String, Set<int>> _pendingDeleteAcks = {};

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
        _assetCacheDao = assetCacheDao ?? AssetCacheDao();

  Stream<Map<String, dynamic>> get frames => _frames.stream;

  bool get isConnected =>
      _socket != null && _socket!.readyState == WebSocket.open;

  ConversationsDao get conversationsDao => _conversationsDao;
  ConversationMembersDao get membersDao => _membersDao;
  MessagesDao get messagesDao => _messagesDao;
  UsersDao get usersDao => _usersDao;
  AssetCacheDao get assetCacheDao => _assetCacheDao;

  /// Last identity successfully resolved from the access token. Used ONLY
  /// as a fallback while the token is momentarily unavailable — never as
  /// the primary source. See [getCurrentUserId].
  static String? _cachedUserId;

  /// Explicitly clears all cached identities and watermarks (e.g. on logout).
  static void clearAllCachedIdentities() {
    _cachedUserId = null;
    _deliveredWatermarks.clear();
    _readWatermarks.clear();
    debugPrint('CHAT_DIAG: Stored identities and watermarks cleared');
  }

  /// Resolves the current user id from the ACCESS TOKEN CURRENTLY IN
  /// STORAGE, which is by construction the same identity the backend
  /// authenticates this device's REST calls and WebSocket with.
  ///
  /// This must be re-derived on every call rather than pinned for the
  /// object's lifetime. A ChatService instance is created per screen and
  /// is not disposed on logout, so a previously cached id can outlive the
  /// session that produced it. When a different user then logs in on the
  /// same device, a pinned id makes this method report the PREVIOUS
  /// user's identity while the socket is authenticated as the new one.
  /// Every receipt update is filtered by `sender_id = currentUserId`
  /// (MessagesDao.markMessagesDelivered/markMessagesRead), so a mismatched
  /// id silently matches zero rows and MESSAGE_DELIVERED / MESSAGE_READ
  /// stop advancing the message status entirely — the message is stuck at
  /// SENT forever. It also inverts `isMe`, causing this device to treat
  /// its own messages as incoming (persisting them as DELIVERED and
  /// sending spurious ACK_DELIVERY/ACK_READ for them) while failing to
  /// ack the other party's real messages.
  ///
  /// The cache is still consulted, but only as a FALLBACK when the token
  /// cannot be read/decoded right now. That preserves the original
  /// protection against a transient token-refresh window briefly yielding
  /// null/empty, without letting a stale identity survive a user switch.
  Future<String?> getCurrentUserId() async {
    final resolved = await _workspace.getCurrentUserId();

    if (resolved == null || resolved.isEmpty) {
      // Check if user is genuinely logged out (no access token in storage)
      final token = await TokenStorage().getAccessToken();
      if (token == null || token.isEmpty) {
        if (_cachedUserId != null) {
          debugPrint('CHAT_DIAG: IDENTITY_CLEARED user is logged out');
          _cachedUserId = null;
        }
        return null;
      }

      // Token exists in storage but is momentarily unreadable (e.g. mid-refresh).
      // Fall back to the last known good identity rather than reporting "no user".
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

  /// GET /api/v1/users/{id} — with local SQLite cache check first.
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
        final headers = await _authHeaders();
        final response = await _client
            .get(
              Uri.parse('$baseUrl/api/v1/users/${member.userId.trim()}'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 15));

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
        final map = nested is Map
            ? Map<String, dynamic>.from(nested)
            : decoded;

        final username = (map['username'] ?? member.username).toString().trim();
        final display = (map['display_name'] ??
                map['displayName'] ??
                member.displayName)
            .toString()
            .trim();
        final email = (map['email'] ?? member.email).toString().trim();
        final bio = (map['bio'] ??
                map['about'] ??
                map['description'] ??
                member.bio)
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

    final mime = mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : mimeType.trim();
    final name = fileName.trim().isEmpty ? 'file' : fileName.trim();

    try {
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/conversations/upload'),
            headers: headers,
            body: jsonEncode({
              'conversation_id': conversationId.trim(),
              'owner_id': ownerId.trim(),
              'file_name': name,
              'mime_type': mime,
              'size_bytes': bytes.length,
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('CHAT UPLOAD URL', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final map = nested is Map
          ? Map<String, dynamic>.from(nested)
          : decoded;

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
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/conversations/download'),
            headers: headers,
            body: jsonEncode({
              'asset_id': assetId.trim(),
              'conversation_id': conversationId.trim(),
              'seq_id': ?seqId,
            }),
          )
          .timeout(const Duration(seconds: 15));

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

      return WorkspaceAssetDownload(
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
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/users/search'),
            headers: headers,
            body: jsonEncode({
              'query': q,
              'page': page,
              'page_size': pageSize,
            }),
          )
          .timeout(const Duration(seconds: 15));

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

    // Direct chats are identified by members, not a custom title.
    // Group chats send title/description. Direct omits them first.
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
      final headers = await _authHeaders();
      http.Response? last;

      for (final body in bodies) {
        final response = await _client
            .post(
              Uri.parse('$baseUrl/api/v1/conversations'),
              headers: headers,
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 15));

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
      final map = nested is Map
          ? Map<String, dynamic>.from(nested)
          : decoded;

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

  // ============================================================
  // GET CONVERSATIONS & LOCAL DB CACHE
  // GET /api/v1/conversations
  // ============================================================

  /// Merges each conversation's latest locally-cached message into its
  /// `lastMessage`/`timestamp` fields. The backend's GET /conversations
  /// response has no last-message field, so this is derived entirely from
  /// what has already been synced into the local `messages` table.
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
      if (rows.isEmpty) return const [];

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
      return await _withLastMessagePreviews(conversations);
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
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/conversations'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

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

  /// Used by ChatScreen's FutureBuilder.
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
    conversations = conversations
        .map((c) => c.copyWith(unreadCount: unreadCounts[c.id] ?? 0))
        .toList();

    return ChatData(conversations: conversations);
  }

  Future<List<ChatConversation>> fetchConversations() async {
    return (await fetchChats()).conversations;
  }

  // ============================================================
  // GET CONVERSATION
  // GET /api/v1/conversations/{id}
  // ============================================================

  Future<ChatConversation> getConversation(String id) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/conversations/$id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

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
      final names = ids.isEmpty
          ? const <String, String>{}
          : await getUserNamesBatch(ids);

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
            names[m.userId] =
                cachedUser.displayName ?? cachedUser.username ?? '';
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
      final headers = await _authHeaders();
      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/conversations/$id'),
            headers: headers,
            body: jsonEncode({
              'title': title.trim(),
              'description': description.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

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
      final headers = await _authHeaders();
      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/conversations/$id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE CONVERSATION', response);
      _ensureSuccess(response);
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE CONVERSATION ERROR: $e');
      throw ChatServiceException('Could not delete the conversation.');
    } finally {
      await _conversationsDao.deleteConversation(id);
    }
  }

  Future<void> addUsers({
    required String conversationId,
    required List<String> userIds,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/conversations/$conversationId/members'),
            headers: headers,
            body: jsonEncode({
              'user_ids': userIds
                  .map((id) => id.trim())
                  .where((id) => id.isNotEmpty)
                  .toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));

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
      final headers = await _authHeaders();
      final request = http.Request(
        'DELETE',
        Uri.parse('$baseUrl/api/v1/conversations/$conversationId/members'),
      );
      request.headers.addAll(headers);
      request.body = jsonEncode({
        'user_ids': userIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toList(),
      });

      final streamed = await _client.send(request).timeout(
            const Duration(seconds: 15),
          );
      final response = await http.Response.fromStream(streamed);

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
      final headers = await _authHeaders();
      final response = await _client
          .put(
            Uri.parse(
              '$baseUrl/api/v1/conversations/$conversationId/members/$memberId/role',
            ),
            headers: headers,
            body: jsonEncode({'role': role.backendValue}),
          )
          .timeout(const Duration(seconds: 15));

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
    }
    on SocketException {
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
        try {
          final authService = AuthService();
          final newTokens = await authService.refreshToken();
          await _tokenStorage.saveTokens(
            accessToken: newTokens.accessToken,
            refreshToken: newTokens.refreshToken,
          );
          // Retry connection with refreshed token
          await connect();
          return;
        } catch (refreshErr) {
          debugPrint('TOKEN REFRESH FAILED: $refreshErr');
        }
      }
      throw ChatServiceException('Could not open the chat connection.');
    }

    _socketSub = _socket!.listen(
      _onSocketData,
      onError: (error) {
        debugPrint('CHAT WS ERROR: $error');
      },
      onDone: () {
        debugPrint(
          'CHAT WS CLOSED: ${_socket?.closeCode} ${_socket?.closeReason}',
        );
      },
      cancelOnError: false,
    );

    _flushPendingAcks();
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
    _deliveredWatermarks[convId] = math.max(_deliveredWatermarks[convId] ?? 0, seqId);
    if (type == 'MESSAGE_READ') {
      _readWatermarks[convId] = math.max(_readWatermarks[convId] ?? 0, seqId);
    }
  }
}

_handleIncomingFrame(frame, type);

      if (_isSyncReply(type)) {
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

        // Diagnostic: confirm this ACK corresponds to the most recently
        // sent message, useful when triaging out-of-order or duplicate
        // ACK reports from the gateway.
        if (_lastSentLocalId != null && _lastSentLocalId != localId) {
          debugPrint(
            '[CHAT_DIAG] SEND_ACK local_id=$localId does not match last '
            'sent local_id=$_lastSentLocalId (out-of-order ack or a retry)',
          );
        }

        if (status.contains('FAILED')) {
          if (localId.isNotEmpty) {
            await _messagesDao.markMessageFailed(localId);
          }
        } else if (seqId != null && localId.isNotEmpty) {
          // F1 fix: look up the message's conversation so we can pass
          // any watermarks that arrived before this SEND_ACK. This lets
          // markMessageSent advance straight to DELIVERED or READ
          // instead of getting stuck at SENT.
          String? convId;
          final row = await _messagesDao.getMessageByLocalId(localId);
          if (row != null) {
            convId = row.conversationId;
          }
          await _messagesDao.markMessageSent(
            localId,
            seqId,
            deliveredWatermark: convId != null
                ? _deliveredWatermarks[convId]
                : null,
            readWatermark: convId != null
                ? _readWatermarks[convId]
                : null,
          );
        }
      } else if (type == 'PUSH_MESSAGE') {
        // Without a known identity, isMe cannot be computed: senderId ==
        // '' is false for every real message, so EVERY message — including
        // this device's own — would be misclassified as incoming, stored
        // as DELIVERED, and acked back to the server. Skipping is strictly
        // safer than writing wrong rows; the message is recovered by the
        // next SYNC_CONVERSATION once the identity is known again.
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
            // F2 fix: use upsertOwnSyncedMessage instead of
            // backfillSeqIdIfMissing so that an own message echoed by
            // the server that doesn't exist locally (e.g. sent from
            // another device or after cache clear) gets inserted
            // rather than silently dropped. Watermarks let it
            // immediately advance past SENT if receipts already arrived.
            await _messagesDao.upsertOwnSyncedMessage(
              msg.toRow(),
              deliveredWatermark: _deliveredWatermarks[msg.conversationId],
              readWatermark: _readWatermarks[msg.conversationId],
            );
          } else {
            // Per spec 4.4 an incoming message is persisted as
            // DELIVERED, not SENT. messageFromWs always defaults to
            // SENT (it can't know which side the row belongs to), so the
            // status is overridden here for the other party's messages.
            await _messagesDao.upsertIncomingMessage(
              msg.copyWith(status: ChatMessageStatus.delivered).toRow(),
            );
          }
        }
        // Per contract: ANY incoming push for another member's message
        // must be ack'd immediately, regardless of whether that
        // conversation's screen happens to be open right now. Centralizing
        // this here (instead of leaving it to ChatDetailScreen) ensures
        // delivery is acked even when the user is on the chat list or a
        // different conversation.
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
          // F1 fix: record the highest delivered watermark for this
          // conversation. If the local row's seq_id isn't set yet
          // (SEND_ACK hasn't arrived), markMessagesDelivered will match
          // 0 rows — but when SEND_ACK does arrive, markMessageSent
          // checks this watermark and immediately advances to DELIVERED.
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
          if (rows == 0) {
            debugPrint(
              'CHAT_DIAG: READ_PATH WARNING no local row matched for '
              'MESSAGE_DELIVERED — check that currentUserId equals the '
              'sender_id the backend stamped on this device\'s messages',
            );
          }
        } else {
          debugPrint(
            'CHAT_DIAG: READ_PATH MESSAGE_DELIVERED ignored conversationId=$convId '
            'seqId=$seqId currentUserIdEmpty=${currentUserId.isEmpty}',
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
          // F1 fix: record the highest read watermark — same principle
          // as delivered. If SEND_ACK hasn't arrived yet for a message,
          // this watermark lets markMessageSent advance it to READ.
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
          if (rows == 0) {
            debugPrint(
              'CHAT_DIAG: READ_PATH WARNING no local row matched for '
              'MESSAGE_READ — check that currentUserId equals the sender_id '
              'the backend stamped on this device\'s messages',
            );
          }
        } else {
          debugPrint(
            'CHAT_DIAG: READ_PATH MESSAGE_READ ignored conversationId=$convId '
            'seqId=$seqId currentUserIdEmpty=${currentUserId.isEmpty}',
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
          // Per spec 4.5.4, DELETE_ACK is what clears the backend's
          // pending-tombstone state, so it has to fire for every
          // MESSAGE_DELETED regardless of which screen (if any) is open.
          // Previously this only happened in ChatDetailScreen, meaning a
          // deletion arriving while the user was elsewhere in the app was
          // never acked and the tombstone would be retransmitted
          // indefinitely. Queued if the socket is momentarily down.
          ackDelete(conversationId: convId, seqId: seqId);
        }
      }
    } catch (e) {
      debugPrint('PERSIST INCOMING FRAME ERROR: $e');
    }
  }

  String _wsType(Map<String, dynamic> frame) {
    return (frame['type'] ??
            frame['event'] ??
            frame['message_type'] ??
            '')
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

  bool _isSyncReply(String type) {
    if (type == 'BATCH_PUSH' || type == 'ERROR') return true;
    if (type.contains('BATCH_PUSH')) return true;
    if (type.contains('ERROR')) return true;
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

    final safeText = text.trim().isEmpty && (assetId != null && assetId.trim().isNotEmpty)
        ? ' '
        : text;

    // Diagnostic: start of send
    debugPrint('CHAT_DIAG: SEND START');
    debugPrint('CHAT_DIAG: WS STATE = ${isConnected ? "CONNECTED" : "DISCONNECTED"}');
    debugPrint('CHAT_DIAG: conversationId = $conversationId');
    debugPrint('CHAT_DIAG: localId = $localId');
    debugPrint('CHAT_DIAG: textLength = ${text.length}');
    debugPrint('CHAT_DIAG: senderId = $senderId');
    debugPrint('CHAT_DIAG: LOCAL MESSAGE INSERT START');
    // Insert pending message into SQLite immediately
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

      // Build WebSocket frame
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

      // Store last sent id for ACK matching diagnostics
      _lastSentLocalId = localId;

      // Diagnostic before WS send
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
      await _messagesDao.markMessageFailed(localId);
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
    final rows =
        await _messagesDao.getMessagesForConversation(conversationId);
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

    return messages;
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
      // Fall through — loadCachedMessages below still returns whatever
      // was already cached locally, and callers already treat this
      // method as best-effort.
    }

    final currentUserId = await getCurrentUserId() ?? '';

    // Every persistence decision in this loop (isMe -> upsert vs
    // upsert-as-DELIVERED, and which messages get an ACK_DELIVERY) is
    // derived from currentUserId. With an empty identity, senderId == ''
    // is false for every real message, so the device would classify its
    // OWN messages as incoming: storing them as DELIVERED and sending the
    // server a delivery ack for messages it sent itself. The sync cursor
    // (getLastSyncedSeqId / updateLastSyncedSeqId) is also keyed by user
    // id and would be written against the wrong row. Bail out and return
    // whatever is already cached; the next sync with a known identity
    // recovers everything.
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
      cursor =
          await _membersDao.getLastSyncedSeqId(conversationId, currentUserId);
    }

    // Prevent overlapping sync calls
    if (_isSyncing) {
      debugPrint('CHAT SYNC SKIPPED: already syncing.');
      return [];
    }
    _isSyncing = true;
    try {
    // Diagnostic start of syncConversation
    debugPrint('CHAT_DIAG: SYNC START conversationId=$conversationId cursor=$cursor');
    _activeSyncCount++;
    debugPrint('CHAT_DIAG: ACTIVE SYNC COUNT = $_activeSyncCount');
    if (_activeSyncCount > 1) {
      debugPrint('CHAT_DIAG: WARNING overlapping sync detected');
    }

      final collected = <ChatMessage>[];
      var hasMore = true;
      var pages = 0;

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
        } on TimeoutException {
          debugPrint(
            'CHAT SYNC TIMEOUT conversation=$conversationId last_seq_id=$cursor',
          );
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
          final message = (batch['message'] ?? payload['message'] ?? 'Failed to synchronize conversation.').toString();
          debugPrint('CHAT SYNC ERROR (code=$code): $message');
          // Complete the pending sync with an error so callers can react.
          _pendingSync?.completeError(ChatServiceException('Sync error: $message (code=$code)'));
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
            // F2 fix: upsertOwnSyncedMessage inserts the message if it
            // doesn't exist locally (e.g. sent from another device),
            // and only backfills seq_id + advances status if it does.
            await _messagesDao.upsertOwnSyncedMessage(
              incoming.toRow(),
              deliveredWatermark: _deliveredWatermarks[conversationId],
              readWatermark: _readWatermarks[conversationId],
            );
          } else {
            // Same spec 4.4 rule as the live PUSH_MESSAGE path: the other
            // party's messages are persisted as DELIVERED, not SENT.
            await _messagesDao.upsertIncomingMessage(
              incoming.copyWith(status: ChatMessageStatus.delivered).toRow(),
            );
          }
        }

        collected.addAll(pageItems);

        // Messages arriving here came from a SYNC_CONVERSATION replay
        // (history catch-up), not a live PUSH_MESSAGE — that path is
        // handled separately in _handleIncomingFrame and never runs for
        // synced batches. Without this, any message received only via
        // sync (e.g. because this device wasn't connected at send time)
        // would never get a delivery ack, leaving the sender stuck on a
        // single checkmark forever even though the message is already
        // safely stored here. ACK_DELIVERY is cumulative, so only the
        // highest seq_id among the other party's messages in this batch
        // needs to be sent.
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
        // Decrement active sync counter and log
        _activeSyncCount--;
        debugPrint('CHAT_DIAG: ACTIVE SYNC COUNT = $_activeSyncCount');
        if (_activeSyncCount < 0) {
          debugPrint('CHAT_DIAG: WARNING active sync count negative');
        }
        _isSyncing = false;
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
    debugPrint('[CHAT_DIAG] ACK_READ sent: conv=$conversationId seq=$lastReadSeqId');
    sendFrame({
      'type': 'ACK_READ',
      'conversation_id': conversationId,
      'last_read_seq_id': lastReadSeqId,
    });
  }


   /// Persists locally that [conversationId] has been read up to [seqId] by
/// the current user. Purely local bookkeeping for the client-side unread
/// badge — independent of whether a read receipt is sent to the server.
/// Callers still gate the actual [ackRead] WS notification on the
/// read-receipts privacy setting; this method should NOT be gated, since
/// it only affects what *this device* shows itself.
Future<void> markConversationRead(String conversationId, int seqId) async {
  if (conversationId.trim().isEmpty) return;
  final currentUserId = await getCurrentUserId() ?? '';
  if (currentUserId.isEmpty) return;
  await _membersDao.updateLastReadSeqId(conversationId, currentUserId, seqId);
}

/// For each of [conversationIds], counts messages from other members with
/// seq_id greater than this user's locally recorded last_read_seq_id.
/// Source of truth: the existing MessagesDao.getUnreadCounts, driven by
/// the per-member last_read_seq_id already tracked in conversation_members.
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

  void deleteMessage({
    required String conversationId,
    required int seqId,
  }) {
    sendFrame({
      'type': 'DELETE_MESSAGE',
      'conversation_id': conversationId,
      'seq_id': seqId,
    });
  }

  /// Acks a tombstone received via MESSAGE_DELETED. Called centrally from
  /// [_handleIncomingFrame] for every deletion, so it must survive a
  /// momentarily-down socket: an unsent DELETE_ACK leaves the backend
  /// retransmitting that tombstone, so the seq_id is queued and flushed on
  /// reconnect instead of being dropped.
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
    await _socketSub?.cancel();
    _socketSub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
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