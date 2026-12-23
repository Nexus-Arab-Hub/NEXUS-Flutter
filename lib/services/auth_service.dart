import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:jwt_decoder/jwt_decoder.dart';

import '../config/api_config.dart';
import '../local_storage/app_database.dart';
import 'token_storage.dart';
import 'chat_draft_store.dart';
import 'voice_draft_store.dart';
import 'chat_list_marks.dart';
import 'chat_service.dart';
import 'notification_service.dart';
import 'push_notification_service.dart';
import 'user_service.dart';

class AuthServiceException implements Exception {
  final String message;

  /// HTTP status of the failed request; null when no response arrived.
  final int? statusCode;

  /// When the server says to wait before retrying (HTTP 429 `Retry-After`
  /// header or `retry_after` field from the gateway's rate limiter).
  final Duration? retryAfter;

  /// No response at all (offline, DNS, timeout).
  final bool isConnectionError;

  AuthServiceException(
    this.message, {
    this.statusCode,
    this.retryAfter,
    this.isConnectionError = false,
  });

  @override
  String toString() => message;
}

/// The refresh token is definitively unusable (missing, expired, revoked or
/// unknown to the server). Stored tokens have been cleared; the user must
/// log in again.
class SessionExpiredException extends AuthServiceException {
  SessionExpiredException(super.message);
}

/// The refresh could not complete for a transient reason (network failure,
/// timeout, 5xx). Stored tokens are kept so a later attempt can succeed.
class AuthTemporaryException extends AuthServiceException {
  AuthTemporaryException(super.message);
}

// ============================================================
// AUTH TOKENS
// ============================================================

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  final String userId;

  AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.userId,
  });
}

// ============================================================
// AUTH SERVICE
// ============================================================

class AuthService {
  static const String baseUrl = ApiConfig.httpBaseUrl;

  final http.Client _client;

  final TokenStorage _tokenStorage = TokenStorage();

  AuthService({
    http.Client? client,
  }) : _client = client ?? http.Client();

  // ============================================================
  // LOGIN
  // ============================================================

  Future<void> login({
    String? email,
    String? phone,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final Map<String, dynamic> body = {};

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/auth/login'),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      debugPrint(
        'LOGIN STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode >= 200 &&
          response.statusCode < 300) {
        return;
      }

      throw _failure(response);
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
        isConnectionError: true,
      );
    }
  }

  // ============================================================
  // VERIFY OTP
  //
  // Used for:
  // - LOGIN
  // - REGISTER
  //
  // This method expects the backend to return:
  // access_token
  // refresh_token
  // ============================================================

  Future<AuthTokens> verifyOtp({
    String? email,
    String? phone,
    required String otp,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final Map<String, dynamic> body = {
        'otp': otp,
      };

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      final response = await _client
          .post(
            Uri.parse(
              '$baseUrl/api/v1/auth/verify-otp',
            ),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      debugPrint(
        'VERIFY OTP STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw _failure(response);
      }

      final Map<String, dynamic> data =
          jsonDecode(response.body)
              as Map<String, dynamic>;

      final accessToken =
          data['access_token'] as String?;

      final refreshToken =
          data['refresh_token'] as String?;

      if (accessToken == null ||
          accessToken.isEmpty ||
          refreshToken == null ||
          refreshToken.isEmpty) {
        throw AuthServiceException(
          'Server did not return authentication tokens.',
        );
      }

      await _tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );

      debugPrint(
        'TOKENS SAVED SUCCESSFULLY',
      );

      final decodedToken =
          JwtDecoder.decode(accessToken);

      final userId =
          decodedToken['sub'] as String?;

      if (userId == null || userId.isEmpty) {
        throw AuthServiceException(
          'User ID was not found in the access token.',
        );
      }

      debugPrint(
        'USER ID FROM JWT: $userId',
      );

      return AuthTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        userId: userId,
      );
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
        isConnectionError: true,
      );
    }
  }
    // ============================================================
  // REFRESH TOKEN
  //
  // Backend:
  //
  // POST /api/v1/auth/refresh
  //
  // Uses the stored refresh token to obtain a new access +
  // refresh token pair, without requiring the user to log in
  // again. Called automatically at app startup (and can also
  // be called from an HTTP interceptor later if you add one) when
  // the current access token has expired.
  // ============================================================

  Future<AuthTokens> refreshToken() async {
    try {
      final storedRefreshToken = await _tokenStorage.getRefreshToken();

      if (storedRefreshToken == null || storedRefreshToken.isEmpty) {
        throw SessionExpiredException('No refresh token available.');
      }

      final response = await _client
          .post(
            Uri.parse('$baseUrl/api/v1/auth/refresh'),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refresh_token': storedRefreshToken}),
          )
          .timeout(const Duration(seconds: 15));

      debugPrint('REFRESH STATUS: ${response.statusCode}');
      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (isSessionEndingRefreshStatus(response.statusCode)) {
        // Refresh token itself is invalid/expired/unknown — the user must
        // log in again. Clear whatever tokens remain.
        await _clearSessionState();
        throw SessionExpiredException(_extractError(response));
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        // 5xx / gateway errors are transient: keep the stored tokens so the
        // next attempt can still succeed instead of forcing a logout.
        throw AuthTemporaryException(_extractError(response));
      }

      final Map<String, dynamic> data =
          jsonDecode(response.body) as Map<String, dynamic>;

      final newAccessToken = data['access_token'] as String?;
      final newRefreshToken = data['refresh_token'] as String?;

      if (newAccessToken == null || newRefreshToken == null) {
        // The server already rotated (revoked) the old refresh token, so
        // the stored pair can no longer be used.
        await _clearSessionState();
        throw SessionExpiredException(
          'Server did not return refreshed authentication tokens.',
        );
      }

      await _tokenStorage.saveTokens(
        accessToken: newAccessToken,
        refreshToken: newRefreshToken,
      );

      final decodedToken = JwtDecoder.decode(newAccessToken);
      final userId = decodedToken['sub'] as String?;

      if (userId == null || userId.isEmpty) {
        await _clearSessionState();
        throw SessionExpiredException(
          'User ID was not found in the refreshed access token.',
        );
      }

      debugPrint('TOKEN REFRESHED SUCCESSFULLY');

      return AuthTokens(
        accessToken: newAccessToken,
        refreshToken: newRefreshToken,
        userId: userId,
      );
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      // Network failure / timeout: transient, tokens are kept.
      throw AuthTemporaryException('Could not connect to the server.');
    }
  }

  /// Refresh responses that mean the session is over (backend contract:
  /// 400 empty token, 401 expired/revoked, 404 unknown token).
  static bool isSessionEndingRefreshStatus(int statusCode) =>
      statusCode == 400 || statusCode == 401 || statusCode == 404;

  Future<void> _clearSessionState() async {
    ChatDraftStore.clearMemory();
    VoiceDraftStore.clearMemory();
    ChatListMarks.clearMemory();
    await _tokenStorage.clearTokens();
    ChatService.clearAllCachedIdentities();
    PrivacySettingsStore.clear();
  }
  // ============================================================
  // DELETE ACCOUNT
  //
  // Starts the deletion process.
  //
  // Requires:
  // Authorization: Bearer ACCESS_TOKEN
  //
  // Backend sends an OTP.
  // The account is NOT deleted yet.
  // ============================================================

  Future<void> deleteAccount({
    String? email,
    String? phone,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final accessToken =
          await _tokenStorage.getAccessToken();

      if (accessToken == null ||
          accessToken.isEmpty) {
        throw AuthServiceException(
          'Authentication token was not found. Please login again.',
        );
      }

      final Map<String, dynamic> body = {};

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      final request = http.Request(
        'DELETE',
        Uri.parse(
          '$baseUrl/api/v1/users/',
        ),
      );

      request.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      });

      request.body = jsonEncode(body);

      final streamedResponse =
          await _client
              .send(request)
              .timeout(
                const Duration(seconds: 15),
              );

      final response =
          await http.Response.fromStream(
        streamedResponse,
      );

      debugPrint(
        'DELETE ACCOUNT STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AuthServiceException(
          _extractError(response),
        );
      }

      // IMPORTANT:
      // Account is not deleted yet.
      // Backend only sent the OTP.
      //
      // DO NOT clear tokens here.
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // VERIFY DELETE OTP
  //
  // Confirms the account deletion.
  //
  // Backend does NOT return new tokens.
  //
  // After success:
  // - Account is deleted/deactivated
  // - Clear local tokens
  // ============================================================

  Future<void> verifyDeleteOtp({
    String? email,
    String? phone,
    required String otp,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final Map<String, dynamic> body = {
        'otp': otp,
      };

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      final response = await _client
          .post(
            Uri.parse(
              '$baseUrl/api/v1/auth/verify-otp',
            ),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      debugPrint(
        'VERIFY DELETE OTP STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AuthServiceException(
          _extractError(response),
        );
      }

      // Same local teardown as logout: the deleted account's socket,
      // notifications, database handle and caches must not survive.
      // The backend drops every device row of a soft-deleted account, and
      // the token is no longer usable, so push state is only cleared locally.
      await _tearDownLocalSession(unregisterPush: false);

      debugPrint(
        'ACCOUNT DELETED — LOCAL SESSION TORN DOWN',
      );
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // RESTORE ACCOUNT
  //
  // IMPORTANT:
  //
  // This endpoint MUST NOT require an access token.
  //
  // User has already deleted/deactivated the account,
  // so they may not have a valid access token anymore.
  //
  // This request ONLY starts the restore process
  // and asks backend to send an OTP.
  // ============================================================

  Future<void> restoreAccount({
    String? email,
    String? phone,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final Map<String, dynamic> body = {};

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      // NO Authorization header here.
      //
      // Restore must be accessible while the user
      // is logged out.

      final response = await _client
          .post(
            Uri.parse(
              '$baseUrl/api/v1/users/restore',
            ),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      debugPrint(
        'RESTORE ACCOUNT STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AuthServiceException(
          _extractError(response),
        );
      }

      // Backend should have sent the restore OTP.
      //
      // Tokens are NOT saved here because the OTP
      // has not been verified yet.
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // VERIFY RESTORE OTP
  //
  // This is the second step of restore.
  //
  // Flow:
  //
  // restoreAccount()
  //       ↓
  // backend sends OTP
  //       ↓
  // verifyRestoreOtp()
  //       ↓
  // backend restores account
  //       ↓
  // backend returns access + refresh tokens
  //       ↓
  // save tokens locally
  // ============================================================

  Future<AuthTokens> verifyRestoreOtp({
    String? email,
    String? phone,
    required String otp,
  }) async {
    if (email == null && phone == null) {
      throw AuthServiceException(
        'Please provide an email or phone number.',
      );
    }

    if (email != null && phone != null) {
      throw AuthServiceException(
        'Provide either email or phone, not both.',
      );
    }

    try {
      final Map<String, dynamic> body = {
        'otp': otp,
      };

      if (email != null) {
        body['email'] = email;
      } else {
        body['phone'] = phone;
      }

      // IMPORTANT:
      // No Authorization header.
      //
      // The user is restoring an account and may have
      // no valid access token.

      final response = await _client
          .post(
            Uri.parse(
              '$baseUrl/api/v1/auth/verify-otp',
            ),
            headers: {
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      debugPrint(
        'VERIFY RESTORE OTP STATUS: ${response.statusCode}',
      );

      // Response body not logged: it contains live access/refresh
      // tokens (credential-leak fix).

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw AuthServiceException(
          _extractError(response),
        );
      }

      final Map<String, dynamic> data =
          jsonDecode(response.body)
              as Map<String, dynamic>;

      final accessToken =
          data['access_token'] as String?;

      final refreshToken =
          data['refresh_token'] as String?;

      if (accessToken == null ||
          accessToken.isEmpty ||
          refreshToken == null ||
          refreshToken.isEmpty) {
        throw AuthServiceException(
          'Server did not return authentication tokens after restoring the account.',
        );
      }

      // Save the new tokens.
      await _tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );

      debugPrint(
        'RESTORE TOKENS SAVED SUCCESSFULLY',
      );

      final decodedToken =
          JwtDecoder.decode(accessToken);

      final userId =
          decodedToken['sub'] as String?;

      if (userId == null || userId.isEmpty) {
        throw AuthServiceException(
          'User ID was not found in the access token.',
        );
      }

      debugPrint(
        'RESTORED USER ID: $userId',
      );

      return AuthTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        userId: userId,
      );
    } catch (e) {
      if (e is AuthServiceException) {
        rethrow;
      }

      throw AuthServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ============================================================
  // LOGOUT
  //
  // Purely local — there's no backend endpoint for logout since
  // the server doesn't track sessions beyond issuing JWTs. This
  // just clears the locally stored access/refresh tokens so the
  // app treats the user as signed out.
  // ============================================================

  Future<void> logout() async {
    await _tearDownLocalSession();
    debugPrint('LOGGED OUT — SERVICE RESET, DB CLOSED, TOKENS CLEARED');
  }

  /// Local session teardown shared by logout and account deletion.
  Future<void> _tearDownLocalSession({bool unregisterPush = true}) async {
    // 0. Remove this device's push registration while the access token is
    //    still valid (must happen before the tokens are cleared below).
    if (unregisterPush) {
      await PushNotificationService.instance.onSigningOut();
    } else {
      await PushNotificationService.instance.clearLocalState();
    }
    // 1. Explicit teardown barrier for the shared ChatService & socket
    await ChatService.resetShared();
    // 2. Clear all local notifications and in-memory notification state
    await NotificationService.instance.reset();
    // 3. Close local database connection without wiping persistent chat state
    await AppDatabase.instance.close();
    // 4. Forget drafts in memory, then the stored tokens
    ChatDraftStore.clearMemory();
    VoiceDraftStore.clearMemory();
    ChatListMarks.clearMemory();
    await _tokenStorage.clearTokens();
    // 5. Clear in-memory identity, profile & privacy caches
    ChatService.clearAllCachedIdentities();
    PrivacySettingsStore.clear();
    CurrentUserProfileStore.clear();
  }

  /// The backend's error for [response], with its status and, for the
  /// gateway's rate limiter (429), how long to wait.
  AuthServiceException _failure(http.Response response) {
    Duration? retryAfter;
    final header = int.tryParse(
      (response.headers['retry-after'] ?? '').trim(),
    );
    if (header != null && header >= 0) {
      retryAfter = Duration(seconds: header);
    } else {
      try {
        final data = jsonDecode(response.body);
        final field = data is Map ? data['retry_after'] : null;
        if (field is num && field >= 0) {
          retryAfter = Duration(seconds: field.toInt());
        }
      } catch (_) {}
    }
    return AuthServiceException(
      _extractError(response),
      statusCode: response.statusCode,
      retryAfter: retryAfter,
    );
  }

  // ============================================================
  // EXTRACT BACKEND ERROR
  // ============================================================

  String _extractError(
    http.Response response,
  ) {
    try {
      final data = jsonDecode(response.body);

      if (data is Map<String, dynamic>) {
        if (data['error'] != null) {
          return data['error'].toString();
        }

        if (data['message'] != null) {
          return data['message'].toString();
        }
      }
    } catch (_) {
      // Ignore JSON parsing errors.
    }

    return 'Request failed (${response.statusCode})';
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  void dispose() {
    _client.close();
  }
}