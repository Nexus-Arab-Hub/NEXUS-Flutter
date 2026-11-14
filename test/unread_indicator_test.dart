import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late ChatService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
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

    // "unread": one message from Sara after my read cursor.
    // "read": everything read.
    for (final (id, lastRead) in [('unread', 0), ('read', 1)]) {
      await db.insert('conversations', {
        'id': id,
        'type': 'DIRECT',
        'title': id,
        'created_at': '2026-10-16T09:00:00Z',
      });
      await db.insert('conversation_members', {
        'conversation_id': id,
        'user_id': 'me',
        'role': 'MEMBER',
        'joined_at': '2026-10-16T09:00:00Z',
        'last_read_seq_id': lastRead,
      });
      await db.insert('messages', {
        'local_id': '$id-1',
        'conversation_id': id,
        'sender_id': 'sara',
        'seq_id': 1,
        'text': 'hello',
        'status': 'DELIVERED',
        'created_at': '2026-10-16T09:00:01Z',
        'updated_at': '2026-10-16T09:00:01Z',
      });
    }

    final client = MockClient((_) async => http.Response('{}', 503));
    service = ChatService(
      client: client,
      workspace: WorkspaceService(client: client),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => OfflineConnectivity(),
      webSocketConnector: (url, headers) =>
          Future<WebSocket>.error(const SocketException('offline')),
    );
  });

  tearDown(() async {
    await service.dispose();
    await db.close();
  });

  test('a read conversation changing does not clear the dot while another '
      'conversation still has unread messages', () async {
    await service.refreshUnreadIndicator();
    expect(service.unreadIndicatorListenable.value, isTrue);

    // A sync or frame for the READ conversation only.
    await service.refreshUnreadIndicator(conversationIds: ['read']);
    expect(service.unreadIndicatorListenable.value, isTrue,
        reason: '"unread" still has an unread message');
  });

  test('the dot clears once every conversation is read', () async {
    await service.refreshUnreadIndicator();
    expect(service.unreadIndicatorListenable.value, isTrue);

    await db.update(
      'conversation_members',
      {'last_read_seq_id': 1},
      where: 'conversation_id = ? AND user_id = ?',
      whereArgs: ['unread', 'me'],
    );
    await service.refreshUnreadIndicator(conversationIds: ['unread']);
    expect(service.unreadIndicatorListenable.value, isFalse);
  });
}
