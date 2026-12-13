import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:jwt_decoder/jwt_decoder.dart';

class TokenStorage {
  static const FlutterSecureStorage _storage =
      FlutterSecureStorage();

  static const String _accessTokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';

  /// Bumped whenever the stored tokens are written or cleared (login,
  /// refresh, logout, account switch). Callers that resolved the user from
  /// the token can keep using that answer while this number is unchanged,
  /// instead of reading secure storage again.
  static int get tokensVersion => _tokensVersion;
  static int _tokensVersion = 0;

  static final _accountChanges = StreamController<String?>.broadcast();
  static Stream<String?> get accountChanges => _accountChanges.stream;

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    _tokensVersion++;
    try {
      // Refresh token first: the server accepts each one only once, so if
      // the app is killed between the two writes the new one must already
      // be saved. An old access token is harmless (it just gets refreshed).
      await _storage.write(
        key: _refreshTokenKey,
        value: refreshToken,
      );

      await _storage.write(
        key: _accessTokenKey,
        value: accessToken,
      );
      String? subject;
      try {
        subject = JwtDecoder.decode(accessToken)['sub'] as String?;
      } catch (_) {
        // An unreadable token cannot establish the current account.
      }
      _accountChanges.add(subject);
    } finally {
      // Again after the write, so nothing verified mid-write is trusted.
      _tokensVersion++;
    }
  }

  Future<String?> getAccessToken() async {
    return await _storage.read(
      key: _accessTokenKey,
    );
  }

  Future<String?> getRefreshToken() async {
    return await _storage.read(
      key: _refreshTokenKey,
    );
  }

  Future<String?> getUserId() async {
    final token = await getAccessToken();

    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final decodedToken = JwtDecoder.decode(token);

      return decodedToken['sub'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearTokens() async {
    _accountChanges.add(null);
    _tokensVersion++;
    try {
      await _storage.delete(
        key: _accessTokenKey,
      );

      await _storage.delete(
        key: _refreshTokenKey,
      );
    } finally {
      _tokensVersion++;
    }
  }

    // ============================================================
  // IS ACCESS TOKEN EXPIRED
  //
  // Returns true if there's no token, or if it has expired.
  // Used at app startup to decide whether the stored access
  // token can be trusted as-is, or whether a refresh is needed.
  // ============================================================

  Future<bool> isAccessTokenExpired() async {
    final token = await getAccessToken();

    if (token == null || token.isEmpty) {
      return true;
    }

    try {
      return JwtDecoder.isExpired(token);
    } catch (_) {
      return true;
    }
  }
}