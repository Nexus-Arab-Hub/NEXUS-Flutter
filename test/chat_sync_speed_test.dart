import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'attachment_outbox_test.dart' show FakeSocket, jwtFor;
import 'sync_delivery_recovery_test.dart' show OnlineConnectivity;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late ChatService chat;
  late FakeSocket socket;
  var closed = false;
  final frames = <Map<String, dynamic>>[];

  /// Conversations asked for so far, in order.
  List<String> asked() => [
    for (final f in frames)
      if (f['type'] == 'SYNC_CONVERSATION') f['conversation_id'] as String,
  ];

  Future<void> waitForAsked(int count) async {
    for (var i = 0; i < 200 && asked().length < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(asked(), hasLength(count));
  }

  /// The server's page for the sync that is waiting.
  void answer(String conversation, {int? seq, bool more = false}) =>
      socket.receive({
        'type': 'BATCH_PUSH',
        'messages': [
          if (seq != null)
            {
              'local_id': '$conversation-$seq',
              'conversation_id': conversation,
              'sender_id': 'peer',
              'seq_id': seq,
              'text': 'text $seq',
              'created_at': '2026-11-01T09:00:00Z',
            },
        ],
        'has_more': more,
      });

  setUp(() async {
    ChatService.clearAllCachedIdentities();
    SharedPreferences.setMockInitialValues({});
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
    frames.clear();
    chat = ChatService(
      client: MockClient((_) async => http.Response('{}', 503)),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => OnlineConnectivity(),
      webSocketConnector: (_, _) async => socket = FakeSocket(frames),
    );
    await chat.ensureConnected();
    // Let the catch-up of the (empty) list finish before seeding.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final id in ['a', 'b', 'open']) {
      await db.insert('conversations', {
        'id': id,
        'type': 'GROUP',
        'title': id,
        'created_at': '2026-11-01T09:00:00Z',
      });
      await db.insert('conversation_members', {
        'conversation_id': id,
        'user_id': 'me',
        'role': 'MEMBER',
        'joined_at': '2026-11-01T09:00:00Z',
      });
    }
  });

  tearDown(() async {
    if (!closed) await chat.dispose();
    closed = false;
    await db.close();
  });

  test('the open chat goes between two pages of a long catch-up', () async {
    final a = chat.syncConversation('a');
    final b = chat.syncConversation('b');
    await waitForAsked(1);
    final open = chat.syncConversation('open', priority: true);

    // One request at a time: replies do not say which chat they are for.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(asked(), ['a']);

    answer('a', seq: 1, more: true);
    await waitForAsked(2);
    expect(asked(), ['a', 'open']);
    answer('open', seq: 7);
    await open.timeout(const Duration(seconds: 3));

    await waitForAsked(3);
    expect(asked(), ['a', 'open', 'a']);
    expect(frames.last['last_seq_id'], 1, reason: 'a goes on where it was');
    answer('a', seq: 2);
    await waitForAsked(4);
    answer('b', seq: 3);
    await Future.wait([a, b]).timeout(const Duration(seconds: 3));

    final rows = await db.query('messages', orderBy: 'local_id');
    expect([for (final r in rows) r['local_id']], ['a-1', 'a-2', 'b-3', 'open-7']);
    final cursors = await db.query(
      'conversation_members',
      orderBy: 'conversation_id',
    );
    expect([for (final r in cursors) r['last_synced_seq_id']], [2, 3, 7]);
  });

  test('opening a chat already in line moves it to the front', () async {
    final a = chat.syncConversation('a');
    final b = chat.syncConversation('b');
    final waiting = chat.syncConversation('open');
    await waitForAsked(1);
    final opened = chat.syncConversation('open', priority: true);

    answer('a');
    await waitForAsked(2);
    expect(asked(), ['a', 'open']);
    answer('open');
    await Future.wait([waiting, opened]).timeout(const Duration(seconds: 3));
    await waitForAsked(3);
    answer('b');
    await Future.wait([a, b]).timeout(const Duration(seconds: 3));
    expect(asked(), ['a', 'open', 'b']);
  });

  test('closing ends the syncs still in line', () async {
    final all = [
      chat.syncConversation('a'),
      chat.syncConversation('b'),
      chat.syncConversation('open', priority: true),
    ];
    await waitForAsked(1);
    closed = true;
    await chat.dispose();
    await Future.wait(all).timeout(const Duration(seconds: 3));
    expect(asked(), hasLength(1));
  });

  test('message days are local, once each, without hidden messages', () async {
    final times = [
      DateTime(2026, 11, 1, 0, 10),
      DateTime(2026, 11, 1, 23, 50),
      DateTime(2026, 11, 2, 12),
      DateTime(2026, 11, 3, 12),
    ];
    for (final (i, time) in times.indexed) {
      final at = time.toUtc().toIso8601String();
      await db.insert('messages', {
        'local_id': 'd$i',
        'conversation_id': 'a',
        'sender_id': 'me',
        'seq_id': i + 1,
        'status': 'SENT',
        'created_at': at,
        'updated_at': at,
      });
    }
    await chat.messagesDao.hideMessageForMe('a', 4);
    expect(await chat.messagesDao.getMessageDays('a'), [
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 2),
    ]);
  });
}
