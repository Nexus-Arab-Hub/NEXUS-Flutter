import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/conversation_members_dao.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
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

    // 12 conversations: direct chats with p<i>, plus 4 groups of everyone.
    for (var i = 0; i < 12; i++) {
      final group = i >= 8;
      await db.insert('conversations', {
        'id': 'c$i',
        'type': group ? 'GROUP' : 'DIRECT',
        'title': group ? 'Group $i' : '',
        'created_at': '2026-10-16T09:00:00Z',
      });
      final members = group ? ['me', 'p0', 'p1', 'p2', 'p3'] : ['me', 'p$i'];
      for (final m in members) {
        await db.insert('conversation_members', {
          'conversation_id': 'c$i',
          'user_id': m,
          'role': 'MEMBER',
          'joined_at': '2026-10-16T09:00:00Z',
          if (m == 'me') 'last_read_seq_id': i.isEven ? 2 : 0,
        });
      }
      for (var seq = 1; seq <= 3; seq++) {
        await db.insert('messages', {
          'local_id': 'c$i-m$seq',
          'conversation_id': 'c$i',
          'sender_id': group ? 'p${seq % 4}' : 'p$i',
          'seq_id': seq,
          'text': 'hello $seq in c$i',
          'status': 'DELIVERED',
          'created_at': '2026-10-16T09:00:0${seq}Z',
          'updated_at': '2026-10-16T09:00:0${seq}Z',
        });
      }
    }
    for (var i = 0; i < 8; i++) {
      await db.insert('users', {
        'id': 'p$i',
        'display_name': 'Person $i',
        'fetched_at': '2026-10-16T09:00:00Z',
      });
    }
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  test('batched member lookups equal the one-per-conversation queries',
      () async {
    const dao = ConversationMembersDao();
    final ids = [for (var i = 0; i < 12; i++) 'c$i'];
    final batched = await dao.getMembersForConversations(ids);
    for (final id in ids) {
      final single = await dao.getMembers(id);
      expect(
        batched[id]!.map((m) => m.userId).toList(),
        single.map((m) => m.userId).toList(),
        reason: id,
      );
    }

    final mine = await dao.getMembershipsOf('me', ids);
    for (final id in ids) {
      expect(
        mine[id]?.lastReadSeqId,
        (await dao.getMember(id, 'me'))?.lastReadSeqId,
        reason: id,
      );
    }
    expect(await dao.getMembershipsOf('me', ['missing']), isEmpty);
  });

  test('batched user lookup equals single lookups and skips unknown ids',
      () async {
    const dao = UsersDao();
    final batched = await dao.getUsersByIds(['p1', 'p5', 'nobody', 'p1', '']);
    expect(batched.keys.toSet(), {'p1', 'p5'});
    expect(batched['p5']!.displayName,
        (await dao.getUserById('p5'))!.displayName);
  });

  test('the cached chat list keeps its names, previews and unread counts',
      () async {
    final client = MockClient((_) async => http.Response('{}', 503));
    final service = ChatService(
      client: client,
      workspace: WorkspaceService(client: client),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => OfflineConnectivity(),
      webSocketConnector: (url, headers) =>
          Future<WebSocket>.error(const SocketException('offline')),
    );

    final list = await service.getCachedConversations();
    final byId = {for (final c in list) c.id: c};

    expect(list, hasLength(12));
    for (var i = 0; i < 8; i++) {
      expect(byId['c$i']!.name, 'Person $i', reason: 'direct chat title');
    }
    expect(byId['c9']!.name, 'Group 9');
    expect(byId['c3']!.lastMessage, contains('hello 3 in c3'));
    // last_read 2 (even) -> 1 unread of 3; last_read 0 (odd) -> 3 unread.
    expect(byId['c2']!.unreadCount, 1);
    expect(byId['c3']!.unreadCount, 3);

    final cached = await service.loadCachedMessages('c9');
    expect(cached.map((m) => m.senderName).toSet(),
        containsAll(['Person 1', 'Person 2', 'Person 3']));

    await service.dispose();
  });
}
