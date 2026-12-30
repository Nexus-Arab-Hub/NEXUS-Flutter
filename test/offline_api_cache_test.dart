import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/offline_api_cache.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class NoopUsersDao extends Fake implements UsersDao {
  @override
  Future<void> upsertUser(UserRow user) async {}
}

String jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

const base = 'http://localhost:8080';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;
  late OfflineApiCache cache;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('u1')});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        singleInstance: false,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    cache = OfflineApiCache(database: () async => db);
  });

  tearDown(() => db.close());

  /// A server that answers [body] until [online] is turned off.
  ({OfflineFallbackClient client, List<String> sent, void Function(bool) setOnline})
      server(Map<String, String> bodies) {
    var online = true;
    final sent = <String>[];
    final client = OfflineFallbackClient(
      MockClient((request) async {
        if (!online) throw const SocketException('offline');
        sent.add(request.url.path);
        final body = bodies[request.url.path];
        return body == null
            ? http.Response('{"error":"not found"}', 404)
            : http.Response(body, 200);
      }),
      cache: cache,
    );
    return (client: client, sent: sent, setOnline: (v) => online = v);
  }

  test('a saved answer is served only when the server cannot be reached',
      () async {
    final s = server({'/api/v1/workspaces': '{"workspaces":[{"id":"w1"}]}'});
    final url = Uri.parse('$base/api/v1/workspaces?page=1&page_size=50');

    final live = await s.client.get(url);
    expect(live.statusCode, 200);
    expect(live.headers[offlineCacheHeader], isNull);
    await Future<void>.delayed(Duration.zero); // the write

    s.setOnline(false);
    final saved = await s.client.get(url);
    expect(saved.statusCode, 200);
    expect(saved.body, '{"workspaces":[{"id":"w1"}]}');
    expect(saved.headers[offlineCacheHeader], '1');

    // Another page was never saved: the failure stands.
    expect(
      () => s.client.get(Uri.parse('$base/api/v1/workspaces?page=2')),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('only the listed read-only paths are kept', () {
    bool ok(String path) => OfflineApiCache.cacheable(Uri.parse('$base$path'));
    expect(ok('/api/v1/workspaces'), isTrue);
    expect(ok('/api/v1/workspaces/w1'), isTrue);
    expect(ok('/api/v1/workspaces/w1/tasks'), isTrue);
    expect(ok('/api/v1/workspaces/w1/role'), isTrue);
    expect(ok('/api/v1/workspaces/w1/announcements'), isTrue);
    expect(ok('/api/v1/tasks/t1/submissions/me'), isTrue);
    expect(ok('/api/v1/conversations'), isFalse);
    expect(ok('/api/v1/users/u1'), isFalse);
    expect(ok('/api/v1/tasks/t1/submissions'), isFalse);
  });

  test('failed answers are not saved over a good one', () async {
    var status = 200;
    final client = OfflineFallbackClient(
      MockClient((request) async {
        if (status == 0) throw const SocketException('offline');
        return http.Response(status == 200 ? '{"role":"ADMIN"}' : '{}', status);
      }),
      cache: cache,
    );
    final url = Uri.parse('$base/api/v1/workspaces/w1/role');
    await client.get(url);
    await Future<void>.delayed(Duration.zero);
    status = 500;
    expect((await client.get(url)).statusCode, 500);
    status = 0;
    expect((await client.get(url)).body, '{"role":"ADMIN"}');
  });

  test('a pending response cannot populate another account cache', () async {
    final pending = Completer<http.Response>();
    final client = OfflineFallbackClient(
      MockClient((_) => pending.future),
      cache: cache,
    );
    final response = client.get(Uri.parse('$base/api/v1/workspaces'));
    await TokenStorage().saveTokens(accessToken: jwt('u2'), refreshToken: 'r');
    pending.complete(http.Response('{"workspaces":[]}', 200));
    await response;
    await Future<void>.delayed(Duration.zero);
    expect(await cache.read('/api/v1/workspaces'), isNull);
  });

  test('denial removes all cached list pages before the next preview', () async {
    const path = '/api/v1/workspaces';
    await cache.write('$path?page=1', '{}');
    await cache.write('$path?page=2', '{}');
    await cache.write('$path/w1', '{}');
    final client = OfflineFallbackClient(
      MockClient((_) async {
        await TokenStorage().saveTokens(accessToken: jwt('u1'), refreshToken: 'r');
        return http.Response('{}', 403);
      }),
      cache: cache,
    );
    final denied = await client.get(
      Uri.parse('$base$path?page=2'),
      headers: {'Authorization': 'Bearer ${jwt('u1')}'},
    );
    expect(denied.statusCode, 403);
    expect(await cache.read('$path?page=1'), isNull);
    expect(await cache.read('$path?page=2'), isNull);
    expect(await cache.read('$path/w1'), isNotNull);
  });

  test('cache-only runs never reach the network', () async {
    final s = server({'/api/v1/workspaces/w1': '{"workspace":{"id":"w1"}}'});
    final url = Uri.parse('$base/api/v1/workspaces/w1');
    await s.client.get(url);
    await Future<void>.delayed(Duration.zero);
    s.sent.clear();

    final body = await OfflineApiCache.runCacheOnly(
      () async => (await s.client.get(url)).body,
    );
    expect(body, '{"workspace":{"id":"w1"}}');
    expect(s.sent, isEmpty);
    expect(
      OfflineApiCache.runCacheOnly(
        () => s.client.get(Uri.parse('$base/api/v1/workspaces/w2')),
      ),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('upgrading a version 10 database adds the cache table', () async {
    final old = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    Future<Set<Object?>> names() async => {
      for (final row in await old.rawQuery('SELECT name FROM sqlite_master'))
        row['name'],
    };
    // As version 10 left it: today's tables without what came later.
    await AppDatabase.createSchema(old);
    const later = {
      'api_cache',
      'idx_messages_search_time',
      'idx_messages_search_chat_time',
    };
    await old.execute('DROP TABLE api_cache');
    await old.execute('DROP INDEX idx_messages_search_time');
    await old.execute('DROP INDEX idx_messages_search_chat_time');
    for (final column in ['delivered_inferred', 'read_inferred']) {
      await old.execute('ALTER TABLE message_receipts DROP COLUMN $column');
    }
    await old.insert('messages', {
      'local_id': 'm1',
      'conversation_id': 'c1',
      'sender_id': 'me',
      'text': 'kept',
      'status': 'SENT',
      'created_at': '2026-10-01T09:00:00Z',
      'updated_at': '2026-10-01T09:00:00Z',
    });
    expect((await names()).intersection(later), isEmpty);

    await AppDatabase.upgradeSchema(old, 10);

    expect(await names(), containsAll(later));
    final receipts = await old.rawQuery('PRAGMA table_info(message_receipts)');
    expect(
      receipts.map((column) => column['name']),
      containsAll(['delivered_inferred', 'read_inferred']),
    );
    expect((await old.query('messages')).single['text'], 'kept');
    await old.close();
  });

  test('Home still shows deadlines offline, from what was saved', () async {
    final s = server({
      '/api/v1/workspaces': '{"workspaces":[{"id":"w1","name":"Networks"}]}',
      '/api/v1/workspaces/w1/role': '{"role":"MEMBER"}',
      '/api/v1/workspaces/w1/tasks': jsonEncode({
        'tasks': [
          {
            'id': 't1',
            'workspace_id': 'w1',
            'title': 'Lab 1',
            'deadline': '2026-12-30T10:00:00Z',
            'is_delivered': true,
          },
        ],
      }),
      '/api/v1/workspaces/w1/announcements': '{"announcements":[]}',
    });
    final profiles = MockClient((_) async =>
        http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200));
    final home = ApiHomeService(
      userService: UserService(client: profiles, usersDao: NoopUsersDao()),
      workspaceService: WorkspaceService(client: s.client),
    );

    final online = await home.fetchHomeData();
    expect(online.upcomingDeadlines.map((d) => d.id), ['t1']);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Cold start: the saved Home, with no request at all.
    s.sent.clear();
    final saved = await home.fetchCachedHomeData();
    expect(saved.upcomingDeadlines.map((d) => d.id), ['t1']);
    expect(saved.workspaces.single.title, 'Networks');
    expect(s.sent, isEmpty);

    // Offline: the normal refresh falls back to the saved answers.
    s.setOnline(false);
    final offline = await home.fetchHomeData();
    expect(offline.upcomingDeadlines.map((d) => d.id), ['t1']);
  });

  test('track says when an answer came from the saved copy', () async {
    final s = server({'/api/v1/workspaces/w1/role': '{"role":"ADMIN"}'});
    final url = Uri.parse('$base/api/v1/workspaces/w1/role');

    final live = await OfflineApiCache.track(() => s.client.get(url));
    expect(live.savedAt, isNull);
    await Future<void>.delayed(Duration.zero);

    s.setOnline(false);
    final before = DateTime.now().add(const Duration(seconds: 1));
    final saved = await OfflineApiCache.track(() => s.client.get(url));
    expect(saved.value.body, '{"role":"ADMIN"}');
    expect(saved.savedAt, isNotNull);
    expect(saved.savedAt!.isBefore(before), isTrue);
  });

  test('Home data says it is saved, offline, and not when live', () async {
    final s = server({
      '/api/v1/workspaces': '{"workspaces":[{"id":"w1","name":"Networks"}]}',
      '/api/v1/workspaces/w1/role': '{"role":"MEMBER"}',
      '/api/v1/workspaces/w1/tasks': '{"tasks":[]}',
      '/api/v1/workspaces/w1/announcements': '{"announcements":[]}',
    });
    final profiles = MockClient((_) async =>
        http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200));
    final home = ApiHomeService(
      userService: UserService(client: profiles, usersDao: NoopUsersDao()),
      workspaceService: WorkspaceService(client: s.client),
    );

    expect((await home.fetchHomeData()).savedAt, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect((await home.fetchCachedHomeData()).savedAt, isNotNull);

    s.setOnline(false);
    expect((await home.fetchHomeData()).savedAt, isNotNull);
    s.setOnline(true);
    expect((await home.fetchHomeData()).savedAt, isNull);
  });
}
