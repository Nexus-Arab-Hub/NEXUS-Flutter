import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../config/api_config.dart';
import 'auth_session.dart';
import 'token_storage.dart';
import '../utils/log_redaction.dart';

// ============================================================
// EXCEPTION
// ============================================================

class AvatarServiceException implements Exception {
  final String message;

  AvatarServiceException(this.message);

  @override
  String toString() => message;
}

// ============================================================
// MODELS
// ============================================================

class UploadUrlInfo {
  final String assetId;
  final String uploadUrl;
  final DateTime? expiresAt;

  UploadUrlInfo({
    required this.assetId,
    required this.uploadUrl,
    required this.expiresAt,
  });

  factory UploadUrlInfo.fromJson(Map<String, dynamic> json) {
    return UploadUrlInfo(
      assetId: (json['asset_id'] ?? '').toString(),
      uploadUrl: (json['upload_url'] ?? '').toString(),
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'].toString())
          : null,
    );
  }
}

class AssetDownloadInfo {
  final String assetId;
  final String status;
  final String downloadUrl;

  AssetDownloadInfo({
    required this.assetId,
    required this.status,
    required this.downloadUrl,
  });

  // The backend returns full proto-style enum values such as
  // "ASSET_STATUS_READY", "ASSET_STATUS_PROCESSING", or
  // "ASSET_STATUS_FAILED" — never the bare word "READY". The previous
  // `status.toUpperCase() == 'READY'` check could never match, so the app
  // always believed the asset was "not ready" even after the backend
  // finished processing it. Matching on the enum suffix fixes that while
  // staying resilient if the backend ever changes the exact prefix.
  bool get isReady => status.toUpperCase().endsWith('READY');

  bool get isFailed => status.toUpperCase().endsWith('FAILED');

  bool get isProcessing => status.toUpperCase().endsWith('PROCESSING');

  factory AssetDownloadInfo.fromJson(Map<String, dynamic> json) {
    final asset = json['asset'] as Map<String, dynamic>? ?? {};

    return AssetDownloadInfo(
      assetId: (asset['id'] ?? '').toString(),
      status: (asset['status'] ?? '').toString(),
      downloadUrl: (json['download_url'] ?? '').toString(),
    );
  }
}

// ============================================================
// AVATAR SERVICE
// ============================================================

class AvatarService {
  static const String baseUrl = ApiConfig.httpBaseUrl;

  final http.Client _client;

  final TokenStorage _tokenStorage = TokenStorage();

  // Separate client for MinIO presigned URLs.
  //
  // IMPORTANT:
  // The presigned URL must remain exactly as returned by the backend.
  // Its host is usually:
  //
  //     minio-service:9000
  //
  // because the Host is part of the AWS Signature V4 calculation.
  //
  // We therefore keep the original URI/Host but redirect the actual
  // TCP connection to 10.0.2.2 from the Android emulator.

  late final http.Client _minioClient = _createMinioClient();

  /// Presigned URLs on a public host (e.g. the ngrok tunnel's
  /// /media-uploads/...) are requested directly.
  late final http.Client _storageClient = http.Client();

  /// Only Docker-internal / loopback hosts (as signed by a local backend)
  /// are bridged to [ApiConfig.storageBridgeHost]; the same rule as
  /// WorkspaceService. Bridging every URL sent public uploads to an
  /// address that no longer answers ("Could not upload the image.").
  static bool needsStorageBridge(String host) =>
      host == 'minio-service' ||
      host == 'minio' ||
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == 'host.docker.internal';

  http.Client _clientForStorage(Uri uri) =>
      needsStorageBridge(uri.host) ? _minioClient : _storageClient;

  AvatarService({
    http.Client? client,
  }) : _client = client ?? AuthenticatedClient();

  // ============================================================
  // CREATE MINIO CLIENT
  // ============================================================

  static http.Client _createMinioClient() {
    final httpClient = HttpClient();

    httpClient.connectionFactory = (
      Uri uri,
      String? proxyHost,
      int? proxyPort,
    ) {
      // IMPORTANT:
      // Socket.startConnect returns:
      //
      // Future<ConnectionTask<Socket>>
      //
      // which is exactly what HttpClient.connectionFactory expects.
      //
      // We connect physically to 10.0.2.2 while keeping the original
      // URI host (minio-service:9000) for the signed request.

      return Socket.startConnect(
        _minioDevHost,
        uri.port,
      );
    };

    return IOClient(httpClient);
  }

  // ============================================================
  // STEP 1: REQUEST A PRESIGNED UPLOAD URL
  // ============================================================

  Future<UploadUrlInfo> requestUploadUrl({
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    String? checksumMd5,
  }) async {
    try {
      final headers = await _authHeaders();

      final Map<String, dynamic> body = {
        'file_name': fileName,
        'mime_type': mimeType,
        'size_bytes': sizeBytes,
        'checksum_md5': ?checksumMd5,
      };

      final response = await _client
          .put(
            Uri.parse('$baseUrl/api/v1/users/avatar'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      _debugResponse(
        'REQUEST UPLOAD URL',
        response,
      );

      _ensureSuccess(response);

      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw AvatarServiceException(
          'Invalid upload URL response from the server.',
        );
      }

      // DO NOT modify the upload URL.
      //
      // Keep the exact URL returned by the backend because its
      // signature depends on the original host.

      return UploadUrlInfo.fromJson(decoded);
    } on AvatarServiceException {
      rethrow;
    } on http.ClientException {
      throw AvatarServiceException(
        'Could not connect to the server.',
      );
    } on FormatException {
      throw AvatarServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      debugPrint(
        'REQUEST UPLOAD URL ERROR: $e',
      );

      throw AvatarServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // STEP 2: UPLOAD RAW BYTES DIRECTLY TO MINIO
  // ============================================================

  Future<void> uploadFileToStorage({
    required String uploadUrl,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    try {
      // IMPORTANT:
      //
      // We use the custom MinIO client here.
      //
      // The URI stays exactly as returned by the backend:
      //
      // http://minio-service:9000/...
      //
      // but the actual TCP connection goes to:
      //
      // 10.0.2.2:9000
      //
      // This preserves the Host used in the presigned signature.

      final uri = Uri.parse(uploadUrl);
      final response = await _clientForStorage(uri)
          .put(
            uri,
            headers: {
              'Content-Type': mimeType,
            },
            body: bytes,
          )
          .timeout(
            const Duration(seconds: 60),
          );

      _debugResponse(
        'UPLOAD TO STORAGE',
        response,
      );

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AvatarServiceException(
          'Failed to upload the image to storage '
          '(status ${response.statusCode}).',
        );
      }
    } on AvatarServiceException {
      rethrow;
    } on http.ClientException {
      throw AvatarServiceException(
        'Could not upload the image.',
      );
    } catch (e) {
      debugPrint(
        'UPLOAD TO STORAGE ERROR: $e',
      );

      throw AvatarServiceException(
        'Could not upload the image.',
      );
    }
  }

  // ============================================================
  // STEP 3: RESOLVE AN ASSET INTO A DOWNLOAD URL
  // ============================================================

  Future<AssetDownloadInfo> getDownloadUrl(
    String assetId,
  ) async {
    try {
      final headers = await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/users/avatar/url/$assetId',
            ),
            headers: headers,
          )
          .timeout(
            const Duration(seconds: 15),
          );

      _debugResponse(
        'GET DOWNLOAD URL',
        response,
      );

      _ensureSuccess(response);

      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw AvatarServiceException(
          'Invalid asset response from the server.',
        );
      }

      // Keep the signed URL exactly as returned by the backend.

      return AssetDownloadInfo.fromJson(decoded);
    } on AvatarServiceException {
      rethrow;
    } on http.ClientException {
      throw AvatarServiceException(
        'Could not connect to the server.',
      );
    } on FormatException {
      throw AvatarServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      debugPrint(
        'GET DOWNLOAD URL ERROR: $e',
      );

      throw AvatarServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // DOWNLOAD RAW BYTES FOR A DOWNLOAD URL
  // ============================================================

  Future<Uint8List> downloadAssetBytes(
    String downloadUrl,
  ) async {
    try {
      // Use the custom MinIO client so the physical connection
      // goes to 10.0.2.2 while the signed Host remains unchanged.

      final uri = Uri.parse(downloadUrl);
      final response = await _clientForStorage(uri)
          .get(
            uri,
          )
          .timeout(
            const Duration(seconds: 30),
          );

      _debugResponse(
        'DOWNLOAD ASSET BYTES',
        response,
      );

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AvatarServiceException(
          'Failed to download the image '
          '(status ${response.statusCode}).',
        );
      }

      return response.bodyBytes;
    } on AvatarServiceException {
      rethrow;
    } catch (e) {
      debugPrint(
        'DOWNLOAD ASSET BYTES ERROR: $e',
      );

      throw AvatarServiceException(
        'Could not download the image.',
      );
    }
  }

  // ============================================================
  // CONVENIENCE: FULL UPLOAD FLOW
  // ============================================================

  Future<String> uploadProfileImage({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (fileName.trim().isEmpty) {
      throw AvatarServiceException(
        'A file name is required to upload the image.',
      );
    }

    final checksum = md5.convert(bytes).toString();

    final uploadInfo = await requestUploadUrl(
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: bytes.length,
      checksumMd5: checksum,
    );

    if (uploadInfo.uploadUrl.isEmpty ||
        uploadInfo.assetId.isEmpty) {
      throw AvatarServiceException(
        'Server did not return a valid upload URL.',
      );
    }

    await uploadFileToStorage(
      uploadUrl: uploadInfo.uploadUrl,
      bytes: bytes,
      mimeType: mimeType,
    );

    return uploadInfo.assetId;
  }

  // ============================================================
  // AUTH HEADERS
  // ============================================================

  Future<Map<String, String>> _authHeaders() async {
    final accessToken =
        await _tokenStorage.getAccessToken();

    if (accessToken == null ||
        accessToken.isEmpty) {
      throw AvatarServiceException(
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

  String _extractError(
    http.Response response,
  ) {
    try {
      if (response.body.isEmpty) {
        return 'Request failed (${response.statusCode})';
      }

      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];

        if (error != null &&
            error.toString().isNotEmpty) {
          return error.toString();
        }

        final message = decoded['message'];

        if (message != null &&
            message.toString().isNotEmpty) {
          return message.toString();
        }
      }
    } catch (_) {
      // Ignore JSON parsing errors.
    }

    return 'Request failed (${response.statusCode})';
  }

  void _ensureSuccess(
    http.Response response,
  ) {
    if (response.statusCode < 200 ||
        response.statusCode >= 300) {
      throw AvatarServiceException(
        _extractError(response),
      );
    }
  }

  void _debugResponse(
    String operation,
    http.Response response,
  ) {
    debugPrint(
      '$operation STATUS: ${response.statusCode}',
    );

    // Bodies carry presigned URLs and personal data: debug builds only.
    if (kDebugMode) {
      debugPrint(
        '$operation BODY: ${redactForLog(_printableBody(response))}',
      );
    }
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
        contentType.contains('application/octet-stream') ||
        contentType.contains('application/pdf');

    if (isBinary) {
      return '<binary ${bytes.length} bytes, type=${contentType.isEmpty ? "unknown" : contentType}>';
    }

    try {
      return utf8.decode(bytes);
    } catch (_) {
      return response.body;
    }
  }

  // ============================================================
  // MINIO DEV HOST
  // ============================================================

  // Android Emulator alias for the Windows PC.
  //
  // Backend:
  //     localhost:8080
  //
  // MinIO:
  //     localhost:9000
  //
  // Android emulator reaches Windows host through:
  //     10.0.2.2

  static const String _minioDevHost = ApiConfig.storageBridgeHost;

  // ============================================================
  // DISPOSE
  // ============================================================

  void dispose() {
    _client.close();
    _minioClient.close();
    _storageClient.close();
  }
}