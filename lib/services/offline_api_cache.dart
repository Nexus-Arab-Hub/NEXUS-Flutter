import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../local_storage/app_database.dart';
import 'auth_session.dart';
import 'token_storage.dart';

/// Keeps the last good answer of a few read-only requests and serves it
/// when the network fails, so Home and the Workspaces tab still show the
/// user's workspaces, deadlines and announcements offline.
///
/// Only GETs of the paths in [cacheable] are kept, in the signed-in
/// account's own database. A fresh answer always wins: the saved one is
/// used only when the request could not reach the server.
class OfflineApiCache {
  OfflineApiCache({Future<Database?> Function()? database})
      : _database = database ?? _accountDatabase;

  final Future<Database?> Function() _database;

  /// Answers bigger than this are not kept.
  static const int maxBodyBytes = 512 * 1024;

  /// Set by [runCacheOnly]: requests are answered from the cache only.
  static const Symbol _cacheOnlyKey = #nexusOfflineCacheOnly;

  /// Set by [track]: notes saved answers used inside it.
  static const Symbol _trackKey = #nexusOfflineTrack;

  /// Runs [body] and says whether any answer inside it came from the
  /// saved copy instead of the server, and when the oldest of those was
  /// saved (null: everything was live). Screens show "offline" with it.
  static Future<({T value, DateTime? savedAt})> track<T>(
    Future<T> Function() body,
  ) async {
    final served = _Served();
    final value = await runZoned(body, zoneValues: {_trackKey: served});
    return (value: value, savedAt: served.oldest);
  }

  /// Notes, for the enclosing [track], an answer saved at [at].
  static void noteServed(DateTime at) {
    final served = Zone.current[_trackKey];
    if (served is _Served) served.note(at);
  }

  static Future<Database?> _accountDatabase() async {
    try {
      return await AppDatabase.instance.database;
    } catch (_) {
      return null; // signed out: nothing to read or keep
    }
  }

  static final List<RegExp> _paths = [
    RegExp(r'^/api/v1/workspaces$'),
    RegExp(r'^/api/v1/workspaces/[^/]+$'),
    RegExp(r'^/api/v1/workspaces/[^/]+/(role|tasks|announcements|members)$'),
    RegExp(r'^/api/v1/tasks/[^/]+/submissions/me$'),
  ];

  /// Whether a GET of [url] is kept for offline use.
  static bool cacheable(Uri url) =>
      _paths.any((p) => p.hasMatch(url.path));

  static String keyFor(Uri url) =>
      url.hasQuery ? '${url.path}?${url.query}' : url.path;

  /// Runs [body] answering cacheable requests from the cache only (no
  /// network), e.g. to show the last Home at once on a cold start.
  static Future<T> runCacheOnly<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_cacheOnlyKey: true});

  static bool get cacheOnly => Zone.current[_cacheOnlyKey] == true;

  Future<({String body, DateTime savedAt})?> read(String key) async {
    try {
      final db = await _database();
      if (db == null) return null;
      final rows = await db.query(
        'api_cache',
        columns: ['body', 'stored_at'],
        where: 'cache_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final body = rows.first['body'] as String?;
      final at = rows.first['stored_at'] as int?;
      if (body == null) return null;
      return (
        body: body,
        savedAt: DateTime.fromMillisecondsSinceEpoch(at ?? 0),
      );
    } catch (e) {
      debugPrint('OFFLINE CACHE read failed: ${e.runtimeType}');
      return null;
    }
  }

  /// Drop all saved pages for a denied endpoint. A later cache-only
  /// preview must not restore a list the server has rejected.
  Future<void> invalidatePath(String path) async {
    try {
      final db = await _database();
      await db?.delete(
        'api_cache',
        where: 'cache_key = ? OR instr(cache_key, ?) = 1',
        whereArgs: [path, '$path?'],
      );
    } catch (e) {
      debugPrint('OFFLINE CACHE invalidation failed: ${e.runtimeType}');
    }
  }

  Future<void> write(String key, String body) async {
    try {
      final db = await _database();
      if (db == null) return;
      await db.insert(
        'api_cache',
        {
          'cache_key': key,
          'body': body,
          'stored_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('OFFLINE CACHE write failed: ${e.runtimeType}');
    }
  }
}

/// Header on an answer that came from [OfflineApiCache], not the server.
const String offlineCacheHeader = 'x-nexus-offline-cache';

/// Wraps a client: keeps good answers of cacheable GETs and serves them
/// when the request cannot reach the server.
class OfflineFallbackClient extends http.BaseClient {
  OfflineFallbackClient(this._inner, {this._cache});

  final http.Client _inner;
  final OfflineApiCache? _cache;

  // A response can outlive the session that requested it. Only use the
  // active database if it still belongs to the bearer on this request.
  OfflineApiCache _forRequest(http.BaseRequest request) {
    final account = AuthenticatedClient.subjectOf(
      request.headers['authorization'] ?? '',
    );
    return OfflineApiCache(database: () async {
      if (account == null) return null;
      return AppDatabase.instance.databaseForAccount(account);
    });
  }

  http.StreamedResponse _fromCache(
    ({String body, DateTime savedAt}) saved,
    http.BaseRequest request,
  ) {
    OfflineApiCache.noteServed(saved.savedAt);
    return http.StreamedResponse(
        Stream.value(utf8.encode(saved.body)),
        200,
        request: request,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          offlineCacheHeader: '1',
        },
      );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'GET' || !OfflineApiCache.cacheable(request.url)) {
      return _inner.send(request);
    }
    final cache = _cache ?? _forRequest(request);
    final version = TokenStorage.tokensVersion;
    final key = OfflineApiCache.keyFor(request.url);
    Future<bool> sameAccount() async {
      if (version == TokenStorage.tokensVersion) return true;
      final account = AuthenticatedClient.subjectOf(
        request.headers['authorization'] ?? '',
      );
      return account != null && account == await TokenStorage().getUserId();
    }

    if (OfflineApiCache.cacheOnly) {
      final saved = await cache.read(key);
      if (saved != null && await sameAccount()) {
        return _fromCache(saved, request);
      }
      throw http.ClientException('Not saved for offline use', request.url);
    }

    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } on SocketException {
      return _savedOr(cache, key, request, sameAccount);
    } on http.ClientException {
      return _savedOr(cache, key, request, sameAccount);
    } on HandshakeException {
      return _savedOr(cache, key, request, sameAccount);
    }

    if ((response.statusCode == 401 || response.statusCode == 403 ||
            response.statusCode == 404) && await sameAccount()) {
      await cache.invalidatePath(request.url.path);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return response;
    }
    final bytes = await response.stream.toBytes();
    if (bytes.length <= OfflineApiCache.maxBodyBytes && await sameAccount()) {
      try {
        unawaited(cache.write(key, utf8.decode(bytes)));
      } on FormatException {
        // Not text: not kept.
      }
    }
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Future<http.StreamedResponse> _savedOr(
    OfflineApiCache cache,
    String key,
    http.BaseRequest request,
    Future<bool> Function() sameAccount,
  ) async {
    final saved = await cache.read(key);
    if (saved != null && await sameAccount()) return _fromCache(saved, request);
    // Nothing saved: the original failure stands.
    throw http.ClientException('Network unavailable', request.url);
  }

  @override
  void close() => _inner.close();
}

class _Served {
  DateTime? oldest;

  void note(DateTime at) {
    final current = oldest;
    if (current == null || at.isBefore(current)) oldest = at;
  }
}
