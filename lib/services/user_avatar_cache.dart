import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../local_storage/daos/asset_cache_dao.dart';
import '../local_storage/daos/users_dao.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/user_row.dart';
import 'asset_ids.dart';
import 'workspace_service.dart';

/// Where photo-ids and photo bytes are kept between sessions.
abstract class AvatarCacheStore {
  /// The last known photo id for [userId] ('' = no photo), or null if unknown.
  Future<String?> readPhotoId(String userId);

  Future<void> writePhotoId(String userId, String photoId);

  /// The stored photo bytes for [photoId], or null if missing or unusable.
  Future<Uint8List?> readPhoto(String photoId);

  Future<void> writePhoto(String photoId, Uint8List bytes);
}

/// Network side of [UserAvatarCache].
abstract class AvatarCacheNetwork {
  /// The user's current photo id ('' = no photo). Throws if unreachable.
  Future<String> fetchPhotoId(String userId);

  /// The photo's bytes. Throws if unreachable.
  Future<Uint8List> downloadPhoto(String photoId);
}

/// Shared profile-photo cache for every avatar in the app.
///
/// Photo bytes are stored by photo (asset) id — in memory and on disk via the
/// existing `asset_cache` table — so a downloaded photo is never fetched
/// again, across screens and app restarts. A changed photo has a new id, so
/// it can never be served from the old entry.
///
/// Which photo a user currently has comes from, in order: a fresh answer
/// from this session (search results and user summaries count, see
/// [rememberPhotoId]); else the last known id — memory or disk — served at
/// once while the server is asked again in the background; else the server.
/// The server is asked at most once per [freshFor] per user (one
/// GET /users/{id}, no photo download when the id is unchanged); when it
/// reports a different id, [changes] tells screens to reload. Offline, the
/// last known id is used, so cached photos still show.
///
/// Concurrent requests for the same user or photo share one network call,
/// and a failed lookup or download (offline, hidden avatar, missing asset)
/// is not retried for [retryFailedAfter].
class UserAvatarCache {
  UserAvatarCache({
    required this._network,
    required this._store,
    this.freshFor = const Duration(minutes: 10),
    this.retryFailedAfter = const Duration(seconds: 30),
    this.maxPhotosInMemory = 150,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static UserAvatarCache? _instance;

  /// The app-wide cache (real network and SQLite/disk storage).
  static UserAvatarCache get instance => _instance ??= UserAvatarCache(
        network: WorkspaceAvatarNetwork(),
        store: SqliteAvatarCacheStore(),
      );

  @visibleForTesting
  static set instance(UserAvatarCache cache) => _instance = cache;

  /// How long a photo the app itself just uploaded wins over ids reported by
  /// responses that may have been requested before the upload.
  static const Duration _ownUploadWins = Duration(minutes: 1);

  /// checkedAt of an id read back from disk: known, but never fresh.
  static final DateTime _never = DateTime.fromMillisecondsSinceEpoch(0);

  final AvatarCacheNetwork _network;
  final AvatarCacheStore _store;
  final DateTime Function() _clock;
  final Duration freshFor;
  final Duration retryFailedAfter;
  final int maxPhotosInMemory;

  /// userId -> (photo id, when the server confirmed it).
  final Map<String, ({String photoId, DateTime checkedAt})> _photoIds = {};

  /// userId -> number of photo-id changes; a lookup that started before a
  /// newer change must not overwrite it.
  final Map<String, int> _generation = {};

  /// userId -> until when their own just-uploaded photo wins.
  final Map<String, DateTime> _ownUploadUntil = {};

  /// photoId -> bytes, least recently used first.
  final LinkedHashMap<String, Uint8List> _photos = LinkedHashMap();

  final Map<String, Future<Uint8List?>> _userInFlight = {};
  final Map<String, Future<String?>> _idInFlight = {};
  final Map<String, Future<Uint8List?>> _photoInFlight = {};
  final Map<String, DateTime> _idFailedAt = {};
  final Map<String, DateTime> _photoFailedAt = {};
  final StreamController<String> _changes = StreamController.broadcast();

  /// User ids whose photo changed (new photo, or removed) since it was last
  /// served, so screens showing the old one can reload it.
  Stream<String> get changes => _changes.stream;

  /// [userId]'s current profile photo, or null if they have none (or it is
  /// unavailable offline and was never cached).
  Future<Uint8List?> photoFor(String userId) {
    final id = userId.trim();
    if (id.isEmpty) return Future.value(null);
    // The callback must return nothing: returning the removed future (this
    // very future) would make whenComplete wait on itself forever.
    return _userInFlight[id] ??= _photoForUser(id).whenComplete(() {
      _userInFlight.remove(id);
    });
  }

  /// [userId]'s photo if it is already in memory, for a first frame that
  /// shows the photo instead of a placeholder. Null when it is not in
  /// memory; [photoFor] then loads it.
  Uint8List? cachedPhotoFor(String userId) {
    final photoId = _photoIds[userId.trim()]?.photoId;
    if (photoId == null || photoId.isEmpty) return null;
    return _photos[photoId];
  }

  /// Same as [photoFor] when the caller already holds the user's fresh photo
  /// id (e.g. it just fetched their profile): no profile lookup is made.
  Future<Uint8List?> photoForKnownId(String userId, String photoId) {
    final id = userId.trim();
    if (id.isNotEmpty) rememberPhotoId(id, photoId);
    // A photo uploaded moments ago wins over an id fetched before it.
    final normalized =
        (id.isEmpty ? null : _photoIds[id]?.photoId) ?? normalizeAssetId(photoId);
    if (normalized.isEmpty) return Future.value(null);
    return _photo(normalized);
  }

  /// Records [userId]'s current photo id as just reported by the server in a
  /// user payload (search results, user summaries, a profile), so no
  /// separate profile lookup is needed. '' or the nil id means "no photo".
  /// Pass [persist] false when the caller already stores it in the users
  /// table.
  void rememberPhotoId(String userId, Object? photoId, {bool persist = true}) {
    final id = userId.trim();
    if (id.isEmpty) return;
    final until = _ownUploadUntil[id];
    if (until != null && _clock().isBefore(until)) return;

    final normalized = normalizeAssetId(photoId);
    final changed = _photoIds[id]?.photoId != normalized;
    _setPhotoId(id, normalized);
    if (persist && changed) unawaited(_persistPhotoId(id, normalized));
  }

  /// Records a photo the app itself just uploaded for [userId] (own profile
  /// change): every screen gets it at once, without a download.
  Future<void> updateUserPhoto(
    String userId,
    String photoId,
    Uint8List bytes,
  ) async {
    final id = userId.trim();
    final normalized = normalizeAssetId(photoId);
    if (id.isEmpty || normalized.isEmpty) return;
    _keep(normalized, bytes);
    _photoFailedAt.remove(normalized);
    _setPhotoId(id, normalized);
    _ownUploadUntil[id] = _clock().add(_ownUploadWins);
    try {
      await _store.writePhoto(normalized, bytes);
    } catch (e) {
      debugPrint('AVATAR_CACHE: storing uploaded photo failed: $e');
    }
    await _persistPhotoId(id, normalized);
  }

  /// Records that the app itself just removed [userId]'s photo (own profile
  /// change): every screen drops it at once, and a profile fetched before
  /// the removal cannot bring it back for a while.
  Future<void> removeUserPhoto(String userId) async {
    final id = userId.trim();
    if (id.isEmpty) return;
    _setPhotoId(id, '');
    _ownUploadUntil[id] = _clock().add(_ownUploadWins);
    await _persistPhotoId(id, '');
  }

  /// Makes the next request for [userId] ask the server again; the known
  /// photo keeps showing meanwhile.
  void invalidateUser(String userId) {
    final id = userId.trim();
    final known = _photoIds[id];
    if (known != null) {
      _photoIds[id] = (photoId: known.photoId, checkedAt: _never);
    }
    _idFailedAt.remove(id);
  }

  Future<Uint8List?> _photoForUser(String userId) async {
    final photoId = await _currentPhotoId(userId);
    if (photoId == null || photoId.isEmpty) return null;
    final bytes = await _photo(photoId);

    // The photo changed while this one was loading: never hand the old
    // photo to a screen once the new one is known.
    final current = _photoIds[userId]?.photoId;
    if (current != null && current != photoId) {
      return current.isEmpty ? null : _photo(current);
    }
    return bytes;
  }

  /// The user's photo id: fresh from this session; else the last known one
  /// (memory, then disk) while the server is asked in the background; else
  /// the server.
  Future<String?> _currentPhotoId(String userId) async {
    var known = _photoIds[userId];
    if (known != null && _clock().difference(known.checkedAt) < freshFor) {
      return known.photoId;
    }

    if (known == null) {
      try {
        final stored = await _store.readPhotoId(userId);
        known = _photoIds[userId]; // something newer may have arrived
        if (known == null && stored != null) {
          known = (photoId: normalizeAssetId(stored), checkedAt: _never);
          _photoIds[userId] = known;
        }
      } catch (e) {
        debugPrint('AVATAR_CACHE: reading stored photo id failed: $e');
      }
    }

    final refresh = _refreshPhotoId(userId);
    if (known == null) return refresh;
    // Show what is known now; a different answer arrives via [changes].
    unawaited(refresh);
    return known.photoId;
  }

  /// One shared server lookup per user. Returns the id known afterwards
  /// (null if the lookup failed and nothing is known).
  Future<String?> _refreshPhotoId(String userId) {
    final failedAt = _idFailedAt[userId];
    if (failedAt != null && _clock().difference(failedAt) < retryFailedAfter) {
      return Future.value(_photoIds[userId]?.photoId);
    }
    return _idInFlight[userId] ??= _fetchPhotoId(userId).whenComplete(() {
      _idInFlight.remove(userId);
    });
  }

  Future<String?> _fetchPhotoId(String userId) async {
    final generation = _generation[userId] ?? 0;
    try {
      final fresh = normalizeAssetId(await _network.fetchPhotoId(userId));
      if ((_generation[userId] ?? 0) != generation) {
        // A newer id (own upload, search result) arrived meanwhile.
        return _photoIds[userId]?.photoId;
      }
      _setPhotoId(userId, fresh);
      await _persistPhotoId(userId, fresh);
      return fresh;
    } catch (e) {
      debugPrint('AVATAR_CACHE: photo id lookup failed for $userId: $e');
      _idFailedAt[userId] = _clock();
      return _photoIds[userId]?.photoId;
    }
  }

  Future<void> _persistPhotoId(String userId, String photoId) async {
    try {
      await _store.writePhotoId(userId, photoId);
    } catch (e) {
      debugPrint('AVATAR_CACHE: storing photo id failed: $e');
    }
  }

  /// Photo bytes by id: memory, then disk, then one shared download.
  Future<Uint8List?> _photo(String photoId) {
    final inMemory = _photos.remove(photoId);
    if (inMemory != null) {
      _photos[photoId] = inMemory; // most recently used
      return Future.value(inMemory);
    }
    return _photoInFlight[photoId] ??= _loadPhoto(photoId).whenComplete(() {
      _photoInFlight.remove(photoId);
    });
  }

  Future<Uint8List?> _loadPhoto(String photoId) async {
    try {
      final stored = await _store.readPhoto(photoId);
      if (stored != null) {
        _keep(photoId, stored);
        return stored;
      }
    } catch (e) {
      debugPrint('AVATAR_CACHE: reading stored photo failed: $e');
    }

    // Hidden avatars (403), missing assets and offline downloads would
    // otherwise be re-requested by every rebuild, scroll and message.
    final failedAt = _photoFailedAt[photoId];
    if (failedAt != null && _clock().difference(failedAt) < retryFailedAfter) {
      return null;
    }

    try {
      final bytes = await _network.downloadPhoto(photoId);
      if (bytes.isEmpty) throw StateError('empty photo $photoId');
      _photoFailedAt.remove(photoId);
      _keep(photoId, bytes);
      try {
        await _store.writePhoto(photoId, bytes);
      } catch (e) {
        debugPrint('AVATAR_CACHE: storing photo failed: $e');
      }
      return bytes;
    } catch (e) {
      debugPrint('AVATAR_CACHE: photo download failed for $photoId: $e');
      _photoFailedAt[photoId] = _clock();
      return null;
    }
  }

  void _setPhotoId(String userId, String photoId) {
    final previous = _photoIds[userId]?.photoId;
    _photoIds[userId] = (photoId: photoId, checkedAt: _clock());
    _idFailedAt.remove(userId);
    if (previous == photoId) return;
    _generation[userId] = (_generation[userId] ?? 0) + 1;
    if (previous != null) {
      // The old photo is no longer anyone's current photo for this user.
      _photos.remove(previous);
      if (!_changes.isClosed) _changes.add(userId);
    }
  }

  void _keep(String photoId, Uint8List bytes) {
    _photos.remove(photoId);
    _photos[photoId] = bytes;
    while (_photos.length > maxPhotosInMemory) {
      _photos.remove(_photos.keys.first);
    }
  }
}

/// Real network: GET /users/{id} for the photo id, then the existing avatar
/// download URL + presigned download.
class WorkspaceAvatarNetwork implements AvatarCacheNetwork {
  WorkspaceAvatarNetwork([WorkspaceService? service])
      : _service = service ?? WorkspaceService();

  final WorkspaceService _service;

  @override
  Future<String> fetchPhotoId(String userId) =>
      _service.fetchProfileImageId(userId);

  @override
  Future<Uint8List> downloadPhoto(String photoId) async {
    final url = await _service.getAvatarDownloadUrl(photoId);
    if (url == null || url.isEmpty) {
      throw StateError('No download URL for photo $photoId');
    }
    return _service.fetchPresignedBytes(url);
  }
}

/// Real storage: photo ids in the `users` table, photo files in the app's
/// documents folder tracked by the existing `asset_cache` table.
class SqliteAvatarCacheStore implements AvatarCacheStore {
  SqliteAvatarCacheStore({
    this._usersDao = const UsersDao(),
    AssetCacheDao assetCacheDao = const AssetCacheDao(),
    Future<Directory> Function()? directory,
  })  : _assets = assetCacheDao,
        _directory = directory ?? _defaultDirectory;

  final UsersDao _usersDao;
  final AssetCacheDao _assets;
  final Future<Directory> Function() _directory;

  static Future<Directory> _defaultDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/avatar_cache');
  }

  @override
  Future<String?> readPhotoId(String userId) async =>
      (await _usersDao.getUserById(userId))?.profileImageId;

  @override
  Future<void> writePhotoId(String userId, String photoId) =>
      _usersDao.upsertUser(UserRow(
        id: userId,
        // '' (not null) so "photo removed" overwrites a cached old id.
        profileImageId: photoId,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ));

  @override
  Future<Uint8List?> readPhoto(String photoId) async {
    final row = await _assets.getAssetCache(photoId);
    final path = row?.localPath;
    if (path == null || path.trim().isEmpty) return null;

    final file = File(path);
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (looksLikeImage(bytes)) return bytes;
      debugPrint('AVATAR_CACHE: discarding unreadable cached photo $photoId');
    } catch (e) {
      debugPrint('AVATAR_CACHE: cached photo unreadable ($photoId): $e');
    }
    try {
      await file.delete();
    } catch (_) {}
    await _assets.markFailed(photoId);
    return null;
  }

  @override
  Future<void> writePhoto(String photoId, Uint8List bytes) async {
    final dir = await _directory();
    if (!await dir.exists()) await dir.create(recursive: true);
    final safeId = photoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeId.img');
    await file.writeAsBytes(bytes, flush: true);

    await _assets.upsertAssetMetadata(AssetCacheRow(
      assetId: photoId,
      fileName: '$safeId.img',
      sizeBytes: bytes.length,
      downloadState: 'NOT_DOWNLOADED',
      fetchedAt: DateTime.now().toUtc().toIso8601String(),
    ));
    await _assets.markDownloaded(photoId, file.path);
  }
}

/// Whether [bytes] start like an image the app can show (JPEG, PNG, GIF,
/// WebP, BMP, HEIC/AVIF); anything else is treated as a corrupt cache file.
@visibleForTesting
bool looksLikeImage(List<int> bytes) {
  if (bytes.length < 12) return false;
  bool at(int offset, List<int> sig) {
    for (var i = 0; i < sig.length; i++) {
      if (bytes[offset + i] != sig[i]) return false;
    }
    return true;
  }

  return at(0, const [0xFF, 0xD8, 0xFF]) || // JPEG
      at(0, const [0x89, 0x50, 0x4E, 0x47]) || // PNG
      at(0, const [0x47, 0x49, 0x46, 0x38]) || // GIF
      (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
          at(8, const [0x57, 0x45, 0x42, 0x50])) || // WebP
      at(0, const [0x42, 0x4D]) || // BMP
      at(4, const [0x66, 0x74, 0x79, 0x70]); // HEIC / AVIF ('ftyp')
}
