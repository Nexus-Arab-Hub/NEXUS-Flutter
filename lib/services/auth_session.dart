import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:jwt_decoder/jwt_decoder.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'token_storage.dart';

/// Outcome of one access-token refresh attempt.
enum RefreshResult {
  /// A new access/refresh pair was stored.
  refreshed,

  /// The refresh token is definitively unusable; tokens were cleared and the
  /// user must log in again.
  sessionExpired,

  /// Network failure, timeout or 5xx; tokens were kept.
  temporaryFailure,
}

/// Performs the actual refresh call. Throws [SessionExpiredException] when
/// the session is over; any other error is treated as transient.
typedef TokenRefresher = Future<void> Function();

/// App-wide access-token refresh coordinator.
///
/// The backend rotates refresh tokens on every use (`RefreshToken` revokes
/// the old one before issuing a new pair), so every caller — REST services,
/// the chat socket and the launch gate — must share ONE in-flight refresh.
/// A second, concurrent refresh would present the just-revoked token, fail
/// with 401 and clear the stored session.
class AuthSession {
  /// [_refresher] replaces the real refresh call and [clock] the current
  /// time (both used by tests).
  AuthSession([
    this._refresher,
    this.failureCooldown = defaultFailureCooldown,
    DateTime Function()? clock,
  ]) : _clock = clock ?? DateTime.now;

  static final AuthSession instance = AuthSession();

  /// After a transient refresh failure, further refresh() calls within this
  /// window fail at once instead of calling the server. Without it every
  /// 401 starts a new refresh, so a refresh endpoint that keeps failing
  /// (e.g. answering 500 for an unknown token) is hit in a tight loop.
  static const Duration defaultFailureCooldown = Duration(seconds: 30);

  final TokenRefresher? _refresher;
  final Duration failureCooldown;
  final DateTime Function() _clock;
  DateTime? _lastTransientFailure;
  Future<RefreshResult>? _inFlight;
  final StreamController<void> _sessionExpired =
      StreamController<void>.broadcast();

  /// Fires once per refresh that ends the session, so the app shell can
  /// tear down and return to the login screen.
  Stream<void> get onSessionExpired => _sessionExpired.stream;

  /// Single-flight refresh: concurrent callers share one attempt.
  Future<RefreshResult> refresh() {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final lastFailure = _lastTransientFailure;
    if (lastFailure != null &&
        _clock().difference(lastFailure) < failureCooldown) {
      return Future.value(RefreshResult.temporaryFailure);
    }

    final attempt = _performRefresh();
    _inFlight = attempt;
    attempt.whenComplete(() {
      if (identical(_inFlight, attempt)) _inFlight = null;
    });
    return attempt;
  }

  Future<RefreshResult> _performRefresh() async {
    try {
      final refresher = _refresher;
      if (refresher != null) {
        await refresher();
      } else {
        final authService = AuthService();
        try {
          await authService.refreshToken();
        } finally {
          authService.dispose();
        }
      }
      _lastTransientFailure = null;
      return RefreshResult.refreshed;
    } on SessionExpiredException {
      _lastTransientFailure = null;
      _sessionExpired.add(null);
      return RefreshResult.sessionExpired;
    } catch (e) {
      debugPrint('AUTH_SESSION: refresh failed transiently: $e');
      _lastTransientFailure = _clock();
      return RefreshResult.temporaryFailure;
    }
  }
}

/// [http.Client] for authenticated calls to the NEXUS REST API.
///
/// On a 401 from the API it refreshes the access token once through
/// [AuthSession] and replays the request with the new bearer token. Requests
/// to any other origin (MinIO presigned URLs, external hosts) are passed
/// through untouched and never carry an Authorization header.
class AuthenticatedClient extends http.BaseClient {
  AuthenticatedClient({
    http.Client? inner,
    AuthSession? session,
    TokenStorage? tokenStorage,
    Uri? apiBaseUri,
  })  : _inner = inner ?? http.Client(),
        _session = session ?? AuthSession.instance,
        _tokenStorage = tokenStorage ?? TokenStorage(),
        _apiBase = apiBaseUri ?? Uri.parse(ApiConfig.httpBaseUrl);

  final http.Client _inner;
  final AuthSession _session;
  final TokenStorage _tokenStorage;
  final Uri _apiBase;

  bool _isApiRequest(Uri url) =>
      url.scheme == _apiBase.scheme &&
      url.host == _apiBase.host &&
      url.port == _apiBase.port;

  static const String _authorization = 'authorization';

  static String? _authHeader(http.BaseRequest request) {
    for (final entry in request.headers.entries) {
      if (entry.key.toLowerCase() == _authorization) return entry.value;
    }
    return null;
  }

  static void _removeAuthHeader(Map<String, String> headers) {
    final keys = headers.keys
        .where((key) => key.toLowerCase() == _authorization)
        .toList();
    for (final key in keys) {
      headers.remove(key);
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_isApiRequest(request.url)) {
      // A bearer token must never leak to storage or third-party hosts.
      _removeAuthHeader(request.headers);
      return _inner.send(request);
    }

    final sentAuth = _authHeader(request);

    // Only a fully buffered http.Request can be replayed; anything else is
    // sent once without the retry.
    if (sentAuth == null || request is! http.Request) {
      return _inner.send(request);
    }

    final snapshot = _RequestSnapshot.of(request);
    final response = await _inner.send(request);
    if (response.statusCode != 401) return response;

    // If another request already refreshed while this one was in flight,
    // the stored token differs from the one we sent — retry with it rather
    // than rotating the refresh token a second time.
    final currentToken = await _tokenStorage.getAccessToken();
    final alreadyRefreshed = currentToken != null &&
        currentToken.isNotEmpty &&
        'Bearer $currentToken' != sentAuth;

    if (!alreadyRefreshed) {
      final result = await _session.refresh();
      if (result != RefreshResult.refreshed) return response;
    }

    final freshToken = await _tokenStorage.getAccessToken();
    if (freshToken == null || freshToken.isEmpty) return response;

    // Another account signed in while this request was out: replaying it
    // would act as that account (e.g. save the previous account's push
    // preview choice under the new one). Hand back the 401 instead.
    if (!sameAccount(sentAuth, 'Bearer $freshToken')) return response;

    // Release the first response's connection before replaying.
    await response.stream.drain<void>();

    return _inner.send(snapshot.rebuild(authorization: 'Bearer $freshToken'));
  }

  @override
  void close() => _inner.close();

  /// Whether two `Bearer` headers belong to the same account (JWT `sub`).
  /// Tokens that cannot be read are treated as the same, as before.
  @visibleForTesting
  static bool sameAccount(String a, String b) {
    final subA = _subjectOf(a);
    final subB = _subjectOf(b);
    if (subA == null || subB == null) return true;
    return subA == subB;
  }

  static String? _subjectOf(String header) {
    final token = header.startsWith('Bearer ') ? header.substring(7) : header;
    try {
      final sub = JwtDecoder.decode(token)['sub'];
      return sub is String && sub.isNotEmpty ? sub : null;
    } catch (_) {
      return null;
    }
  }
}

/// Everything needed to replay a buffered [http.Request] once it has been
/// sent (a sent request is finalized and cannot be re-sent).
class _RequestSnapshot {
  _RequestSnapshot._(
    this.method,
    this.url,
    this.headers,
    this.bodyBytes,
    this.followRedirects,
    this.maxRedirects,
    this.persistentConnection,
  );

  factory _RequestSnapshot.of(http.Request request) => _RequestSnapshot._(
        request.method,
        request.url,
        Map<String, String>.of(request.headers),
        request.bodyBytes,
        request.followRedirects,
        request.maxRedirects,
        request.persistentConnection,
      );

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int> bodyBytes;
  final bool followRedirects;
  final int maxRedirects;
  final bool persistentConnection;

  http.Request rebuild({required String authorization}) {
    final request = http.Request(method, url)
      ..followRedirects = followRedirects
      ..maxRedirects = maxRedirects
      ..persistentConnection = persistentConnection;
    headers.forEach((key, value) {
      if (key.toLowerCase() != AuthenticatedClient._authorization) {
        request.headers[key] = value;
      }
    });
    request.headers['Authorization'] = authorization;
    if (bodyBytes.isNotEmpty) request.bodyBytes = bodyBytes;
    return request;
  }
}
