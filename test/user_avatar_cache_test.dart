import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/asset_cache_dao.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const nilId = '00000000-0000-0000-0000-000000000000';

/// Unsigned JWT: TokenStorage only reads the `sub` claim.
String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

/// Minimal valid image headers (only the signature is checked).
Uint8List png(int tag) => Uint8List.fromList(
    [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, tag]);

/// Server stand-in: counts profile lookups and photo downloads.
class FakeNetwork implements AvatarCacheNetwork {
  final Map<String, String> photoIdOf = {};
  final Map<String, Uint8List> photos = {};
  bool offline = false;
  Completer<void>? gate;
  final List<String> lookups = [];
  final List<String> downloads = [];

  @override
  Future<String> fetchPhotoId(String userId) async {
    lookups.add(userId);
    await gate?.future;
    if (offline) throw const SocketException('offline');
    return photoIdOf[userId] ?? '';
  }

  @override
  Future<Uint8List> downloadPhoto(String photoId) async {
    downloads.add(photoId);
    await gate?.future;
    if (offline) throw const SocketException('offline');
    final bytes = photos[photoId];
    if (bytes == null) throw StateError('404 $photoId');
    return bytes;
  }
}

/// Persistent storage stand-in that survives "app restarts" (new caches).
class MemoryStore implements AvatarCacheStore {
  final Map<String, String> ids = {};
  final Map<String, Uint8List> files = {};

  @override
  Future<String?> readPhotoId(String userId) async => ids[userId];
  @override
  Future<void> writePhotoId(String userId, String photoId) async =>
      ids[userId] = photoId;
  @override
  Future<Uint8List?> readPhoto(String photoId) async => files[photoId];
  @override
  Future<void> writePhoto(String photoId, Uint8List bytes) async =>
      files[photoId] = bytes;
}

void main() {
  late FakeNetwork net;
  late MemoryStore store;
  late DateTime now;

  UserAvatarCache newCache({int maxInMemory = 150}) => UserAvatarCache(
        network: net,
        store: store,
        clock: () => now,
        maxPhotosInMemory: maxInMemory,
      );

  setUp(() {
    net = FakeNetwork()
      ..photoIdOf['sara'] = 'p1'
      ..photos['p1'] = png(1);
    store = MemoryStore();
    now = DateTime(2026, 11, 1, 12);
  });

  group('UserAvatarCache', () {
    test('first request downloads once; reopening makes no requests', () async {
      final cache = newCache();

      expect(await cache.photoFor('sara'), png(1));
      expect(net.lookups, ['sara']);
      expect(net.downloads, ['p1']);

      for (var i = 0; i < 5; i++) {
        expect(await cache.photoFor('sara'), png(1));
      }
      expect(net.lookups, hasLength(1), reason: 'id still fresh');
      expect(net.downloads, hasLength(1), reason: 'bytes in memory');
    });

    test('concurrent requests (header + bubbles) share one lookup and one '
        'download', () async {
      net.gate = Completer<void>();
      final cache = newCache();

      final results = [for (var i = 0; i < 6; i++) cache.photoFor('sara')];
      await Future<void>.delayed(Duration.zero);
      net.gate!.complete();

      for (final photo in await Future.wait(results)) {
        expect(photo, png(1));
      }
      expect(net.lookups, ['sara']);
      expect(net.downloads, ['p1']);
    });

    test('after an app restart the photo comes from disk, not the network',
        () async {
      await newCache().photoFor('sara');
      net.lookups.clear();
      net.downloads.clear();

      final restarted = newCache(); // empty memory, same disk
      expect(await restarted.photoFor('sara'), png(1));
      expect(net.lookups, ['sara'], reason: 'id re-checked once per session');
      expect(net.downloads, isEmpty, reason: 'bytes reused from disk');
    });

    test('a changed photo id loads the new photo and notifies screens',
        () async {
      final cache = newCache();
      final changed = <String>[];
      final sub = cache.changes.listen(changed.add);

      expect(await cache.photoFor('sara'), png(1));

      net.photoIdOf['sara'] = 'p2';
      net.photos['p2'] = png(2);
      now = now.add(const Duration(minutes: 11)); // past the freshness window

      expect(await cache.photoFor('sara'), png(2));
      expect(net.downloads, ['p1', 'p2']);
      await Future<void>.delayed(Duration.zero);
      expect(changed, ['sara']);
      await sub.cancel();
    });

    test('a removed photo (nil id) shows no photo and notifies screens',
        () async {
      final cache = newCache();
      final changed = <String>[];
      final sub = cache.changes.listen(changed.add);
      await cache.photoFor('sara');

      net.photoIdOf['sara'] = nilId;
      now = now.add(const Duration(minutes: 11));

      expect(await cache.photoFor('sara'), isNull);
      expect(store.ids['sara'], '', reason: 'removal persisted');
      await Future<void>.delayed(Duration.zero);
      expect(changed, ['sara']);
      await sub.cancel();
    });

    test('the user-to-photo mapping is re-checked after the freshness window',
        () async {
      final cache = newCache();
      await cache.photoFor('sara');
      now = now.add(const Duration(minutes: 11));

      await cache.photoFor('sara');
      expect(net.lookups, ['sara', 'sara']);
      expect(net.downloads, ['p1'], reason: 'same id: no new download');
    });

    test('offline: a previously cached photo still shows', () async {
      await newCache().photoFor('sara');
      net.offline = true;

      final restarted = newCache();
      expect(await restarted.photoFor('sara'), png(1));
    });

    test('offline: a never-cached photo is null, and later retried', () async {
      net.offline = true;
      final cache = newCache();
      expect(await cache.photoFor('sara'), isNull);

      net.offline = false;
      expect(await cache.photoFor('sara'), png(1),
          reason: 'a failure is not remembered as "no photo"');
    });

    test('a failed download is retried on the next request', () async {
      net.photos.remove('p1');
      final cache = newCache();
      expect(await cache.photoFor('sara'), isNull);

      net.photos['p1'] = png(1);
      expect(await cache.photoFor('sara'), png(1));
    });

    test('my own new photo is served at once, without a download', () async {
      final cache = newCache();
      await cache.photoFor('sara');
      final changed = <String>[];
      final sub = cache.changes.listen(changed.add);

      await cache.updateUserPhoto('sara', 'p9', png(9));

      expect(await cache.photoFor('sara'), png(9));
      expect(net.downloads, ['p1']);
      expect(store.files['p9'], png(9), reason: 'kept on disk too');
      await Future<void>.delayed(Duration.zero);
      expect(changed, ['sara']);
      await sub.cancel();
    });

    test('a caller with a fresh photo id skips the profile lookup', () async {
      final cache = newCache();
      expect(await cache.photoForKnownId('sara', 'p1'), png(1));
      expect(await cache.photoForKnownId('sara', nilId), isNull);
      expect(net.lookups, isEmpty);
    });

    test('photos dropped from memory still come from disk', () async {
      net
        ..photoIdOf['omar'] = 'p2'
        ..photos['p2'] = png(2);
      final cache = newCache(maxInMemory: 1);

      await cache.photoFor('sara');
      await cache.photoFor('omar'); // evicts p1 from memory
      expect(await cache.photoFor('sara'), png(1));
      expect(net.downloads, ['p1', 'p2']);
    });

    test('users without a photo cost one lookup and no download', () async {
      final cache = newCache();
      expect(await cache.photoFor('nobody'), isNull);
      expect(await cache.photoFor('nobody'), isNull);
      expect(net.lookups, ['nobody']);
      expect(net.downloads, isEmpty);
    });
  });

  group('SqliteAvatarCacheStore (real SQLite + files)', () {
    late Database db;
    late Directory dir;
    late SqliteAvatarCacheStore sqlStore;

    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      // AppDatabase picks the per-account database from the signed-in user.
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, v) => AppDatabase.createSchema(db),
        ),
      );
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
      dir = await Directory.systemTemp.createTemp('avatar_cache_test');
      sqlStore = SqliteAvatarCacheStore(directory: () async => dir);
    });

    tearDown(() async {
      await db.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('photos persist across store instances (app restart)', () async {
      await sqlStore.writePhoto('p1', png(1));
      await sqlStore.writePhotoId('sara', 'p1');

      final afterRestart = SqliteAvatarCacheStore(directory: () async => dir);
      expect(await afterRestart.readPhoto('p1'), png(1));
      expect(await afterRestart.readPhotoId('sara'), 'p1');
      final row = await const AssetCacheDao().getAssetCache('p1');
      expect(row?.downloadState, 'DOWNLOADED');
    });

    test('a deleted cache file is treated as missing', () async {
      await sqlStore.writePhoto('p1', png(1));
      final row = await const AssetCacheDao().getAssetCache('p1');
      await File(row!.localPath!).delete();

      expect(await sqlStore.readPhoto('p1'), isNull);
    });

    test('a corrupted cache file is discarded, not shown', () async {
      await sqlStore.writePhoto('p1', png(1));
      final row = await const AssetCacheDao().getAssetCache('p1');
      await File(row!.localPath!).writeAsBytes([1, 2, 3, 4, 5]);

      expect(await sqlStore.readPhoto('p1'), isNull);
      expect(await File(row.localPath!).exists(), isFalse);
      expect((await const AssetCacheDao().getAssetCache('p1'))?.downloadState,
          'FAILED');
    });

    test('a removed photo overwrites the old id', () async {
      await sqlStore.writePhotoId('sara', 'p1');
      await sqlStore.writePhotoId('sara', '');
      expect(await sqlStore.readPhotoId('sara'), '');
      expect((await const UsersDao().getUserById('sara'))?.profileImageId, '');
    });

    test('end to end: cache + real store, reopen and restart', () async {
      UserAvatarCache cacheOn(AvatarCacheStore s) =>
          UserAvatarCache(network: net, store: s, clock: () => now);

      expect(await cacheOn(sqlStore).photoFor('sara'), png(1));
      final restarted =
          cacheOn(SqliteAvatarCacheStore(directory: () async => dir));
      expect(await restarted.photoFor('sara'), png(1));
      expect(net.downloads, ['p1'], reason: 'second session used the disk');
    });
  });

  test('looksLikeImage accepts common formats and rejects garbage', () {
    expect(looksLikeImage(png(1)), isTrue);
    expect(
      looksLikeImage([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0]),
      isTrue,
    );
    expect(looksLikeImage([1, 2, 3]), isFalse);
    expect(looksLikeImage(List<int>.filled(16, 0)), isFalse);
  });
}
