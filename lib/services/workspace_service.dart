import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../local_storage/daos/asset_cache_dao.dart';
import '../local_storage/daos/users_dao.dart';
import '../local_storage/daos/workspace_asset_cache_dao.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/user_row.dart';
import '../local_storage/models/workspace_asset_cache_row.dart';
import '../models/announcement_model.dart';
import '../models/workspace_model.dart';
import 'app_data_events.dart';
import 'offline_api_cache.dart';
import 'asset_ids.dart';
import 'auth_session.dart';
import 'token_storage.dart';
import 'user_avatar_cache.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';
import '../utils/log_redaction.dart';

class WorkspaceServiceException implements Exception {
  /// What the user is shown. For failed requests this is chosen from the
  /// HTTP status ([friendlyHttpError]), never the server's raw wording.
  final String message;

  /// HTTP status of the failed request; null for client-side failures.
  final int? statusCode;

  /// The server's own text, for logs only.
  final String? serverMessage;

  WorkspaceServiceException(this.message, {this.statusCode, this.serverMessage});

  @override
  String toString() => message;
}

/// Download info for an asset, returned by the download-URL endpoints
/// (workspace asset / avatar). Presigned URLs are used exactly as the
/// gateway returns them (see `_asStorageUri`).
class WorkspaceAssetDownload {
  final String assetId;
  final String url;
  final String fileName;
  final String fileType;
  final int sizeBytes;

  /// A voice note's length and waveform, from the asset's metadata.
  /// A video's length comes in [duration] too.
  final Duration? duration;
  final Uint8List? waveform;

  /// A photo's or video's size, when its sender's app gave it.
  final int? pixelWidth;
  final int? pixelHeight;

  const WorkspaceAssetDownload({
    required this.assetId,
    required this.url,
    this.fileName = '',
    this.fileType = '',
    this.sizeBytes = 0,
    this.duration,
    this.waveform,
    this.pixelWidth,
    this.pixelHeight,
  });
}

/// The gateway serializes int64 fields as JSON strings
/// (e.g. "size_bytes":"1015452"). Accepts int / num / String / null.
int _asInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return 0;
    return int.tryParse(t) ?? (double.tryParse(t)?.toInt() ?? 0);
  }
  return 0;
}

class WorkspaceService {
  static const String baseUrl = ApiConfig.httpBaseUrl;

  /// Mirrors `allowedWorkspaceMIMETypes` in the gateway
  /// (services/api-gateway/internal/handlers/workspace_handler.go).
  /// Anything else → 400 "unsupported file type for workspace assets".
  static const Set<String> allowedWorkspaceMimeTypes = {
    // Documents & Text
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'text/plain',
    'text/csv',
    'text/markdown',
    // Images
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    // Code Formats
    'text/x-python',
    'text/html',
    'text/css',
    'text/javascript',
    'application/javascript',
    'application/json',
    'text/x-java-source',
    'text/x-c',
    'text/x-c++src',
    'text/x-csharp',
    'text/x-go',
    'text/x-rust',
    'text/x-ruby',
    'text/x-php',
    'text/x-shellscript',
    'text/x-sql',
    'text/x-typescript',
    'text/xml',
    'text/yaml',
    'application/x-yaml',
    'application/xml',
    // Notebooks
    'application/x-ipynb+json',
    // Archives
    'application/zip',
    'application/x-tar',
    'application/gzip',
  };

  /// Maps a file name / extension to a MIME type from the gateway
  /// whitelist. Unknown types → application/octet-stream, which
  /// [uploadWorkspaceAsset] rejects client-side with a friendly message
  /// instead of a server round-trip.
  static String mimeFor(String fileName, String? extension) {
    final ext = (extension ??
            (fileName.contains('.') ? fileName.split('.').last : ''))
        .toLowerCase();
    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'zip':
        return 'application/zip';
      case 'tar':
        return 'application/x-tar';
      case 'gz':
        return 'application/gzip';
      case 'txt':
        return 'text/plain';
      case 'csv':
        return 'text/csv';
      case 'md':
        return 'text/markdown';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ipynb':
        return 'application/x-ipynb+json';
      case 'py':
        return 'text/x-python';
      case 'js':
        return 'text/javascript';
      case 'ts':
        return 'text/x-typescript';
      case 'json':
        return 'application/json';
      case 'html':
      case 'htm':
        return 'text/html';
      case 'css':
        return 'text/css';
      case 'xml':
        return 'text/xml';
      case 'yaml':
      case 'yml':
        return 'text/yaml';
      case 'sql':
        return 'text/x-sql';
      case 'go':
        return 'text/x-go';
      case 'rs':
        return 'text/x-rust';
      case 'rb':
        return 'text/x-ruby';
      case 'php':
        return 'text/x-php';
      case 'sh':
        return 'text/x-shellscript';
      case 'c':
        return 'text/x-c';
      case 'cpp':
      case 'hpp':
        return 'text/x-c++src';
      case 'cs':
        return 'text/x-csharp';
      case 'java':
        return 'text/x-java-source';
      // Videos (allowed by the assets service; without these they were
      // sent as application/octet-stream and rejected).
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case 'avi':
        return 'video/x-msvideo';
      default:
        return 'application/octet-stream';
    }
  }

  final http.Client _client;
  final TokenStorage _tokenStorage = TokenStorage();
  final UsersDao _usersDao;
  final AssetCacheDao _assetCacheDao;
  final WorkspaceAssetCacheDao _workspaceAssetCacheDao;

  final bool supportsCachePreview;

  WorkspaceService({
    http.Client? client,
    UsersDao? usersDao,
    AssetCacheDao? assetCacheDao,
    WorkspaceAssetCacheDao? workspaceAssetCacheDao,
  })  : supportsCachePreview = client == null || client is OfflineFallbackClient,
        _client = ChangeNotifyingClient(
          client ??
              OfflineFallbackClient(
                AuthenticatedClient(inner: _SharedHttpClient.instance),
              ),
        ),
        _usersDao = usersDao ?? const UsersDao(),
        _assetCacheDao = assetCacheDao ?? const AssetCacheDao(),
        _workspaceAssetCacheDao =
            workspaceAssetCacheDao ?? const WorkspaceAssetCacheDao();

  UsersDao get usersDao => _usersDao;
  AssetCacheDao get assetCacheDao => _assetCacheDao;
  WorkspaceAssetCacheDao get workspaceAssetCacheDao => _workspaceAssetCacheDao;

  Future<void> cacheWorkspaceAssetReference({
    required String workspaceId,
    required String assetId,
  }) async {
    try {
      final now = DateTime.now().toUtc();
      await _workspaceAssetCacheDao.upsertWorkspaceAssetReference(
        WorkspaceAssetCacheRow(
          workspaceId: workspaceId,
          assetId: assetId,
          cachedAt: now.toIso8601String(),
          expiresAt: now.add(const Duration(days: 30)).toIso8601String(),
        ),
      );
    } catch (e) {
      debugPrint('CACHE WORKSPACE ASSET REF ERROR: $e');
    }
  }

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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('LIST WORKSPACES ERROR: $e');
      throw WorkspaceServiceException(currentL10n().couldNotLoadWorkspaces);
    }
  }

  /// Every workspace of the user, following `has_more` page by page
  /// (Home used to read only the first 20). [maxPages] stops a server that
  /// never reports the last page.
  Future<List<WorkspaceModel>> loadAllWorkspaces({
    int pageSize = 50,
    int maxPages = 20,
  }) async {
    final all = <WorkspaceModel>[];
    for (var page = 1; page <= maxPages; page++) {
      final data = await loadWorkspaces(page: page, pageSize: pageSize);
      all.addAll(data.workspaces);
      if (!data.hasMore || data.workspaces.isEmpty) break;
    }
    return all;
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('JOIN WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not join the workspace.');
    }
  }

  // ============================================================
  // GET WORKSPACE BY ID
  // GET /api/v1/workspaces/{id}
  // Response: GetWorkspaceResponse { workspace, caller_role }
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('GET WORKSPACE ERROR: $e');
      throw WorkspaceServiceException('Could not load the workspace.');
    }
  }

  // ============================================================
  // GET MY ROLE
  // GET /api/v1/workspaces/{id}/role
  // Response: GetMyRoleResponse { role }  ("ADMIN" | "MODERATOR" | "MEMBER")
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('GET MY ROLE ERROR: $e');
      throw WorkspaceServiceException('Could not load your role.');
    }
  }

  // ============================================================
  // UPDATE WORKSPACE  (ADMIN)
  // PUT /api/v1/workspaces/{id}
  // UpdateWorkspaceRequest: { name?, description?, cover_image_id? }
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
        'name': ?name,
        'description': ?description,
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
  // POST   /api/v1/announcements/{id}/pin          toggle pin (no unpin RPC)
  // DELETE /api/v1/announcements/{id}              creator/ADMIN/MOD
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('CREATE ANNOUNCEMENT ERROR: $e');
      throw WorkspaceServiceException('Could not post the announcement.');
    }
  }

  Future<AnnouncementModel> updateAnnouncement({
    required String id,
    required String title,
    required String content,
    List<Map<String, dynamic>>? materials,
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
              'materials': ?materials,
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPDATE ANNOUNCEMENT ERROR: $e');
      throw WorkspaceServiceException('Could not update the announcement.');
    }
  }

  /// Pins [id] and clears any other pin in the workspace (ADMIN only).
  ///
  /// The backend has NO unpin RPC: PinAnnouncementRequest carries no flag
  /// and PinAnnouncement always pins, so calling this on the pinned
  /// announcement does NOT toggle it off. Unpinning needs a backend change.
  Future<void> pinAnnouncement(String id) async {
    await _postEmpty('/api/v1/announcements/$id/pin', 'PIN ANNOUNCEMENT');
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('LIST ANNOUNCEMENT COMMENTS ERROR: $e');
      throw WorkspaceServiceException('Could not load comments.');
    }
  }

  /// AddCommentRequest = { user_id, announcement_id, content }
  Future<AnnouncementComment> addAnnouncementComment({
    required String announcementId,
    required String content,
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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

      // user_handler.GetUser responds with the BARE User object
      // (respondJSON(w, fetchedUser)) — no "user" wrapper.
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
  // USER SEARCH / SUMMARIES
  // POST /api/v1/users/search       { query, page, page_size }
  // POST /api/v1/users/summaries    { userIds: [...] }  ← per the Bruno
  //        collection; some gateway builds bind "user_ids" — try both.
  // The gateway returns a BARE JSON ARRAY for /summaries
  // (respondJSON(w, resp.Users)).
  // ============================================================

  /// Resolves many user ids to display names in ONE request
  /// (instead of N × GET /users/{id}). Returns { user_id: display_name }.
  ///
  /// Pass [usernames] to also collect { user_id: username } from the same
  /// response.
  Future<Map<String, String>> getUserNamesBatch(
    List<String> userIds, {
    Map<String, String>? usernames,
  }) async {
    final result = <String, String>{};
    final ids = userIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return result;

    try {
      final headers = await _authHeaders();

      // Bruno collection ("Get Users Summaries") documents the body key as
      // "userIds"; older gateway builds bind "user_ids". Try both, and
      // accept only a 200.
      http.Response? batchResponse;
      for (final idsKey in const ['userIds', 'user_ids']) {
        batchResponse = await _client
            .post(
              Uri.parse('$baseUrl/api/v1/users/summaries'),
              headers: headers,
              body: jsonEncode({idsKey: ids}),
            )
            .timeout(const Duration(seconds: 15));
        _debugResponse('GET USERS SUMMARIES', batchResponse);
        if (batchResponse.statusCode >= 200 &&
            batchResponse.statusCode < 300) {
          break;
        }
        if (batchResponse.statusCode == 400 &&
            batchResponse.body.toLowerCase().contains('user')) {
          continue; // key spelling rejected — try the other one
        }
        break;
      }
      final response = batchResponse!;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('GET USERS SUMMARIES ERROR: ${response.statusCode}');
        if (kDebugMode) debugPrint('GET USERS SUMMARIES BODY: ${redactForLog(response.body)}');
        return result;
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
        raw = jsonDecode(response.body); // bare array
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
          if (username.isNotEmpty) usernames?[id] = username;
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
    } catch (e) {
      debugPrint('GET USERS SUMMARIES ERROR: $e');
    }
    return result;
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

  /// Every member of a workspace. Today's backend ignores paging and
  /// returns them all at once; should it start paging (has_more), the
  /// rest are fetched too, so counts never stop at one page.
  Future<List<WorkspaceMember>> listAllMembers(
    String workspaceId, {
    int pageSize = 100,
    int maxPages = 50,
  }) async {
    final all = <WorkspaceMember>[];
    final seen = <String>{};
    for (var page = 1; page <= maxPages; page++) {
      final data =
          await listMembers(workspaceId, page: page, pageSize: pageSize);
      var added = 0;
      for (final m in data.members) {
        final key = m.userId.isNotEmpty ? m.userId : m.id;
        if (key.isEmpty || seen.add(key)) {
          all.add(m);
          added++;
        }
      }
      // A server that ignores paging answers page 2 with page 1 again.
      if (!data.hasMore || added == 0) break;
    }
    return all;
  }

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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('LIST MEMBERS ERROR: $e');
      throw WorkspaceServiceException('Could not load members.');
    }
  }

  /// Finds the users matching an email through POST /api/v1/users/search
  /// (the backend has no GET /users?email= — that 404s).
  ///
  /// The search is a fuzzy substring match over username, display name and
  /// email, and UserSummary carries no email field, so the result can't be
  /// verified here. Every match is returned for the admin to confirm —
  /// taking the first one could add the wrong person.
  Future<List<UserSearchCandidate>> findUserCandidatesByEmail(
    String email,
  ) async {
    final query = email.trim().toLowerCase();
    if (query.isEmpty || !query.contains('@')) return const [];
    return findUserCandidates(query);
  }

  /// People matching [text] by name, username or email (the backend's
  /// POST /users/search matches all three, case-insensitively, among users
  /// who allow being found). A leading @ is dropped, so "@sara" finds the
  /// username "sara". Fewer than 2 characters searches nothing.
  Future<List<UserSearchCandidate>> findUserCandidates(String text) async {
    var query = text.trim();
    if (query.startsWith('@') && !query.substring(1).contains('@')) {
      query = query.substring(1).trim();
    }
    if (query.length < 2) return const [];

    try {
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/users/search'),
            headers: headers,
            body: jsonEncode({
              'query': query,
              'page': 1,
              'page_size': 20,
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
      final candidates = <UserSearchCandidate>[];
      final seen = <String>{};
      if (raw is List) {
        for (final item in raw.whereType<Map>()) {
          final candidate =
              UserSearchCandidate.fromJson(Map<String, dynamic>.from(item));
          if (candidate != null && seen.add(candidate.id)) {
            candidates.add(candidate);
          }
        }
      }
      return candidates;
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('SEARCH USERS ERROR: $e');
      throw WorkspaceServiceException(currentL10n().noUserMatches(query));
    }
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      if (kDebugMode) debugPrint('UPDATE MEMBER ROLE REQUEST: ${redactForLog(body)}');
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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

  /// Every task of [workspaceId], following `has_more` (Home used to read
  /// only the first 10, so later deadlines never showed).
  Future<List<WorkspaceTask>> listAllTasks(
    String workspaceId, {
    int pageSize = 50,
    int maxPages = 20,
  }) async {
    final all = <WorkspaceTask>[];
    for (var page = 1; page <= maxPages; page++) {
      final data =
          await listTasksPage(workspaceId, page: page, pageSize: pageSize);
      all.addAll(data.tasks);
      if (!data.hasMore || data.tasks.isEmpty) break;
    }
    return all;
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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

      final created = _parseTask(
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

      if (created.id.isNotEmpty && deadline != null && created.deadline == null) {
        try {
          return await updateTask(
            taskId: created.id,
            title: title.trim(),
            description: description.trim(),
            deadline: deadline,
            points: points,
            visibility: vis,
            materials: materials,
          );
        } catch (e) {
          debugPrint('CREATE TASK: secondary deadline sync error: $e');
        }
      }

      final finalDeadline = created.deadline ?? deadline;
      if (created.id.isNotEmpty && finalDeadline != null) {
        WorkspaceTask.cacheDeadline(created.id, finalDeadline);
      }

      return created.copyWith(
        deadline: finalDeadline,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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

      final updated = _parseTask(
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

      final finalDeadline = updated.deadline ?? deadline;
      if (finalDeadline != null) {
        WorkspaceTask.cacheDeadline(taskId, finalDeadline);
      }

      return updated.copyWith(deadline: finalDeadline);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
        final cachedDeadline = WorkspaceTask.getCachedDeadline(taskId);
        return WorkspaceTask(
          id: taskId,
          workspaceId: '',
          title: '',
          description: '',
          createdBy: '',
          deadline: cachedDeadline,
          points: 0,
          visibility: 'PUBLIC',
          isDelivered: true,
          deliveredAt: DateTime.now(),
        );
      }

      final published = _parseTask(response);
      final deadline =
          published.deadline ?? WorkspaceTask.getCachedDeadline(taskId);
      if (deadline != null) {
        WorkspaceTask.cacheDeadline(taskId, deadline);
      }
      return published.copyWith(deadline: deadline);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('DELETE TASK ERROR: $e');
      throw WorkspaceServiceException('Could not delete the task.');
    }
  }

  // ============================================================
  // SUBMISSIONS
  // POST /api/v1/tasks/{id}/submissions              submit (attachments)
  // GET  /api/v1/tasks/{id}/submissions/me           my submission
  // GET  /api/v1/tasks/{id}/submissions             staff list
  // GET  /api/v1/submissions/{id}                    details
  // PUT  /api/v1/submissions/{id}                    re-submit attachments
  // POST /api/v1/submissions/{id}/grade             { grade, feedback }
  // SubmissionAttachmentInput: { asset_id, file_type, file_name, file_size }
  // ============================================================

  Future<TaskSubmission> submitTask({
    required String taskId,
    List<SubmissionAttachment> attachments = const [],
  }) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId/submissions'),
            headers: headers,
            body: jsonEncode({
              if (attachments.isNotEmpty)
                'attachments': attachments
                    .map((a) => a.toInputJson())
                    .toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('SUBMIT TASK', response);
      _ensureSuccess(response);

      return _parseSubmission(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('SUBMIT TASK ERROR: $e');
      throw WorkspaceServiceException('Could not submit the task.');
    }
  }

  Future<TaskSubmission?> getMySubmission(String taskId) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId/submissions/me'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET MY SUBMISSION', response);
      if (response.statusCode == 404) return null;
      _ensureSuccess(response);
      if (response.body.isEmpty) return null;

      return _parseSubmission(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('GET MY SUBMISSION ERROR: $e');
      return null;
    }
  }

  Future<SubmissionListResponse> listSubmissions(
    String taskId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/tasks/$taskId/submissions'
              '?page=$page&page_size=$pageSize',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('LIST SUBMISSIONS', response);
      _ensureSuccess(response);

      return SubmissionListResponse.fromJson(_decodeMap(response));
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('LIST SUBMISSIONS ERROR: $e');
      throw WorkspaceServiceException('Could not load submissions.');
    }
  }

  Future<TaskSubmission> getSubmission(String submissionId) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl/api/v1/submissions/$submissionId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET SUBMISSION', response);
      _ensureSuccess(response);

      return _parseSubmission(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('GET SUBMISSION ERROR: $e');
      throw WorkspaceServiceException('Could not load the submission.');
    }
  }

  Future<TaskSubmission> updateSubmission({
    required String submissionId,
    List<SubmissionAttachment> attachments = const [],
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/submissions/$submissionId'),
            headers: headers,
            body: jsonEncode({
              if (attachments.isNotEmpty)
                'attachments': attachments
                    .map((a) => a.toInputJson())
                    .toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('UPDATE SUBMISSION', response);
      _ensureSuccess(response);

      return _parseSubmission(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPDATE SUBMISSION ERROR: $e');
      throw WorkspaceServiceException('Could not update the submission.');
    }
  }

  Future<TaskSubmission> gradeSubmission({
    required String submissionId,
    required double grade,
    String feedback = '',
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/submissions/$submissionId/grade'),
            headers: headers,
            body: jsonEncode({
              'grade': grade,
              if (feedback.trim().isNotEmpty) 'feedback': feedback.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GRADE SUBMISSION', response);
      _ensureSuccess(response);

      // Some gateways answer 200 with an empty body after a successful
      // grade — build the graded state from what we sent, so the UI can
      // still flip the card to GRADED.
      if (response.body.trim().isEmpty) {
        return TaskSubmission(
          id: submissionId,
          taskId: '',
          userId: '',
          status: 'GRADED',
          grade: grade,
          feedback: feedback.trim(),
          gradedAt: DateTime.now(),
        );
      }

      return _parseSubmission(response);
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('GRADE SUBMISSION ERROR: $e');
      throw WorkspaceServiceException('Could not grade the submission.');
    }
  }

  TaskSubmission _parseSubmission(http.Response response) {
    final decoded = _decodeMap(response);
    // Accept any common wrapper: { "submission": ... } or { "data": ... }
    // or the bare submission object.
    for (final key in ['submission', 'data', 'result']) {
      final nested = decoded[key];
      if (nested is Map) {
        final parsed =
            TaskSubmission.fromJson(Map<String, dynamic>.from(nested));
        // The wrapper itself sometimes carries the id/task id.
        if (parsed.id.isEmpty && decoded['id'] != null) {
          return TaskSubmission.fromJson({
            ...Map<String, dynamic>.from(nested),
            'id': decoded['id'],
          });
        }
        return parsed;
      }
    }
    return TaskSubmission.fromJson(decoded);
  }

  // ============================================================
  // PRESIGNED UPLOAD / DOWNLOAD — ONE CODE PATH
  // (exactly the same flow as the user photo / avatar)
  //
  //   Photo:      PUT  /api/v1/users/avatar
  //               GET  /api/v1/users/avatar/url/{asset_id}
  //   Workspace:  POST /api/v1/workspaces/{id}/assets/upload
  //               GET  /api/v1/workspaces/{id}/assets/{asset_id}
  //
  // Step 1  POST/PUT { <file name key>, mime_type, size_bytes }
  //         (file-name key is tried as file_name first, falling back to
  //          original_filename / originalFilename — see the code)
  //         → GetUploadUrlResponse { asset_id, upload_url, expires_at }
  // Step 2  PUT raw bytes → upload_url (no Bearer, binary body)
  // Step 3  GET download info → { ..., download_url }
  // ============================================================

  /// Step 1 of the presigned flow. Shared by every upload:
  /// workspace assets (POST) and user photo (PUT). Same request body,
  /// same response shape.
  Future<_PresignedUploadUrl> _requestPresignedUploadUrl({
    required String method, // 'POST' (workspace) or 'PUT' (avatar)
    required String path,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required String label,
  }) async {
    final headers = await _authHeaders();
    final uri = Uri.parse('$baseUrl$path');

    // The gateway binds the file name under a JSON key that has varied
    // between versions. Proven by the live logs: with 'file_name' the
    // presign returned 200; with 'original_filename' the gateway answered
    //   {"error":"OriginalFilename is required"}.
    // The Bruno collection ("Nexus APIs - 4") documents:
    //   Upload Workspace Asset  → original_filename
    //   Upload profile image    → original_filename (guide) / fileName (sample)
    // So send the proven key first and fall back automatically — still
    // zero backend changes. mime_type + size_bytes always ship as-is.
    const fileNameKeys = [
      'file_name',
      'original_filename',
      'originalFilename',
      'fileName',
    ];
    // NOTE: never initialize with a dummy http.Response('', 0) — package:http
    // throws "Invalid status code 0." for anything < 100.
    http.Response? response;

    for (final key in fileNameKeys) {
      final body = jsonEncode({
        key: fileName,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
      });
      debugPrint('$label URL REQUEST: $uri  (file key: $key)');
      if (kDebugMode) debugPrint('$label URL REQUEST BODY: ${redactForLog(body)}');

      response = method == 'PUT'
          ? await _client
              .put(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 15))
          : await _client
              .post(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 15));

      _debugResponse(label, response);

      if (response.statusCode == 404 &&
          response.body.toLowerCase().contains('page not found')) {
        debugPrint('$label: $method $path returned 404 (route missing on the gateway)');
        throw WorkspaceServiceException(currentL10n().errorUploadUnavailable,
            statusCode: 404);
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        break; // accepted — parse below
      }

      // Only retry with another file-name key when the 400 is about the
      // file name; anything else is a real error — surface it.
      final errText = _extractError(response).toLowerCase();
      final isFileNameProblem = response.statusCode == 400 &&
          (errText.contains('filename') ||
              errText.contains('file name') ||
              errText.contains('required'));
      if (!isFileNameProblem) {
        final raw = _extractError(response);
        debugPrint('$label: ${_friendlyFileServiceError(raw)}');
        throw WorkspaceServiceException(
          friendlyHttpError(response.statusCode, raw),
          statusCode: response.statusCode,
          serverMessage: raw,
        );
      }
      debugPrint(
        '$label: gateway rejected file key "$key" '
        '(${_extractError(response)}) — trying the next one.',
      );
    }

    if (response == null ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      debugPrint(
        '$label: upload link failed '
        '(HTTP ${response?.statusCode ?? 'no response'}): '
        '${response == null ? 'the server did not respond' : _friendlyFileServiceError(_extractError(response))}',
      );
      throw WorkspaceServiceException(
        response == null
            ? friendlyNetworkError()
            : friendlyHttpError(response.statusCode, _extractError(response)),
        statusCode: response?.statusCode,
      );
    }

    // GetUploadUrlResponse is FLAT: { asset_id, upload_url, expires_at }
    final decoded = _decodeMap(response);
    final assetId =
        (decoded['asset_id'] ?? decoded['assetId'] ?? '').toString().trim();
    final uploadUrl =
        (decoded['upload_url'] ?? decoded['uploadUrl'] ?? '').toString().trim();

    if (assetId.isEmpty || uploadUrl.isEmpty) {
      debugPrint('$label: no asset_id / upload_url in the response');
      throw WorkspaceServiceException(currentL10n().errorUploadFailed);
    }

    return _PresignedUploadUrl(assetId: assetId, uploadUrl: uploadUrl);
  }

  /// Step 2 of the presigned flow: PUT raw bytes to MinIO.
  /// No Authorization header — the presigned URL is the credential.
  /// The URL is used EXACTLY as the gateway returned it (never rewrite a
  /// signed URL — SigV4 signs the Host header, X-Amz-SignedHeaders=host).
  /// When the gateway presigned for a Docker-internal host
  /// (minio-service:9000) or the PC loopback (localhost:9000), we keep
  /// that Host header and simply connect to the emulator-visible address
  /// (10.0.2.2:9000). MinIO verifies the signature against the Host
  /// header it RECEIVES, not the TCP target, so this works with zero
  /// backend changes.
  Future<void> _putBytesToPresignedUrl({
    required String uploadUrl,
    required String mimeType,
    required List<int> bytes,
  }) async {
    final response = await _presignedRequest(
      method: 'PUT',
      presignedUrl: uploadUrl,
      body: bytes,
      contentType: mimeType,
    );

    debugPrint('UPLOAD ASSET PUT STATUS: ${response.statusCode}');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // MinIO's XML body names the exact cause
      // (SignatureDoesNotMatch / AccessDenied / NoSuchBucket / ...).
      if (kDebugMode) debugPrint('UPLOAD ASSET PUT BODY: ${redactForLog(response.body)}');
      throw WorkspaceServiceException(currentL10n().errorUploadFailed,
          statusCode: response.statusCode);
    }
  }

  /// Hosts that the Android emulator cannot reach directly. Connect to
  /// 10.0.2.2 instead, but keep the original Host header so the SigV4
  /// signature still matches.
  bool _needsEmulatorBridge(String host) {
    return host == 'minio-service' ||
        host == 'minio' ||
        host == 'localhost' ||
        host == '127.0.0.1' ||
        host == 'host.docker.internal';
  }

  /// Sends a request to a presigned URL. The signed URL is never modified;
  /// for Docker-internal / loopback hosts the request is made with the
  /// ORIGINAL Host header against 10.0.2.2 (the emulator's gateway to the
  /// PC) so the signature stays valid AND the server is reachable.
  Future<http.Response> _presignedRequest({
    required String method,
    required String presignedUrl,
    List<int>? body,
    String? contentType,
  }) async {
    final uri = _asStorageUri(presignedUrl);
    final signedHost =
        uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;

    // Unreachable-from-emulator host → connect to storageBridgeHost, keep Host.
    if (_needsEmulatorBridge(uri.host)) {
      final connectUri = uri.replace(host: ApiConfig.storageBridgeHost);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = method == 'PUT'
            ? await client.putUrl(connectUri)
            : await client.getUrl(connectUri);
        request.headers.set(HttpHeaders.hostHeader, signedHost);
        request.headers.set(HttpHeaders.acceptHeader, '*/*');
        if (contentType != null) {
          request.headers.set(HttpHeaders.contentTypeHeader, contentType);
        }
        if (body != null && body.isNotEmpty) {
          // MinIO (like AWS S3) rejects requests without Content-Length.
          request.contentLength = body.length;
          request.add(body);
        }
        final responseStream =
            await request.close().timeout(const Duration(seconds: 120));
        // Defense: package:http throws for statusCode < 100.
        final statusCode = responseStream.statusCode;
        if (statusCode < 100) {
          debugPrint('STORAGE: invalid HTTP status $statusCode');
          throw WorkspaceServiceException(currentL10n().errorServer);
        }
        final bytes = await responseStream
            .fold<BytesBuilder>(
              BytesBuilder(copy: false),
              (builder, chunk) => builder..add(chunk),
            )
            .then((builder) => builder.takeBytes());
        // HttpHeaders is not a Map — it has forEach(name, values).
        final responseHeaders = <String, String>{};
        responseStream.headers.forEach(
          (name, values) => responseHeaders[name] = values.join(','),
        );
        return http.Response.bytes(
          bytes,
          responseStream.statusCode,
          headers: responseHeaders,
        );
      } on SocketException {
        debugPrint('STORAGE: could not reach the storage bridge at port ${uri.port}');
        throw WorkspaceServiceException(friendlyNetworkError());
      } finally {
        client.close(force: true);
      }
    }

    // Reachable host — plain package:http request.
    if (method == 'PUT') {
      return _client
          .put(
            uri,
            headers: {'Content-Type': ?contentType},
            body: body,
          )
          .timeout(const Duration(seconds: 120));
    }
    return _client.get(uri).timeout(const Duration(seconds: 120));
  }

  /// How long a presigned transfer of [bytes] may take: two minutes, plus
  /// enough for a slow (64 KiB/s, ~0.5 Mbit/s) link to move the file. The
  /// old fixed two minutes failed any video larger than ~100 MB on a
  /// typical mobile uplink before it could finish.
  static Duration transferTimeoutFor(int bytes) =>
      Duration(seconds: 120 + bytes ~/ (64 * 1024));

  /// Streams [file] to a presigned upload URL without reading it into
  /// memory (videos can be up to 1 GB). Same request as
  /// [putPresignedBytes]: a PUT with the file's Content-Type and an exact
  /// Content-Length (MinIO, like S3, requires one). Aborted after
  /// [transferTimeoutFor] the file's size.
  Future<void> putPresignedFile({
    required String uploadUrl,
    required String mimeType,
    required File file,
  }) async {
    final length = await file.length();
    final timeout = transferTimeoutFor(length);
    final uri = _asStorageUri(uploadUrl);
    final int statusCode;
    final String body;

    if (_needsEmulatorBridge(uri.host)) {
      final signedHost = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      final connectUri = uri.replace(host: ApiConfig.storageBridgeHost);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      final watchdog = Timer(timeout, () => client.close(force: true));
      try {
        final request = await client.putUrl(connectUri);
        request.headers.set(HttpHeaders.hostHeader, signedHost);
        request.headers.set(HttpHeaders.acceptHeader, '*/*');
        request.headers.set(HttpHeaders.contentTypeHeader, mimeType);
        request.contentLength = length;
        await request.addStream(file.openRead());
        final response = await request.close();
        statusCode = response.statusCode;
        body = await response.transform(utf8.decoder).join();
      } on SocketException {
        debugPrint('STORAGE: could not reach the storage bridge at port ${uri.port}');
        throw WorkspaceServiceException(friendlyNetworkError());
      } on HttpException {
        throw WorkspaceServiceException(
          watchdog.isActive
              ? 'The upload was interrupted. Please try again.'
              : 'The upload took too long and was stopped.',
        );
      } finally {
        watchdog.cancel();
        client.close(force: true);
      }
    } else {
      final abort = Completer<void>();
      final watchdog = Timer(timeout, () {
        if (!abort.isCompleted) abort.complete();
      });
      try {
        final request = http.AbortableStreamedRequest(
          'PUT',
          uri,
          abortTrigger: abort.future,
        )
          ..headers['Content-Type'] = mimeType
          ..contentLength = length;
        final sending = _client.send(request);
        // Stream the file into the request body as the connection takes it.
        unawaited(request.sink
            .addStream(file.openRead())
            .then((_) => request.sink.close(), onError: (Object e) {
          request.sink.addError(e);
          request.sink.close();
        }));
        final response = await http.Response.fromStream(await sending);
        statusCode = response.statusCode;
        body = response.body;
      } on http.RequestAbortedException {
        throw WorkspaceServiceException(
          'The upload took too long and was stopped.',
        );
      } finally {
        watchdog.cancel();
      }
    }

    debugPrint('UPLOAD ASSET PUT STATUS: $statusCode ($length bytes, streamed)');
    if (statusCode < 200 || statusCode >= 300) {
      if (kDebugMode) debugPrint('UPLOAD ASSET PUT BODY: ${redactForLog(body)}');
      throw WorkspaceServiceException(currentL10n().errorUploadFailed,
          statusCode: statusCode);
    }
  }

  /// Streams a presigned download straight into [target] (written to a
  /// temporary sibling first, so a broken transfer never leaves a partial
  /// file that looks complete). Returns the number of bytes written.
  Future<int> downloadPresignedToFile({
    required String presignedUrl,
    required File target,
    int expectedBytes = 0,
    void Function(int received, int total)? onProgress,
  }) async {
    final uri = _asStorageUri(presignedUrl);
    final timeout = transferTimeoutFor(expectedBytes);
    final partial = File('${target.path}.part');
    var written = 0;

    // [length] is the response's Content-Length (-1 when not sent).
    Future<void> save(Stream<List<int>> data, int status, int? length) async {
      if (status < 200 || status >= 300) {
        debugPrint('STORAGE: download failed (HTTP $status)');
        throw WorkspaceServiceException(currentL10n().errorDownloadFailed,
            statusCode: status);
      }
      final total = expectedBytes > 0
          ? expectedBytes
          : (length != null && length > 0 ? length : 0);
      onProgress?.call(0, total);
      final sink = partial.openWrite();
      try {
        await for (final chunk in data) {
          sink.add(chunk);
          written += chunk.length;
          onProgress?.call(written, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (written == 0) {
        throw WorkspaceServiceException('Downloaded file is empty.');
      }
      await partial.rename(target.path);
    }

    try {
      if (_needsEmulatorBridge(uri.host)) {
        final signedHost = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 20);
        final watchdog = Timer(timeout, () => client.close(force: true));
        try {
          final request = await client
              .getUrl(uri.replace(host: ApiConfig.storageBridgeHost));
          request.headers.set(HttpHeaders.hostHeader, signedHost);
          request.headers.set(HttpHeaders.acceptHeader, '*/*');
          final response = await request.close();
          await save(response, response.statusCode, response.contentLength);
        } on SocketException {
          throw WorkspaceServiceException(
            'Could not reach the file server (${ApiConfig.storageBridgeHost}:${uri.port}).',
          );
        } on HttpException {
          throw WorkspaceServiceException(
            'The download was interrupted. Please try again.',
          );
        } finally {
          watchdog.cancel();
          client.close(force: true);
        }
      } else {
        final abort = Completer<void>();
        final watchdog = Timer(timeout, () {
          if (!abort.isCompleted) abort.complete();
        });
        try {
          final request = http.AbortableRequest(
            'GET',
            uri,
            abortTrigger: abort.future,
          );
          final response = await _client.send(request);
          await save(
            response.stream,
            response.statusCode,
            response.contentLength,
          );
        } on http.RequestAbortedException {
          throw WorkspaceServiceException(
            'The download took too long and was stopped.',
          );
        } finally {
          watchdog.cancel();
        }
      }
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
    debugPrint('FETCH PRESIGNED STATUS: 200 ($written bytes, streamed)');
    return written;
  }

  /// PUT raw bytes to a MinIO/S3 presigned upload URL.
  /// Chat uses the same transport as workspace/avatar uploads.
  Future<void> putPresignedBytes({
    required String uploadUrl,
    required String mimeType,
    required List<int> bytes,
  }) {
    return _putBytesToPresignedUrl(
      uploadUrl: uploadUrl,
      mimeType: mimeType,
      bytes: bytes,
    );
  }

  /// Downloads a presigned URL's bytes (same host-preserving transport as
  /// the upload). Used when the signed host is internal and the browser
  /// cannot reach it — the app fetches the file and opens it locally.
  Future<Uint8List> fetchPresignedBytes(String presignedUrl) async {
    final response = await _presignedRequest(
      method: 'GET',
      presignedUrl: presignedUrl,
    );
    debugPrint(
      'FETCH PRESIGNED STATUS: ${response.statusCode} '
      '(${response.bodyBytes.length} bytes)',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint('STORAGE: download failed (HTTP ${response.statusCode})');
      throw WorkspaceServiceException(currentL10n().errorDownloadFailed,
          statusCode: response.statusCode);
    }
    return response.bodyBytes;
  }

  /// Step 3 of the presigned flow: resolve the download URL.
  /// Handles BOTH response shapes:
  ///   workspace: GetAssetDownloadUrlResponse (flat fields)
  ///   avatar:    GetResponse { asset: {...}, download_url }
  Future<WorkspaceAssetDownload?> _requestAssetDownloadUrl({
    required String path,
    String? assetId,
    bool strict = false,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await _client
          .get(
            Uri.parse('$baseUrl$path'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      _debugResponse('GET ASSET URL', response);

      if (strict) {
        // Workspace downloads: surface the REAL server error (e.g. the
        // gateway's "rpc error ... connection refused" when a backend
        // microservice is down) instead of a generic "could not resolve".
        try {
          _ensureSuccess(response);
        } on WorkspaceServiceException catch (e) {
          throw WorkspaceServiceException(_friendlyFileServiceError(e.message));
        }
      } else if (response.statusCode < 200 || response.statusCode >= 300) {
        // Avatar path (soft): any failure just means "no photo".
        return null;
      }

      final decoded = _decodeMap(response);
      final nested = decoded['asset'];
      final nestedMap = nested is Map
          ? Map<String, dynamic>.from(nested)
          : const <String, dynamic>{};

      final url = decoded['download_url'] ??
          decoded['downloadUrl'] ??
          decoded['url'] ??
          nestedMap['download_url'] ??
          nestedMap['downloadUrl'];
      if (url == null) return null;
      final text = url.toString().trim();
      if (text.isEmpty) return null;

      final downloadInfo = WorkspaceAssetDownload(
        assetId: (decoded['asset_id'] ??
                decoded['assetId'] ??
                nestedMap['id'] ??
                assetId ??
                '')
            .toString(),
        url: _asStorageUri(text).toString(),
        fileName: (decoded['file_name'] ??
                decoded['fileName'] ??
                nestedMap['file_name'] ??
                nestedMap['original_filename'] ??
                '')
            .toString(),
        fileType: (decoded['file_type'] ??
                decoded['fileType'] ??
                nestedMap['mime_type'] ??
                nestedMap['file_type'] ??
                '')
            .toString(),
        sizeBytes: _asInt(decoded['size_bytes'] ??
            decoded['sizeBytes'] ??
            nestedMap['size_bytes']),
      );

      if (downloadInfo.assetId.isNotEmpty) {
        try {
          await _assetCacheDao.upsertAssetMetadata(
            AssetCacheRow(
              assetId: downloadInfo.assetId,
              fileName: downloadInfo.fileName.isNotEmpty
                  ? downloadInfo.fileName
                  : null,
              mimeType: downloadInfo.fileType.isNotEmpty
                  ? downloadInfo.fileType
                  : null,
              sizeBytes:
                  downloadInfo.sizeBytes > 0 ? downloadInfo.sizeBytes : null,
              downloadState: 'PENDING',
              fetchedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );
        } catch (_) {}
      }

      return downloadInfo;
    } on WorkspaceServiceException {
      if (strict) rethrow; // let the screen show the server's real error
      return null; // avatar path: "no photo" — soft
    } catch (e) {
      debugPrint('GET ASSET URL ERROR: $e');
      if (strict) {
        throw WorkspaceServiceException(currentL10n().errorDownloadFailed);
      }
      return null;
    }
  }

  /// Upload a WORKSPACE asset (task material, workspace cover, submission
  /// file). POST /api/v1/workspaces/{id}/assets/upload → PUT bytes.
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

    final mime = mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : mimeType.trim();

    // Gateway rejects anything outside the whitelist with 400.
    if (!allowedWorkspaceMimeTypes.contains(mime)) {
      throw WorkspaceServiceException(
        'Unsupported file type ($mime) for workspace files.',
      );
    }

    try {
      final presigned = await _requestPresignedUploadUrl(
        method: 'POST',
        path: '/api/v1/workspaces/$workspaceId/assets/upload',
        fileName: fileName.trim(),
        mimeType: mime,
        sizeBytes: bytes.length,
        label: 'UPLOAD ASSET URL',
      );

      await _putBytesToPresignedUrl(
        uploadUrl: presigned.uploadUrl,
        mimeType: mime,
        bytes: bytes,
      );

      return WorkspaceTaskMaterial(
        assetId: presigned.assetId,
        fileType: mime,
        fileName: fileName.trim(),
        sizeBytes: bytes.length,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPLOAD ASSET ERROR: $e');
      throw WorkspaceServiceException('Could not upload the file.');
    }
  }

  /// Upload the USER PHOTO with the exact same code path as workspace
  /// assets — PUT /api/v1/users/avatar → { asset_id, upload_url } → PUT
  /// bytes. Bind the returned asset id to the profile afterwards
  /// (PATCH /api/v1/users with profile_image_id).
  /// (If your AvatarService already does this, you can ignore this method —
  /// it exists to prove both flows share one implementation.)
  Future<WorkspaceTaskMaterial> uploadAvatarAsset({
    required String fileName,
    required String mimeType,
    required List<int> bytes,
  }) async {
    if (bytes.isEmpty) {
      throw WorkspaceServiceException('The file is empty.');
    }

    try {
      final presigned = await _requestPresignedUploadUrl(
        method: 'PUT',
        path: '/api/v1/users/avatar',
        fileName: fileName.trim(),
        mimeType: mimeType.trim().isEmpty
            ? 'application/octet-stream'
            : mimeType.trim(),
        sizeBytes: bytes.length,
        label: 'UPLOAD AVATAR URL',
      );

      await _putBytesToPresignedUrl(
        uploadUrl: presigned.uploadUrl,
        mimeType: mimeType.trim().isEmpty
            ? 'application/octet-stream'
            : mimeType.trim(),
        bytes: bytes,
      );

      return WorkspaceTaskMaterial(
        assetId: presigned.assetId,
        fileType: mimeType.trim(),
        fileName: fileName.trim(),
        sizeBytes: bytes.length,
      );
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('UPLOAD AVATAR ERROR: $e');
      throw WorkspaceServiceException('Could not upload the photo.');
    }
  }

  /// Full download info for a workspace asset (same idea as the avatar
  /// download-URL endpoint). Returns null when the asset can't be resolved.
  Future<WorkspaceAssetDownload?> getWorkspaceAssetDownload({
    required String workspaceId,
    required String assetId,
  }) async {
    if (workspaceId.trim().isEmpty || assetId.trim().isEmpty) return null;
    return _requestAssetDownloadUrl(
      path: '/api/v1/workspaces/$workspaceId/assets/$assetId',
      assetId: assetId,
      strict: true,
    );
  }

  /// Download URL for the CURRENT user's photo — GET /api/v1/users/avatar
  /// → { asset: {...}, download_url } (documented in "Get Download profile
  /// image URL", Step 1). No asset id needed — auth identifies the caller.
  Future<String?> getMyAvatarDownloadUrl() async {
    final info = await _requestAssetDownloadUrl(path: '/api/v1/users/avatar');
    return info?.url;
  }

  /// Download URL for a USER PHOTO by asset id using the same helper:
  /// GET /api/v1/users/avatar/url/{asset_id} → { asset, download_url }
  Future<String?> getAvatarDownloadUrl(String assetId) async {
    if (assetId.trim().isEmpty) return null;
    final info = await _requestAssetDownloadUrl(
      path: '/api/v1/users/avatar/url/${assetId.trim()}',
      assetId: assetId,
    );
    return info?.url;
  }

  /// Photo bytes for any user, or null when they have no photo (the caller
  /// shows the default image). Served by the shared [UserAvatarCache]:
  /// memory and disk first, one network fetch per photo, shared by
  /// concurrent callers.
  Future<Uint8List?> fetchUserAvatarBytes(String userId) =>
      UserAvatarCache.instance.photoFor(userId);

  /// The user's current profile photo id ('' when they have none), from
  /// GET /users/{id}. Throws when the server can't be reached or refuses, so
  /// callers can fall back to a cached id instead of assuming "no photo".
  Future<String> fetchProfileImageId(String userId) async {
    final headers = await _authHeaders();
    final response = await _client
        .get(
          Uri.parse('$baseUrl/api/v1/users/${userId.trim()}'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15));

    _debugResponse('GET USER AVATAR $userId', response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WorkspaceServiceException(
        friendlyHttpError(response.statusCode, _extractError(response)),
        statusCode: response.statusCode,
      );
    }

    final decoded = _decodeMap(response);
    final nested = decoded['user'];
    final map = nested is Map ? Map<String, dynamic>.from(nested) : decoded;

    return normalizeAssetId(
      map['profile_image_id'] ??
          map['profileImageId'] ??
          map['avatar_id'] ??
          map['avatarId'],
    );
  }

  Future<String?> getWorkspaceAssetDownloadUrl({
    required String workspaceId,
    required String assetId,
  }) async {
    return (await getWorkspaceAssetDownload(
      workspaceId: workspaceId,
      assetId: assetId,
    ))
        ?.url;
  }

  /// Converts a gateway-returned presigned URL into a Uri — and ONLY that:
  /// decodes '&amp;' (in case the gateway HTML-escaped the URL). The URL is
  /// never rewritten: a SigV4 presigned URL signs the Host header
  /// (X-Amz-SignedHeaders=host), so changing the host after signing is what
  /// makes MinIO answer 403. Internal hosts are handled by the transport in
  /// `_presignedRequest` (Host header kept, connection directed to
  /// 10.0.2.2), exactly like the profile-photo flow.
  Uri _asStorageUri(String url) {
    return Uri.parse(url.replaceAll('&amp;', '&'));
  }

  // ============================================================
  // TASK COMMENTS
  // GET    /api/v1/tasks/{id}/comments
  // POST   /api/v1/tasks/{id}/comments          { content }
  // PUT    /api/v1/task-comments/{id}           { content }
  // DELETE /api/v1/task-comments/{id}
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
      final items = list
          .whereType<Map>()
          .map(
            (e) => WorkspaceTaskComment.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();

      // A comment may sit on a later page — walk all pages so one is
      // never missed. Some gateways omit `has_more` entirely, so a full
      // page is also a hint to keep going (an extra empty page costs
      // nothing).
      final hasMore = decoded['has_more'] == true ||
          decoded['hasMore'] == true ||
          (list.length >= pageSize);
      if (hasMore && list.isNotEmpty) {
        try {
          final rest = await _listTaskCommentsAllPages(taskId, page + 1);
          items.addAll(rest);
        } catch (_) {
          // Best effort — return what we have.
        }
      }
      return items;
    } on WorkspaceServiceException {
      rethrow;
    } on http.ClientException {
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('LIST TASK COMMENTS ERROR: $e');
      throw WorkspaceServiceException('Could not load comments.');
    }
  }

  /// Walks the remaining comment pages (up to a sane cap) accumulating
  /// every comment, so comments deep in the list are still found.
  Future<List<WorkspaceTaskComment>> _listTaskCommentsAllPages(
    String taskId,
    int startPage,
  ) async {
    final headers = await _authHeaders();
    final all = <WorkspaceTaskComment>[];
    var page = startPage;
    for (var i = 0; i < 10; i++) {
      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/tasks/$taskId/comments'
              '?page=$page&page_size=50',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));
      _debugResponse('LIST TASK COMMENTS PAGE $page', response);
      _ensureSuccess(response);

      final decoded = _decodeMap(response);
      dynamic raw = decoded['comments'] ??
          decoded['task_comments'] ??
          decoded['data'];
      if (raw is Map) {
        raw = raw['comments'] ?? raw['data'];
      }
      final list = raw is List ? raw : const [];
      all.addAll(list
          .whereType<Map>()
          .map(
            (e) => WorkspaceTaskComment.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList());

      final hasMore = decoded['has_more'] == true || decoded['hasMore'] == true;
      if (!hasMore || list.isEmpty) break;
      page += 1;
    }
    return all;
  }

  Future<WorkspaceTaskComment> addTaskComment({
    required String taskId,
    required String content,
  }) async {
    try {
      final headers = await _authHeaders();

      final body = jsonEncode({
        'content': content.trim(),
      });
      if (kDebugMode) debugPrint('ADD TASK COMMENT REQUEST: ${redactForLog(body)}');

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/tasks/$taskId/comments'),
            headers: headers,
            body: body,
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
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
    WorkspaceTask task;
    if (nested is Map) {
      task = WorkspaceTask.fromJson(Map<String, dynamic>.from(nested));
    } else if (decoded.containsKey('id') || decoded.containsKey('title')) {
      task = WorkspaceTask.fromJson(decoded);
    } else if (fallback != null) {
      task = fallback;
    } else {
      task = WorkspaceTask.fromJson(decoded);
    }

    if (task.id.isNotEmpty) {
      if (task.deadline != null) {
        WorkspaceTask.cacheDeadline(task.id, task.deadline);
      } else {
        final cached = WorkspaceTask.getCachedDeadline(task.id);
        if (cached != null) {
          task = task.copyWith(deadline: cached);
        }
      }
    }
    return task;
  }

  // ============================================================
  // AUTH
  // ============================================================

  Future<Map<String, String>> _authHeaders() async {
    final accessToken = await _tokenStorage.getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      throw WorkspaceServiceException(currentL10n().errorSessionExpired);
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
      throw WorkspaceServiceException(currentL10n().errorNetwork);
    } catch (e) {
      debugPrint('$label ERROR: $e');
      throw WorkspaceServiceException('Request failed.');
    }
  }

  WorkspaceModel _parseWorkspace(http.Response response) {
    final decoded = _decodeMap(response);

    final nested = decoded['workspace'];
    final WorkspaceModel model = nested is Map<String, dynamic>
        ? WorkspaceModel.fromJson(nested)
        : WorkspaceModel.fromJson(decoded);

    // GetWorkspaceResponse carries caller_role next to workspace.
    final roleRaw = decoded['caller_role'] ??
        decoded['callerRole'] ??
        decoded['role'];
    if (roleRaw != null && roleRaw.toString().trim().isNotEmpty) {
      return model.copyWith(
        myRole: parseWorkspaceRole(roleRaw.toString()),
      );
    }
    return model;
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

  /// Translates the gateway's "rpc error" wording into a short,
  /// actionable message for the user. The gateway reaching its own
  /// microservice is a BACKEND availability problem — no app-side change
  /// can fix it, so say so instead of dumping gRPC internals.
  String _friendlyFileServiceError(String message) {
    final m = message.toLowerCase();
    if (m.contains('unavailable') ||
        m.contains('connection refused') ||
        m.contains('connect: connection')) {
      return 'The file service is not running: the gateway could not reach '
          'its workspaces/assets backend (connection refused). '
          'Start your backend services and try again.';
    }
    if (m.contains('deadline') || m.contains('timeout')) {
      return 'The file service took too long to respond. Try again.';
    }
    return message;
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final raw = _extractError(response);
      throw WorkspaceServiceException(
        friendlyHttpError(response.statusCode, raw),
        statusCode: response.statusCode,
        serverMessage: raw,
      );
    }
  }

  void _debugResponse(String operation, http.Response response) {
    debugPrint('$operation STATUS: ${response.statusCode}');
    // Bodies carry personal data and presigned URLs: debug builds only.
    if (kDebugMode) {
      debugPrint('$operation BODY: ${redactForLog(_printableBody(response))}');
    }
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

    final looksLikeImage = bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xD8) ||
            (bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50) ||
            (bytes.length >= 4 &&
                bytes[0] == 0x52 &&
                bytes[1] == 0x49 &&
                bytes[2] == 0x46 &&
                bytes[3] == 0x46) ||
            (bytes.length >= 3 &&
                bytes[0] == 0x47 &&
                bytes[1] == 0x49 &&
                bytes[2] == 0x46));
    final isImage = contentType.contains('image/') || looksLikeImage;
    final isBinary = isImage ||
        contentType.contains('octet-stream') ||
        contentType.contains('gzip') ||
        contentType.contains('protobuf') ||
        contentType.contains('minio') ||
        _looksBinary(bytes);

    if (isBinary) {
      return '<${contentType.isEmpty ? 'binary' : contentType} ${bytes.length} bytes>';
    }

    final body = response.body;
    if (body.length > 2000) {
      return '${body.substring(0, 2000)}… (${body.length} chars)';
    }
    return body;
  }

  void dispose() {
    _client.close();
  }
}

/// One HTTP connection pool for every default [WorkspaceService]: each
/// screen creates (and on dispose closes) its own service, which used to
/// mean new TCP + TLS connections on every screen visit. Closing a service
/// leaves this shared pool open; requests behave exactly as before.
class _SharedHttpClient extends http.BaseClient {
  _SharedHttpClient._();

  static final _SharedHttpClient instance = _SharedHttpClient._();
  final http.Client _pool = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _pool.send(request);

  @override
  void close() {
    // Shared across services: never closed by one of them.
  }
}

/// Kept so older screens that still construct LocalWorkspaceService compile.
class LocalWorkspaceService extends WorkspaceService {
  LocalWorkspaceService({super.client});
}

/// Result of step 1 of the presigned flow
/// (GetUploadUrlResponse: { asset_id, upload_url, expires_at }).
class _PresignedUploadUrl {
  final String assetId;
  final String uploadUrl;

  const _PresignedUploadUrl({
    required this.assetId,
    required this.uploadUrl,
  });
}
