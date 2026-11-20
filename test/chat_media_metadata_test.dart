import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/models/asset_cache_row.dart';
import 'package:nexus/local_storage/tables.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/voice_waveform.dart';
import 'package:nexus/services/chat_media_memory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/chat_schema_v4_v5.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('recording keeps recent values and peaks across the full note', () {
    final capture = VoiceWaveformCapture();
    expect(capture.addDecibels(double.nan), isNull);
    expect(capture.addDecibels(-60), [0]);
    expect(capture.finish(), isNull);
    capture.addDecibels(0);
    for (var i = 0; i < 1400; i++) {
      capture.addDecibels(-60);
    }
    expect(capture.addDecibels(-55), List.filled(24, 0));
    final stored = decodeVoiceWaveform(capture.finish())!;
    expect(stored, hasLength(24));
    expect(stored.first, 1);
    expect(stored.last, 0);
  });

  test(
    'upgrading v6 preserves cached files and adds nullable dimensions',
    () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(db.close);
      await createChatSchemaV5(db);
      await db.execute(Tables.indexMessagesPending);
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
    },
  );

  test('re-upgrading a downgraded chat database preserves later data', () async {
    final directory = await Directory.systemTemp.createTemp('nexus_chat_rollback_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/chat.db';
    final current = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    await current.insert('conversations', {
      'id': 'c1',
      'type': 'GROUP',
      'created_at': '2026-11-21',
    });
    await current.insert('locally_deleted_messages', {
      'conversation_id': 'c1',
      'seq_id': 9,
      'deleted_at': '2026-11-21',
    });
    await current.insert('asset_cache', {
      'asset_id': 'photo-1',
      'pixel_width': 640,
      'pixel_height': 480,
      'download_state': 'DOWNLOADED',
    });
    await current.close();

    final rolledBack = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(version: 4),
    );
    expect(await rolledBack.getVersion(), 4);
    await rolledBack.close();

    final upgraded = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onUpgrade: (db, version, _) => AppDatabase.upgradeSchema(db, version),
      ),
    );
    addTearDown(upgraded.close);
    expect(await upgraded.getVersion(), AppDatabase.schemaVersion);
    expect((await upgraded.query('locally_deleted_messages')).single['seq_id'], 9);
    expect((await upgraded.query('asset_cache')).single, containsPair('pixel_width', 640));
    expect((await upgraded.query('asset_cache')).single, containsPair('pixel_height', 480));
  });

  test(
    'attachment dimensions survive a progress update and JSON roundtrip',
    () {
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
    },
  );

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

    test(
      'voice waveform is reused across reopen and pending-to-sent paths',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        const channel = MethodChannel('nexus/chat_media');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var calls = 0;
        final decoded = Completer<List<double>>();
        messenger.setMockMethodCallHandler(channel, (_) {
          calls++;
          return decoded.future;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final pending = ChatMediaMemory.loadWaveform(
          'alice',
          'chat',
          'message',
          '/pending.m4a',
        );
        final sent = ChatMediaMemory.loadWaveform(
          'alice',
          'chat',
          'message',
          '/sent.m4a',
        );
        decoded.complete([.2, .8]);
        expect(await pending, [.2, .8]);
        expect(await sent, [.2, .8]);
        expect(ChatMediaMemory.waveform('alice', 'chat', 'message'), [.2, .8]);
        expect(ChatMediaMemory.waveform('bob', 'chat', 'message'), isNull);
        expect(ChatMediaMemory.waveform('alice', 'other', 'message'), isNull);
        expect(calls, 1);
        ChatMediaMemory.clear();
        expect(ChatMediaMemory.waveform('alice', 'chat', 'message'), isNull);
      },
    );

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
