import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/models/asset_cache_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_media_memory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('upgrading v6 preserves cached files and adds nullable dimensions', () async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    await db.execute('''
      CREATE TABLE asset_cache (
        asset_id TEXT PRIMARY KEY,
        file_name TEXT,
        mime_type TEXT,
        size_bytes INTEGER,
        local_path TEXT UNIQUE,
        download_state TEXT NOT NULL,
        fetched_at TEXT
      )
    ''');
    await db.insert('asset_cache', {
      'asset_id': 'photo-1',
      'local_path': '/cache/photo-1.jpg',
      'download_state': 'DOWNLOADED',
    });

    await AppDatabase.upgradeSchema(db, 6);

    final row = (await db.query('asset_cache')).single;
    expect(row['asset_id'], 'photo-1');
    expect(row['local_path'], '/cache/photo-1.jpg');
    expect(row['download_state'], 'DOWNLOADED');
    expect(row, containsPair('pixel_width', null));
    expect(row, containsPair('pixel_height', null));
  });

  test('attachment dimensions survive a progress update and JSON roundtrip', () {
    const attachment = ChatAttachment(
      assetId: 'photo-1',
      fileName: 'photo.jpg',
      mimeType: 'image/jpeg',
      sizeBytes: 123,
      pixelWidth: 1440,
      pixelHeight: 900,
    );
    final restored = ChatAttachment.fromJson(
      attachment.copyWith(uploadProgress: .5).toJson(),
    );

    expect(restored.uploadProgress, .5);
    expect(restored.pixelWidth, 1440);
    expect(restored.pixelHeight, 900);
  });

  test('asset cache rows persist dimensions using distinct columns', () {
    const row = AssetCacheRow(
      assetId: 'photo-1',
      pixelWidth: 1440,
      pixelHeight: 900,
    );
    final map = row.toMap();
    expect(map, containsPair('pixel_width', 1440));
    expect(map, containsPair('pixel_height', 900));
    final restored = AssetCacheRow.fromMap(map);
    expect(restored.pixelWidth, 1440);
    expect(restored.pixelHeight, 900);
  });

  group('ChatMediaMemory', () {
    setUp(ChatMediaMemory.clear);
    tearDown(ChatMediaMemory.clear);

    test('isolates a shared asset ID by account and clears both copies', () {
      ChatMediaMemory.put('alice', 'photo-1', Uint8List.fromList([1]));
      expect(ChatMediaMemory.get('bob', 'photo-1'), isNull);

      ChatMediaMemory.put('bob', 'photo-1', Uint8List.fromList([2]));
      expect(ChatMediaMemory.get('alice', 'photo-1'), [1]);
      expect(ChatMediaMemory.get('bob', 'photo-1'), [2]);

      ChatMediaMemory.clear();
      expect(ChatMediaMemory.get('alice', 'photo-1'), isNull);
      expect(ChatMediaMemory.get('bob', 'photo-1'), isNull);
    });

    test('evicts the least recently used asset after exceeding 24 MiB', () {
      final chunk = Uint8List(8 * 1024 * 1024);
      ChatMediaMemory.put('alice', 'first', chunk);
      ChatMediaMemory.put('alice', 'second', chunk);
      ChatMediaMemory.put('alice', 'third', chunk);
      expect(ChatMediaMemory.get('alice', 'first'), same(chunk));

      final extra = Uint8List(1);
      ChatMediaMemory.put('alice', 'fourth', extra);
      expect(ChatMediaMemory.get('alice', 'second'), isNull);
      expect(ChatMediaMemory.get('alice', 'first'), same(chunk));
      expect(ChatMediaMemory.get('alice', 'third'), same(chunk));
      expect(ChatMediaMemory.get('alice', 'fourth'), same(extra));
    });
  });

  test('invalid image bytes have no dimensions', () async {
    expect(await readImageDimensions(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
