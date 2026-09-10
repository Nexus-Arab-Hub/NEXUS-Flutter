import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat_models.dart';
import '../models/workspace_model.dart';
import 'token_storage.dart';
import 'workspace_service.dart';

class ChatServiceException implements Exception {
  final String message;

  ChatServiceException(this.message);

  @override
  String toString() => message;
}

/// REST: /api/v1/conversations
/// WS:   ws://10.0.2.2:8081/ws  (messages, sync, receipts)
///
/// There is no REST list-messages endpoint. Search is local on loaded
/// messages. Presence is not in the API — do not invent it.
class ChatService {
  static const String baseUrl = WorkspaceService.baseUrl;
  static const String wsUrl = 'ws://10.0.2.2:8081/ws';

  final http.Client _client;
  final TokenStorage _tokenStorage = TokenStorage();
  final WorkspaceService _workspace;

  WebSocket? _socket;
  StreamSubscription? _socketSub;
  final StreamController<Map<String, dynamic>> _frames =
      StreamController<Map<String, dynamic>>.broadcast();

  Completer<Map<String, dynamic>>? _pendingSync;

  ChatService({
    http.Client? client,
    WorkspaceService? workspace,
  })  : _client = client ?? http.Client(),
        _workspace = workspace ?? WorkspaceService();

  Stream<Map<String, dynamic>> get frames => _frames.stream;

  bool get isConnected =>
      _socket != null && _socket!.readyState == WebSocket.open;

  Future<String?> getCurrentUserId() => _workspace.getCurrentUserId();

  Future<UserPublicInfo> getUserPublicInfo(String userId) {
    return _workspace.getUserPublicInfo(userId);
  }

  Future<Map<String, String>> getUserNamesBatch(List<String> userIds) {
    return _workspace.getUserNamesBatch(userIds);
  }

  Future<Uint8List?> fetchUserAvatarBytes(String userId) {
    return _workspace.fetchUserAvatarBytes(userId);
  }

  /// GET /api/v1/users/{id} — username, display_name, email, bio.
  Future<List<ChatMember>> enrichMembers(List<ChatMember> members) async {
    final result = <ChatMember>[];

    for (final member in members) {
      if (member.userId.trim().isEmpty) {
        result.add(member);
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
          result.add(member);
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
        result.add(member);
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
              if (seqId != null) 'seq_id': seqId,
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
  // GET CONVERSATIONS
  // GET /api/v1/conversations
  // ============================================================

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

      if (response.body.trim().isEmpty) return const [];

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (e) {
        debugPrint('GET CONVERSATIONS JSON ERROR: $e');
        throw ChatServiceException(
          'Could not load conversations (invalid response).',
        );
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

      if (raw is! List) return const [];

      final conversations = <ChatConversation>[];
      for (final item in raw) {
        if (item is! Map) continue;
        try {
          final conversation = ChatConversation.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (conversation.id.isNotEmpty) {
            conversations.add(conversation);
          }
        } catch (e) {
          debugPrint('SKIP CONVERSATION PARSE ERROR: $e');
        }
      }
      return conversations;
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('GET CONVERSATIONS ERROR: $e');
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
    } on ChatServiceException {
      rethrow;
    } on http.ClientException {
      throw ChatServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('GET CONVERSATION ERROR: $e');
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
      _socket = await WebSocket.connect(
        wsUrl,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
    } on SocketException {
      throw ChatServiceException(
        'Could not connect to the chat server (ws://10.0.2.2:8081/ws).',
      );
    } on TimeoutException {
      throw ChatServiceException('Chat connection timed out.');
    } catch (e) {
      debugPrint('CHAT WS CONNECT ERROR: $e');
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

      debugPrint(
        'CHAT WS IN: $type ${raw.length > 400 ? raw.substring(0, 400) : raw}',
      );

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
  }

  Future<void> sendTextMessage({
    required String localId,
    required String conversationId,
    required String text,
    String? assetId,
    int? repliedToSeqId,
  }) async {
    await connect();

    final senderId = await getCurrentUserId() ?? '';

    // Proto Message: sender_id, local_id, conversation_id, text,
    // optional asset_id / replied_to_seq_id. No created_at. No reply_to.
    final frame = <String, dynamic>{
      'type': 'SEND_MESSAGE',
      'local_id': localId,
      'conversation_id': conversationId,
      'text': text,
      if (senderId.isNotEmpty) 'sender_id': senderId,
    };

    if (assetId != null && assetId.trim().isNotEmpty) {
      frame['asset_id'] = assetId.trim();
    }
    if (repliedToSeqId != null) {
      frame['replied_to_seq_id'] = repliedToSeqId;
    }

    sendFrame(frame);
  }

  Future<void> sendBatch(List<Map<String, dynamic>> messages) async {
    await connect();
    sendFrame({
      'type': 'SEND_BATCH',
      'messages': messages,
    });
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
    await connect();

    final currentUserId = await getCurrentUserId() ?? '';
    final collected = <ChatMessage>[];
    var cursor = lastSeqId;
    var hasMore = true;
    var pages = 0;

    while (hasMore && pages < 20) {
      pages++;
      _pendingSync = Completer<Map<String, dynamic>>();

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
        // A brand-new direct chat has no history. Open it anyway.
        if (collected.isEmpty) return collected;
        throw ChatServiceException(
          'Timed out waiting for conversation messages.',
        );
      } finally {
        _pendingSync = null;
      }

      final type = _wsType(batch);
      final payload = _wsPayload(batch);

      if (type == 'ERROR' || type.contains('ERROR') || type.contains('FAIL')) {
        final message = (batch['message'] ??
                payload['message'] ??
                batch['code'] ??
                payload['code'] ??
                'Failed to synchronize conversation.')
            .toString();
        debugPrint('CHAT SYNC ERROR: $message');
        if (collected.isEmpty) return collected;
        throw ChatServiceException(message);
      }

      final rawMessages = payload['messages'] ??
          batch['messages'] ??
          payload['data'] ??
          batch['data'];
      final list = rawMessages is List ? rawMessages : const [];
      final pageItems = <ChatMessage>[];

      for (final item in list.whereType<Map>()) {
        pageItems.add(
          messageFromWs(
            Map<String, dynamic>.from(item),
            currentUserId: currentUserId,
          ),
        );
      }

      collected.addAll(pageItems);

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

      hasMore = payload['has_more'] == true ||
          payload['hasMore'] == true ||
          batch['has_more'] == true ||
          batch['hasMore'] == true;

      var maxSeq = cursor;
      for (final message in pageItems) {
        final seq = message.seqId;
        if (seq != null && seq > maxSeq) maxSeq = seq;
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

    collected.sort((a, b) {
      final as = a.seqId ?? 0;
      final bs = b.seqId ?? 0;
      if (as != bs) return as.compareTo(bs);
      return a.createdAt.compareTo(b.createdAt);
    });

    return _withSenderNames(collected);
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
    if (!isConnected) return;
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
    if (!isConnected) return;
    sendFrame({
      'type': 'ACK_READ',
      'conversation_id': conversationId,
      'last_read_seq_id': lastReadSeqId,
    });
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

  void ackDelete({
    required String conversationId,
    required int seqId,
  }) {
    if (!isConnected) return;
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

  bool _looksBinary(List<int> bytes) {
    final n = bytes.length < 64 ? bytes.length : 64;
    for (var i = 0; i < n; i++) {
      if (bytes[i] == 0) return true;
      if (bytes[i] > 0x7F) return true;
    }
    return false;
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
