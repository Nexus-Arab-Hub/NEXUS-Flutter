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
/// Which photo a user currently has is re-checked with the server at most
/// once per [freshFor] per user (one GET /users/{id}, no photo download when
/// the id is unchanged). Offline, the last known id is used, so cached photos
/// still show. Concurrent requests for the same user or photo share one
/// network call.
class UserAvatarCache {
  UserAvatarCache({
    required this._network,
    required this._store,
    this.freshFor = const Duration(minutes: 10),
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

  final AvatarCacheNetwork _network;
  final AvatarCacheStore _store;
  final DateTime Function() _clock;
  final Duration freshFor;
  final int maxPhotosInMemory;

  /// userId -> (photo id, when the server confirmed it) for this session.
  final Map<String, ({String photoId, DateTime checkedAt})> _photoIds = {};

  /// photoId -> bytes, least recently used first.
  final LinkedHashMap<String, Uint8List> _photos = LinkedHashMap();

  final Map<String, Future<Uint8List?>> _userInFlight = {};
  final Map<String, Future<Uint8List?>> _photoInFlight = {};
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

  /// Same as [photoFor] when the caller already holds the user's fresh photo
  /// id (e.g. it just fetched their profile): no profile lookup is made.
  Future<Uint8List?> photoForKnownId(String userId, String photoId) {
    final id = userId.trim();
    final normalized = normalizeAssetId(photoId);
    if (id.isNotEmpty) _remember(id, normalized);
    if (normalized.isEmpty) return Future.value(null);
    return _photo(normalized);
  }

  /// Records a photo the app itself just uploaded for [userId] (own profile
  /// change): every screen gets it at once, without a download.
  Future<void> updateUserPhoto(
    String userId,
    String photoId,
    Uint8List bytes,
  ) async {
    final normalized = normalizeAssetId(photoId);
    if (userId.trim().isEmpty || normalized.isEmpty) return;
    _keep(normalized, bytes);
    _remember(userId.trim(), normalized);
    try {
      await _store.writePhoto(normalized, bytes);
    } catch (e) {
      debugPrint('AVATAR_CACHE: storing uploaded photo failed: $e');
    }
  }

  /// Forgets when [userId]'s photo was last checked, so the next request asks
  /// the server again.
  void invalidateUser(String userId) => _photoIds.remove(userId.trim());

  Future<Uint8List?> _photoForUser(String userId) async {
    final photoId = await _currentPhotoId(userId);
    if (photoId == null || photoId.isEmpty) return null;
    return _photo(photoId);
  }

  /// The user's photo id: fresh from this session, else from the server,
  /// else (offline) the last stored one.
  Future<String?> _currentPhotoId(String userId) async {
    final known = _photoIds[userId];
    if (known != null && _clock().difference(known.checkedAt) < freshFor) {
      return known.photoId;
    }

    try {
      final fresh = normalizeAssetId(await _network.fetchPhotoId(userId));
      _remember(userId, fresh);
      try {
        await _store.writePhotoId(userId, fresh);
      } catch (e) {
        debugPrint('AVATAR_CACHE: storing photo id failed: $e');
      }
      return fresh;
    } catch (e) {
      debugPrint('AVATAR_CACHE: photo id lookup failed for $userId: $e');
      if (known != null) return known.photoId;
      try {
        final stored = await _store.readPhotoId(userId);
        return stored == null ? null : normalizeAssetId(stored);
      } catch (_) {
        return null;
      }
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

    try {
      final bytes = await _network.downloadPhoto(photoId);
      if (bytes.isEmpty) return null;
      _keep(photoId, bytes);
      try {
        await _store.writePhoto(photoId, bytes);
      } catch (e) {
        debugPrint('AVATAR_CACHE: storing photo failed: $e');
      }
      return bytes;
    } catch (e) {
      debugPrint('AVATAR_CACHE: photo download failed for $photoId: $e');
      return null;
    }
  }

  void _remember(String userId, String photoId) {
    final previous = _photoIds[userId]?.photoId;
    _photoIds[userId] = (photoId: photoId, checkedAt: _clock());
    if (previous != null && previous != photoId) {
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
