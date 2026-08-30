import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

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
  // LIST TASKS
  // GET /api/v1/workspaces/{id}/tasks
  // ============================================================

  Future<List<WorkspaceTask>> listTasks(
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

      final decoded = _decodeMap(response);
      return TaskListResponse.fromJson(decoded).tasks;
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException('Could not connect to the server.');
    } catch (e) {
      debugPrint('LIST TASKS ERROR: $e');
      throw WorkspaceServiceException('Could not load tasks.');
    }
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
