import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OfflineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

class HangingAvatarNetwork implements AvatarCacheNetwork {
  @override
  Future<String> fetchPhotoId(String userId) => Completer<String>().future;
  @override
  Future<Uint8List> downloadPhoto(String photoId) =>
      Completer<Uint8List>().future;
}

class NoStore implements AvatarCacheStore {
  @override
  Future<String?> readPhotoId(String userId) async => null;
  @override
  Future<void> writePhotoId(String userId, String photoId) async {}
  @override
  Future<Uint8List?> readPhoto(String photoId) async => null;
  @override
  Future<void> writePhoto(String photoId, Uint8List bytes) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const imageCount = 60;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    UserAvatarCache.instance =
        UserAvatarCache(network: HangingAvatarNetwork(), store: NoStore());
  });

  void mockPlugins() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'com.llfbandit.record/messages',
      'dexterous.com/flutter/local_notifications',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  }

  testWidgets('opening a chat of $imageCount uncached photos requests only '
      'the ones on (or near) screen', (tester) async {
    mockPlugins();
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };
    late ChatService service;
    late Database db;
    final requests = <String>[];

    await tester.runAsync(() async {
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          singleInstance: false,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, v) => AppDatabase.createSchema(db),
        ),
      );
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
      await db.insert('conversations', {
        'id': 'c1',
        'type': 'DIRECT',
        'title': 'Sara',
        'created_at': '2026-10-16T09:00:00Z',
      });
      for (var seq = 1; seq <= imageCount; seq++) {
        final minute = (seq ~/ 60).toString().padLeft(2, '0');
        final second = (seq % 60).toString().padLeft(2, '0');
        await db.insert('asset_cache', {
          'asset_id': 'a$seq',
          'file_name': 'photo$seq.png',
          'mime_type': 'image/png',
          'size_bytes': 1000,
          'download_state': 'NOT_DOWNLOADED',
        });
        await db.insert('messages', {
          'local_id': 'm$seq',
          'conversation_id': 'c1',
          'sender_id': 'sara',
          'seq_id': seq,
          'text': '',
          'asset_id': 'a$seq',
          'status': 'DELIVERED',
          'created_at': '2026-10-16T09:$minute:${second}Z',
          'updated_at': '2026-10-16T09:$minute:${second}Z',
        });
      }

      final hanging = MockClient((request) {
        requests.add('${request.method} ${request.url.path}');
        return Completer<http.Response>().future;
      });
      service = ChatService(
        client: hanging,
        workspace: WorkspaceService(client: hanging),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );
    });

    final chat = ChatConversation(
      id: 'c1',
      name: 'Sara',
      avatarUrl: '',
      lastMessage: '',
      timestamp: DateTime(2026, 10, 16),
      unreadCount: 0,
      isOnline: false,
      type: ChatType.direct,
    );

    await tester.pumpWidget(MaterialApp(
      home: ChatDetailScreen(chat: chat, service: service),
    ));

    // Real SQLite I/O: wait until the rows are built and their loads ran,
    // then a little longer so any further (wrong) requests would show up.
    var settled = 0;
    for (var i = 0; i < 200 && settled < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (requests.contains('POST /api/v1/conversations/download')) settled++;
    }

    final downloads = requests
        .where((r) => r == 'POST /api/v1/conversations/download')
        .length;
    final shownRows = find.byType(Image).evaluate().length +
        find.textContaining('photo').evaluate().length;

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;

    expect(downloads, greaterThan(0),
        reason: 'visible photos are requested (rows: $shownRows)');
    expect(downloads, lessThan(imageCount ~/ 3),
        reason: 'only rows that were built are requested, not all '
            '$imageCount ($downloads requested)');
  });
}
