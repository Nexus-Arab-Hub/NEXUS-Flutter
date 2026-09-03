import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/announcement_model.dart';
import '../models/workspace_model.dart';
import 'token_storage.dart';

class WorkspaceServiceException implements Exception {
  final String message;

  WorkspaceServiceException(this.message);

  @override
  String toString() => message;
}

class WorkspaceService {
  // Android Emulator -> Windows PC (same gateway as AvatarService)
  static const String baseUrl = 'http://10.0.2.2:8080';

  final http.Client _client;
  final TokenStorage _tokenStorage = TokenStorage();

  WorkspaceService({
    http.Client? client,
  }) : _client = client ?? http.Client();

  // ============================================================
  // LIST MY WORKSPACES
  // GET /api/v1/workspaces?page=1&page_size=20
  // ============================================================

  Future<WorkspaceData> loadWorkspaces({
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/workspaces?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST WORKSPACES', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);

      return WorkspaceData.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST WORKSPACES ERROR: $e');
      throw WorkspaceServiceException('Could not load workspaces.');
    }
  }

  // ============================================================
  // CREATE WORKSPACE
  // POST /api/v1/workspaces
  // Creator becomes ADMIN. Cover is an asset UUID, not a file path.
  // ============================================================

  Future<WorkspaceModel> createWorkspace({
    required String name,
    String description = '',
    String? coverImageId,
  }) async {
    try {
      final headers = await _authHeaders();

      final body = <String, dynamic>{
        'name': name,
        if (description.trim().isNotEmpty) 'description': description.trim(),
        if (coverImageId != null && coverImageId.trim().isNotEmpty)
          'cover_image_id': coverImageId.trim(),
      };

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/workspaces'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('CREATE WORKSPACE', response);
      _ensureSuccess(response);

      return _parseWorkspace(response).copyWith(
        myRole: WorkspaceRole.admin,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CREATE WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not create the workspace.');
    }
  }

  // ============================================================
  // JOIN BY INVITE CODE
  // POST /api/v1/workspaces/join   { "code": "K9X2P4WQ" }
  // Joiner becomes MEMBER.
  // ============================================================

  Future<WorkspaceModel> joinWorkspace(String code) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/workspaces/join'),
            headers: headers,
            body: jsonEncode({'code': code.trim().toUpperCase()}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('JOIN WORKSPACE', response);
      _ensureSuccess(response);

      return _parseWorkspace(response).copyWith(
        myRole: WorkspaceRole.member,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('JOIN WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not join the workspace.');
    }
  }

  // ============================================================
  // GET WORKSPACE BY ID
  // GET /api/v1/workspaces/{id}
  // ============================================================

  Future<WorkspaceModel> getWorkspace(String id) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/workspaces/$id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET WORKSPACE', response);
      _ensureSuccess(response);

      return _parseWorkspace(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('GET WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not load the workspace.');
    }
  }

  // ============================================================
  // GET MY ROLE
  // GET /api/v1/workspaces/{id}/role
  // ============================================================

  Future<WorkspaceRole> getMyRole(String id) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/workspaces/$id/role'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET MY ROLE', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      return parseWorkspaceRole(decoded['role']?.toString());
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('GET MY ROLE ERROR: $e');
      throw WorkspaceServiceException('Could not load your role.');
    }
  }

  // ============================================================
  // UPDATE WORKSPACE  (ADMIN)
  // PUT /api/v1/workspaces/{id}
  // ============================================================

  Future<void> updateWorkspace({
    required String id,
    String? name,
    String? description,
    String? coverImageId,
  }) async {
    try {
      final headers = await _authHeaders();

      final body = <String, dynamic>{
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (coverImageId != null && coverImageId.trim().isNotEmpty)
          'cover_image_id': coverImageId.trim(),
      };

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/workspaces/$id'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE WORKSPACE', response);
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not update the workspace.');
    }
  }

  // ============================================================
  // ARCHIVE / RESTORE  (ADMIN)
  // POST /api/v1/workspaces/{id}/archive
  // POST /api/v1/workspaces/{id}/restore
  // ============================================================

  Future<void> archiveWorkspace(String id) async {
    await _postEmpty('/api/v1/workspaces/$id/archive', 'ARCHIVE WORKSPACE');
  }

  Future<void> restoreWorkspace(String id) async {
    await _postEmpty('/api/v1/workspaces/$id/restore', 'RESTORE WORKSPACE');
  }

  // ============================================================
  // DELETE  (ADMIN)
  // DELETE /api/v1/workspaces/{id}
  // ============================================================

  Future<void> deleteWorkspace(String id) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/workspaces/$id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE WORKSPACE', response);
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not delete the workspace.');
    }
  }

  // ============================================================
  // LEAVE
  // POST /api/v1/workspaces/{id}/leave
  // ============================================================

  Future<void> leaveWorkspace(String id) async {
    await _postEmpty('/api/v1/workspaces/$id/leave', 'LEAVE WORKSPACE');
  }

  // ============================================================
  // ANNOUNCEMENTS
  // GET    /api/v1/workspaces/{id}/announcements
  // POST   /api/v1/workspaces/{id}/announcements   ADMIN/MOD
  // PUT    /api/v1/announcements/{id}              title/content
  // POST   /api/v1/announcements/{id}/pin          ADMIN/MOD
  // DELETE /api/v1/announcements/{id}              creator/ADMIN/MOD
  // Attachments are asset UUIDs — skipped until a generic upload exists.
  // ============================================================

  Future<AnnouncementListResponse> listAnnouncements(
    String workspaceId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/workspaces/$workspaceId/announcements'
              '?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST ANNOUNCEMENTS', response);
      _ensureSuccess(response);

      return AnnouncementListResponse.fromJson(_decodeMap(response));

    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST ANNOUNCEMENTS ERROR: $e');
      throw WorkspaceServiceException('Could not load announcements.');
    }
  }

  Future<AnnouncementModel> createAnnouncement({
    required String workspaceId,
    required String title,
    required String content,
    List<Map<String, dynamic>> materials = const [],
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/workspaces/$workspaceId/announcements'),
            headers: headers,
            body: jsonEncode({
              'title': title.trim(),
              'content': content.trim(),
              if (materials.isNotEmpty) 'materials': materials,
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('CREATE ANNOUNCEMENT', response);
      _ensureSuccess(response);

      return _parseAnnouncement(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CREATE ANNOUNCEMENT ERROR: $e');
      throw WorkspaceServiceException('Could not post the announcement.');
    }
  }

  Future<AnnouncementModel> updateAnnouncement({
    required String id,
    required String title,
    required String content,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/announcements/$id'),
            headers: headers,
            body: jsonEncode({
              'title': title.trim(),
              'content': content.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE ANNOUNCEMENT', response);
      _ensureSuccess(response);

      if (response.body.isEmpty) {
        return AnnouncementModel(
          id: id,
          workspaceId: '',
          title: title.trim(),
          content: content.trim(),
          createdBy: '',
        );
      }

      final decoded = _decodeMap(response);
      if (decoded.isEmpty) {
        return AnnouncementModel(
          id: id,
          workspaceId: '',
          title: title.trim(),
          content: content.trim(),
          createdBy: '',
        );
      }

      return _parseAnnouncement(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE ANNOUNCEMENT ERROR: $e');
      throw WorkspaceServiceException('Could not update the announcement.');
    }
  }

  Future<void> pinAnnouncement(String id) async {
    await _postEmpty('/api/v1/announcements/$id/pin', 'PIN ANNOUNCEMENT');
  }

  Future<void> unpinAnnouncement(String id) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/announcements/$id'),
            headers: headers,
            body: jsonEncode({'is_pinned': false}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UNPIN ANNOUNCEMENT', response);
      if (response.statusCode == 404 || response.statusCode == 405) {
        return;
      }
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UNPIN ANNOUNCEMENT ERROR: $e');
    }
  }

  Future<void> deleteAnnouncement(String id) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/announcements/$id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE ANNOUNCEMENT', response);
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE ANNOUNCEMENT ERROR: $e');
      throw WorkspaceServiceException('Could not delete the announcement.');
    }
  }

  Future<List<AnnouncementComment>> listAnnouncementComments(
    String announcementId,
  ) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/announcements/$announcementId/comments',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST ANNOUNCEMENT COMMENTS', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      dynamic raw = decoded['comments'] ?? decoded['data'];
      if (raw is Map) {
        raw = raw['comments'] ?? raw['data'];
      }
      final list = raw is List ? raw : const [];
      return list
          .whereType<Map>()
          .map(
            (e) => AnnouncementComment.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST ANNOUNCEMENT COMMENTS ERROR: $e');
      throw WorkspaceServiceException('Could not load comments.');
    }
  }

  Future<AnnouncementComment> addAnnouncementComment({
    required String announcementId,
    required String content,
    bool isPrivate = false,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse(
              '$baseUrl/api/v1/announcements/$announcementId/comments',
            ),
            headers: headers,
            body: jsonEncode({
              'content': content.trim(),
              'is_private': isPrivate,
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('ADD ANNOUNCEMENT COMMENT', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['comment'];
      if (nested is Map) {
        return AnnouncementComment.fromJson(Map<String, dynamic>.from(nested));
      }
      return AnnouncementComment.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('ADD ANNOUNCEMENT COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not post the comment.');
    }
  }

  Future<AnnouncementComment> updateAnnouncementComment({
    required String announcementId,
    required String commentId,
    required String content,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/comments/$commentId'),
            headers: headers,
            body: jsonEncode({'content': content.trim()}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE ANNOUNCEMENT COMMENT', response);
      if (response.statusCode == 404 || response.statusCode == 405) {
        return AnnouncementComment(
          id: commentId,
          announcementId: announcementId,
          userId: '',
          content: content.trim(),
        );
      }
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['comment'];
      if (nested is Map) {
        return AnnouncementComment.fromJson(Map<String, dynamic>.from(nested));
      }
      if (decoded.isEmpty) {
        return AnnouncementComment(
          id: commentId,
          announcementId: announcementId,
          userId: '',
          content: content.trim(),
        );
      }
      return AnnouncementComment.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE ANNOUNCEMENT COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not edit the comment.');
    }
  }

  Future<void> deleteAnnouncementComment({
    required String announcementId,
    required String commentId,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/comments/$commentId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE ANNOUNCEMENT COMMENT', response);
      if (response.statusCode == 404 || response.statusCode == 405) {
        return;
      }
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE ANNOUNCEMENT COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not delete the comment.');
    }
  }

  Future<String?> getUserDisplayName(String userId) async {
    if (userId.trim().isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/users/${userId.trim()}'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET USER $userId', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['user'];
      final map = nested is Map
          ? Map<String, dynamic>.from(nested)
          : decoded;

      final name = map['display_name'] ??
          map['displayName'] ??
          map['username'] ??
          map['name'] ??
          map['full_name'];
      if (name == null) return null;
      final text = name.toString().trim();
      return text.isEmpty ? null : text;
    } catch (e) {
      debugPrint('GET USER DISPLAY NAME ERROR: $e');
      return null;
    }
  }

  Future<String?> getCurrentUserId() async {
    try {
      final token = await _tokenStorage.getAccessToken();
      if (token == null || token.isEmpty) return null;

      final parts = token.split('.');
      if (parts.length < 2) return null;

      var payload = parts[1];
      final remainder = payload.length % 4;
      if (remainder > 0) {
        payload += '=' * (4 - remainder);
      }

      final decoded = jsonDecode(utf8.decode(base64Url.decode(payload)));
      if (decoded is! Map) return null;

      final id = decoded['user_id'] ??
          decoded['userId'] ??
          decoded['sub'] ??
          decoded['id'] ??
          decoded['uid'];
      if (id == null) return null;
      return id.toString();
    } catch (e) {
      debugPrint('GET CURRENT USER ID ERROR: $e');
      return null;
    }
  }

  AnnouncementModel _parseAnnouncement(http.Response response) {
    final decoded = _decodeMap(response);
    final nested = decoded['announcement'];
    if (nested is Map) {
      return AnnouncementModel.fromJson(Map<String, dynamic>.from(nested));
    }
    return AnnouncementModel.fromJson(decoded);
  }

  Future<UserPublicInfo> getUserPublicInfo(String userId) async {
    if (userId.trim().isEmpty) return const UserPublicInfo();

    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/users/${userId.trim()}'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET USER $userId', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['user'];
      final map = nested is Map
          ? Map<String, dynamic>.from(nested)
          : decoded;

      final name = map['display_name'] ??
          map['displayName'] ??
          map['username'] ??
          map['name'] ??
          map['full_name'];
      final email = map['email'];

      return UserPublicInfo(
        name: name == null || name.toString().trim().isEmpty
            ? null
            : name.toString().trim(),
        email: email == null || email.toString().trim().isEmpty
            ? null
            : email.toString().trim(),
      );
    } catch (e) {
      debugPrint('GET USER PUBLIC INFO ERROR: $e');
      return const UserPublicInfo();
    }
  }

  // ============================================================
  // MEMBERS
  // GET    /api/v1/workspaces/{id}/members                 any member
  // POST   /api/v1/workspaces/{id}/members                 ADMIN  { user_id, role }
  // PUT    /api/v1/workspaces/{id}/members/{uid}           ADMIN  { new_role }
  // DELETE /api/v1/workspaces/{id}/members/{uid}           ADMIN
  // POST   /api/v1/workspaces/{id}/leave                   any member
  // Flat PUT/DELETE /api/v1/members/{id} → 404 page not found. Do not retry.
  // ============================================================

  Future<MemberListResponse> listMembers(
    String workspaceId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/workspaces/$workspaceId/members'
              '?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST MEMBERS', response);
      _ensureSuccess(response);

      return MemberListResponse.fromJson(_decodeMap(response));
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST MEMBERS ERROR: $e');
      throw WorkspaceServiceException('Could not load members.');
    }
  }

  Future<String?> findUserIdByEmail(String email) async {
    final query = email.trim().toLowerCase();
    if (query.isEmpty || !query.contains('@')) return null;

    try {
      final headers = await _authHeaders();
      final uri = Uri.parse('$baseUrl/api/v1/users').replace(
        queryParameters: {'email': query},
      );

      final response = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));

      _debugResponse('FIND USER BY EMAIL', response);
      _ensureSuccess(response);

      return _extractUserIdByEmail(_decodeMap(response), query);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('FIND USER BY EMAIL ERROR: $e');
      throw WorkspaceServiceException('Could not find a user with that email.');
    }
  }

  String? _extractUserIdByEmail(Map<String, dynamic> decoded, String email) {
    String? idFrom(Map<dynamic, dynamic> map) {
      final rawEmail = (map['email'] ?? '').toString().trim().toLowerCase();
      if (rawEmail.isNotEmpty && rawEmail != email) return null;
      final id = map['id'] ?? map['user_id'] ?? map['userId'];
      if (id == null) return null;
      final text = id.toString().trim();
      return text.isEmpty ? null : text;
    }

    final nested = decoded['user'];
    if (nested is Map) {
      final id = idFrom(nested);
      if (id != null) return id;
    }

    final direct = idFrom(decoded);
    if (direct != null) return direct;

    dynamic list = decoded['users'] ?? decoded['data'] ?? decoded['items'];
    if (list is Map) {
      list = list['users'] ?? list['data'] ?? list['items'];
    }
    if (list is List) {
      for (final item in list.whereType<Map>()) {
        final id = idFrom(item);
        if (id != null) return id;
      }
    }
    return null;
  }

  Future<WorkspaceMember> addMember({
    required String workspaceId,
    required String userId,
    WorkspaceRole role = WorkspaceRole.member,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/workspaces/$workspaceId/members'),
            headers: headers,
            body: jsonEncode({
              'user_id': userId.trim(),
              'role': role.apiValue,
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('ADD MEMBER', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['member'];
      if (nested is Map) {
        return WorkspaceMember.fromJson(Map<String, dynamic>.from(nested));
      }
      return WorkspaceMember.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('ADD MEMBER ERROR: $e');
      throw WorkspaceServiceException('Could not add the member.');
    }
  }

  Future<WorkspaceMember> updateMemberRole({
    required String workspaceId,
    required String memberId,
    required String userId,
    required WorkspaceRole role,
  }) async {
    try {
      final headers = await _authHeaders();
      final pathId =
          userId.trim().isNotEmpty ? userId.trim() : memberId.trim();
      if (pathId.isEmpty) {
        throw WorkspaceServiceException('Member id is missing.');
      }

      // PUT /workspaces/{id}/members/{uid}
      // UpdateMemberRoleRequest JSON field is new_role, not role.
      // MEMBER = 0 is omitted on list. Do not send user_id / workspace_id.
      final body = jsonEncode({'new_role': role.apiValue});
      final uri = Uri.parse(
        '$baseUrl/api/v1/workspaces/$workspaceId/members/$pathId',
      );
      debugPrint('UPDATE MEMBER ROLE URL: $uri');
      debugPrint('UPDATE MEMBER ROLE REQUEST: $body');
      final response = await _client
          .put(uri, headers: headers, body: body)
          .timeout(const Duration(seconds: 15));
      _debugResponse('UPDATE MEMBER ROLE', response);
      _ensureSuccess(response);

      final verified = await _findMember(
        workspaceId: workspaceId,
        userId: userId,
        memberId: memberId,
      );
      if (verified != null && verified.role == role) {
        return verified;
      }
      debugPrint(
        'UPDATE MEMBER ROLE VERIFY: '
        'got ${verified?.role.apiValue ?? 'missing'} '
        'expected ${role.apiValue}',
      );
      throw WorkspaceServiceException(
        'The server did not save the new role.',
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE MEMBER ROLE ERROR: $e');
      throw WorkspaceServiceException('Could not change the role.');
    }
  }

  Future<WorkspaceMember?> _findMember({
    required String workspaceId,
    required String userId,
    required String memberId,
  }) async {
    try {
      final data = await listMembers(workspaceId, pageSize: 50);
      for (final member in data.members) {
        if (member.userId == userId ||
            member.id == memberId ||
            member.id == userId) {
          return member;
        }
      }
    } catch (e) {
      debugPrint('FIND MEMBER AFTER ROLE UPDATE ERROR: $e');
    }
    return null;
  }

  Future<void> removeMember({
    required String workspaceId,
    required String memberId,
    required String userId,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _memberMutate(
        method: 'DELETE',
        workspaceId: workspaceId,
        userId: userId,
        memberId: memberId,
        headers: headers,
        label: 'REMOVE MEMBER',
      );
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('REMOVE MEMBER ERROR: $e');
      throw WorkspaceServiceException('Could not remove the member.');
    }
  }

  /// Nested /workspaces/{id}/members/{id} exists, but the backend lookup
  /// key is unclear (membership id vs user_id). Try user_id first, then
  /// membership id. Flat /api/v1/members/{id} is 404 page not found.
  Future<http.Response> _memberMutate({
    required String method,
    required String workspaceId,
    required String userId,
    required String memberId,
    required Map<String, String> headers,
    required String label,
    String? body,
  }) async {
    final ids = <String>[
      if (userId.trim().isNotEmpty) userId.trim(),
      if (memberId.trim().isNotEmpty) memberId.trim(),
    ];
    final unique = <String>[];
    for (final id in ids) {
      if (!unique.contains(id)) unique.add(id);
    }
    if (unique.isEmpty) {
      throw WorkspaceServiceException('Member id is missing.');
    }

    http.Response? last;
    for (var i = 0; i < unique.length; i++) {
      final uri = Uri.parse(
        '$baseUrl/api/v1/workspaces/$workspaceId/members/${unique[i]}',
      );
      debugPrint('$label URL: $uri');
      final response = method == 'DELETE'
          ? await _client
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 15))
          : await _client
              .put(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 15));
      _debugResponse(label, response);
      last = response;
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      if (i < unique.length - 1 && _isMemberNotFound(response)) {
        continue;
      }
      return response;
    }
    return last!;
  }

  bool _isMemberNotFound(http.Response response) {
    if (response.statusCode != 404) return false;
    final body = response.body.toLowerCase();
    return body.contains('member not found') || body.contains('"error"');
  }

  // ============================================================
  // TASKS
  // GET    /api/v1/workspaces/{id}/tasks           list  { tasks, has_more }
  // GET    /api/v1/tasks/{id}                      details (incl. materials)
  // POST   /api/v1/workspaces/{id}/tasks           create (draft)
  // PUT    /api/v1/tasks/{id}                      update (does NOT deliver)
  // POST   /api/v1/tasks/{id}                      publish / deliver
  // DELETE /api/v1/tasks/{id}                      staff
  // POST   /api/v1/workspaces/{id}/assets/upload   presigned PUT
  // GET    /api/v1/workspaces/{id}/assets/{asset}  download URL
  // ============================================================

  Future<List<WorkspaceTask>> listTasks(
    String workspaceId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    return (await listTasksPage(
      workspaceId,
      page: page,
      pageSize: pageSize,
    ))
        .tasks;
  }

  Future<TaskListResponse> listTasksPage(
    String workspaceId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/workspaces/$workspaceId/tasks'
              '?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST TASKS', response);
      _ensureSuccess(response);

      return TaskListResponse.fromJson(_decodeMap(response));
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST TASKS ERROR: $e');
      throw WorkspaceServiceException('Could not load tasks.');
    }
  }

  Future<WorkspaceTask> getTask(String taskId) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET TASK', response);
      _ensureSuccess(response);

      return _parseTask(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('GET TASK ERROR: $e');
      throw WorkspaceServiceException('Could not load the task.');
    }
  }

  Future<WorkspaceTask> createTask({
    required String workspaceId,
    required String title,
    String description = '',
    DateTime? deadline,
    int points = 0,
    String visibility = 'PUBLIC',
    List<WorkspaceTaskMaterial> materials = const [],
  }) async {
    try {
      final headers = await _authHeaders();
      final vis = visibility.toUpperCase() == 'PRIVATE' ? 'PRIVATE' : 'PUBLIC';

      final body = <String, dynamic>{
        'title': title.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        if (deadline != null) 'deadline': deadline.toUtc().toIso8601String(),
        'points': points,
        'visibility': vis,
        if (materials.isNotEmpty)
          'materials': materials.map((m) => m.toJson()).toList(),
      };

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/workspaces/$workspaceId/tasks'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('CREATE TASK', response);
      _ensureSuccess(response);

      return _parseTask(
        response,
        fallback: WorkspaceTask(
          id: '',
          workspaceId: workspaceId,
          title: title.trim(),
          description: description.trim(),
          createdBy: '',
          deadline: deadline,
          points: points,
          visibility: vis,
          isDelivered: false,
        ),
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('CREATE TASK ERROR: $e');
      throw WorkspaceServiceException('Could not create the task.');
    }
  }

  /// PUT /api/v1/tasks/{id}
  /// Updates title / description / deadline / points / visibility / materials.
  /// Does NOT publish or un-publish.
  Future<WorkspaceTask> updateTask({
    required String taskId,
    required String title,
    String description = '',
    DateTime? deadline,
    int points = 0,
    String visibility = 'PUBLIC',
    List<WorkspaceTaskMaterial>? materials,
  }) async {
    try {
      final headers = await _authHeaders();
      final vis = visibility.toUpperCase() == 'PRIVATE' ? 'PRIVATE' : 'PUBLIC';

      final body = <String, dynamic>{
        'title': title.trim(),
        'description': description.trim(),
        if (deadline != null) 'deadline': deadline.toUtc().toIso8601String(),
        'points': points,
        'visibility': vis,
        if (materials != null)
          'materials': materials.map((m) => m.toJson()).toList(),
      };

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE TASK', response);
      _ensureSuccess(response);

      return _parseTask(
        response,
        fallback: WorkspaceTask(
          id: taskId,
          workspaceId: '',
          title: title.trim(),
          description: description.trim(),
          createdBy: '',
          deadline: deadline,
          points: points,
          visibility: vis,
          isDelivered: false,
        ),
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE TASK ERROR: $e');
      throw WorkspaceServiceException('Could not update the task.');
    }
  }

  Future<WorkspaceTask> publishTask(String taskId) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId'),
            headers: headers,
            body: jsonEncode(<String, dynamic>{}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('PUBLISH TASK', response);
      _ensureSuccess(response);

      if (response.body.isEmpty) {
        return WorkspaceTask(
          id: taskId,
          workspaceId: '',
          title: '',
          description: '',
          createdBy: '',
          points: 0,
          visibility: 'PUBLIC',
          isDelivered: true,
          deliveredAt: DateTime.now(),
        );
      }

      return _parseTask(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('PUBLISH TASK ERROR: $e');
      throw WorkspaceServiceException('Could not deliver the task.');
    }
  }

  Future<void> deleteTask(String taskId) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE TASK', response);
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE TASK ERROR: $e');
      throw WorkspaceServiceException('Could not delete the task.');
    }
  }

  // ============================================================
  // WORKSPACE ASSETS
  // POST /api/v1/workspaces/{id}/assets/upload
  // GET  /api/v1/workspaces/{id}/assets/{assetId}
  // Then PUT raw bytes to the presigned upload_url (no Bearer).
  // ============================================================

  Future<WorkspaceTaskMaterial> uploadWorkspaceAsset({
    required String workspaceId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
  }) async {
    if (workspaceId.trim().isEmpty) {
      throw WorkspaceServiceException('Workspace id is missing.');
    }
    if (bytes.isEmpty) {
      throw WorkspaceServiceException('The file is empty.');
    }
    if (bytes.length > 50 * 1024 * 1024) {
      throw WorkspaceServiceException('Files must be 50MB or smaller.');
    }

    try {
      final headers = await _authHeaders();
      final mime = mimeType.trim().isEmpty
          ? 'application/octet-stream'
          : mimeType.trim();

      final uri = Uri.parse(
        '$baseUrl/api/v1/workspaces/$workspaceId/assets/upload',
      );
      debugPrint('UPLOAD ASSET URL REQUEST: $uri');
      final response = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'mime_type': mime,
              'size_bytes': bytes.length,
              'original_filename': fileName.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPLOAD ASSET URL', response);
      if (response.statusCode == 404 &&
          response.body.toLowerCase().contains('page not found')) {
        throw WorkspaceServiceException(
          'File upload is not available on this server '
          '(POST $uri returned 404). Pull the latest backend and restart the gateway.',
        );
      }
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final nestedMap = nested is Map
          ? Map<String, dynamic>.from(nested)
          : decoded;

      final assetId = (decoded['asset_id'] ??
              decoded['assetId'] ??
              nestedMap['id'] ??
              nestedMap['asset_id'] ??
              '')
          .toString()
          .trim();
      final uploadUrl = (decoded['upload_url'] ??
              decoded['uploadUrl'] ??
              nestedMap['upload_url'] ??
              '')
          .toString()
          .trim();

      if (assetId.isEmpty || uploadUrl.isEmpty) {
        throw WorkspaceServiceException(
          'The server did not return an upload URL.',
        );
      }

      final storageUri = Uri.parse(_rewriteStorageUrl(uploadUrl));
      debugPrint('UPLOAD ASSET PUT: $storageUri');

      final put = await _client
          .put(
            storageUri,
            headers: {
              'Content-Type': mime,
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 120));

      debugPrint('UPLOAD ASSET PUT STATUS: ${put.statusCode}');
      if (put.statusCode < 200 || put.statusCode >= 300) {
        throw WorkspaceServiceException('Could not upload the file.');
      }

      return WorkspaceTaskMaterial(
        assetId: assetId,
        fileType: mime,
        fileName: fileName.trim(),
        sizeBytes: bytes.length,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPLOAD ASSET ERROR: $e');
      throw WorkspaceServiceException('Could not upload the file.');
    }
  }

  Future<String?> getWorkspaceAssetDownloadUrl({
    required String workspaceId,
    required String assetId,
  }) async {
    if (workspaceId.trim().isEmpty || assetId.trim().isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/workspaces/$workspaceId/assets/$assetId',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET ASSET URL', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final url = decoded['download_url'] ??
          decoded['downloadUrl'] ??
          decoded['url'] ??
          (nested is Map ? nested['download_url'] : null);
      if (url == null) return null;
      final text = url.toString().trim();
      if (text.isEmpty) return null;
      return _rewriteStorageUrl(text);
    } catch (e) {
      debugPrint('GET ASSET URL ERROR: $e');
      return null;
    }
  }

  /// Android emulator cannot reach minio-service / localhost on the PC.
  String _rewriteStorageUrl(String url) {
    return url
        .replaceAll('http://minio-service:9000', 'http://10.0.2.2:9000')
        .replaceAll('https://minio-service:9000', 'http://10.0.2.2:9000')
        .replaceAll('http://localhost:9000', 'http://10.0.2.2:9000')
        .replaceAll('http://127.0.0.1:9000', 'http://10.0.2.2:9000');
  }

  // ============================================================
  // TASK COMMENTS
  // GET    /api/v1/tasks/{id}/comments
  // POST   /api/v1/tasks/{id}/comments          { content, is_private }
  // PUT    /api/v1/task-comments/{id}           { content }
  // DELETE /api/v1/task-comments/{id}
  // Private comments are not shown in the app — always send false.
  // ============================================================

  Future<List<WorkspaceTaskComment>> listTaskComments(
    String taskId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/tasks/$taskId/comments'
              '?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST TASK COMMENTS', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      dynamic raw = decoded['comments'] ??
          decoded['task_comments'] ??
          decoded['data'];
      if (raw is Map) {
        raw = raw['comments'] ?? raw['data'];
      }
      final list = raw is List ? raw : const [];
      return list
          .whereType<Map>()
          .map(
            (e) => WorkspaceTaskComment.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST TASK COMMENTS ERROR: $e');
      throw WorkspaceServiceException('Could not load comments.');
    }
  }

  Future<WorkspaceTaskComment> addTaskComment({
    required String taskId,
    required String content,
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId/comments'),
            headers: headers,
            body: jsonEncode({
              'content': content.trim(),
              'is_private': false,
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('ADD TASK COMMENT', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['comment'] ?? decoded['task_comment'];
      if (nested is Map) {
        return WorkspaceTaskComment.fromJson(Map<String, dynamic>.from(nested));
      }
      if (decoded.isEmpty) {
        return WorkspaceTaskComment(
          id: '',
          taskId: taskId,
          userId: '',
          content: content.trim(),
          createdAt: DateTime.now(),
        );
      }
      return WorkspaceTaskComment.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('ADD TASK COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not post the comment.');
    }
  }

  Future<WorkspaceTaskComment> updateTaskComment({
    required String commentId,
    required String content,
    String taskId = '',
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/task-comments/$commentId'),
            headers: headers,
            body: jsonEncode({'content': content.trim()}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE TASK COMMENT', response);
      if (response.statusCode == 404 || response.statusCode == 405) {
        return WorkspaceTaskComment(
          id: commentId,
          taskId: taskId,
          userId: '',
          content: content.trim(),
        );
      }
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      final nested = decoded['comment'] ?? decoded['task_comment'];
      if (nested is Map) {
        return WorkspaceTaskComment.fromJson(Map<String, dynamic>.from(nested));
      }
      if (decoded.isEmpty) {
        return WorkspaceTaskComment(
          id: commentId,
          taskId: taskId,
          userId: '',
          content: content.trim(),
        );
      }
      return WorkspaceTaskComment.fromJson(decoded);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('UPDATE TASK COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not edit the comment.');
    }
  }

  Future<void> deleteTaskComment(String commentId) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .delete(
            Uri.parse('$baseUrl/api/v1/task-comments/$commentId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('DELETE TASK COMMENT', response);
      if (response.statusCode == 404 || response.statusCode == 405) {
        return;
      }
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('DELETE TASK COMMENT ERROR: $e');
      throw WorkspaceServiceException('Could not delete the comment.');
    }
  }

  WorkspaceTask _parseTask(
    http.Response response, {
    WorkspaceTask? fallback,
  }) {
    final decoded = _decodeMap(response);
    final nested = decoded['task'];
    if (nested is Map) {
      return WorkspaceTask.fromJson(Map<String, dynamic>.from(nested));
    }
    if (decoded.containsKey('id') || decoded.containsKey('title')) {
      return WorkspaceTask.fromJson(decoded);
    }
    if (fallback != null) return fallback;
    return WorkspaceTask.fromJson(decoded);
  }

  // ============================================================
  // AUTH
  // ============================================================

  Future<Map<String, String>> _authHeaders() async {
    final accessToken = await _tokenStorage.getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      throw WorkspaceServiceException(
        'Authentication token was not found. Please login again.',
      );
    }

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $accessToken',
    };
  }

  // ============================================================
  // HELPERS
  // ============================================================

  Future<void> _postEmpty(String path, String label) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: headers,
            body: jsonEncode(<String, dynamic>{}),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse(label, response);
      _ensureSuccess(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('$label ERROR: $e');
      throw WorkspaceServiceException('Request failed.');
    }
  }

  WorkspaceModel _parseWorkspace(http.Response response) {
    final decoded = _decodeMap(response);

    final nested = decoded['workspace'];
    if (nested is Map<String, dynamic>) {
      return WorkspaceModel.fromJson(nested);
    }

    return WorkspaceModel.fromJson(decoded);
  }

  Map<String, dynamic> _decodeMap(http.Response response) {
    if (response.body.isEmpty) {
      return <String, dynamic>{};
    }

    final decoded = jsonDecode(response.body);

    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    throw WorkspaceServiceException(
      'Invalid response received from the server.',
    );
  }

  String _extractError(http.Response response) {
    try {
      if (response.body.isEmpty) {
        return 'Request failed (${response.statusCode})';
      }

      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error != null && error.toString().isNotEmpty) {
          return error.toString();
        }

        final message = decoded['message'];
        if (message != null && message.toString().isNotEmpty) {
          return message.toString();
        }
      }
    } catch (_) {
      // Ignore JSON parsing errors.
    }

    return 'Request failed (${response.statusCode})';
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WorkspaceServiceException(_extractError(response));
    }
  }

  void _debugResponse(String operation, http.Response response) {
    debugPrint('$operation STATUS: ${response.statusCode}');
    debugPrint('$operation BODY: ${response.body}');
  }

  void dispose() {
    _client.close();
  }
}

/// Kept so older screens that still construct LocalWorkspaceService compile.
class LocalWorkspaceService extends WorkspaceService {
  LocalWorkspaceService({super.client});
}

