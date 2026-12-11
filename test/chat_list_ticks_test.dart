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
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/message_status_tick.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OnlineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;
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

/// Local gateway: answers SYNC_CONVERSATION with [batchFor], acks sends
/// with increasing seq ids, and lets a test push frames.
class Gateway {
  late HttpServer _server;
  final Map<String, Map<String, dynamic>> batchFor = {};
  final frames = <Map<String, dynamic>>[];
  final _sockets = <WebSocket>[];
  int nextAckSeq = 1;

  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  Future<void> push(Map<String, dynamic> frame) async {
    for (final s in _sockets) {
      s.add(jsonEncode(frame));
    }
  }

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      _sockets.add(socket);
      socket.listen((data) {
        final frame = jsonDecode(data as String) as Map<String, dynamic>;
        frames.add(frame);
        if (frame['type'] == 'SYNC_CONVERSATION') {
          final conv = frame['conversation_id'] as String;
          socket.add(jsonEncode(batchFor[conv] ??
              {'type': 'BATCH_PUSH', 'messages': [], 'has_more': false}));
        } else if (frame['type'] == 'SEND_MESSAGE') {
          socket.add(jsonEncode({
            'type': 'SEND_ACK',
            'local_id': frame['local_id'],
            'seq_id': nextAckSeq++,
            'status': 'SENT',
          }));
        }
      }, onDone: () => _sockets.remove(socket));
    });
  }

  Future<void> stop() => _server.close(force: true);
}

Map<String, dynamic> batch({
  Map<String, int> delivered = const {},
  Map<String, int> reads = const {},
}) =>
    {
      'type': 'BATCH_PUSH',
      'messages': <Object>[],
      if (reads.isNotEmpty)
        'messages_reads': [
          for (final e in reads.entries)
            {'user_id': e.key, 'last_read_seq_id': e.value},
        ],
      if (delivered.isNotEmpty)
        'messages_delivered': [
          for (final e in delivered.entries)
            {'user_id': e.key, 'last_synced_seq_id': e.value},
        ],
      'has_more': false,
    };

Map<String, dynamic> receipt(String type, String conv, String member, int seq) =>
    {'type': type, 'conversation_id': conv, 'sender_id': member, 'seq_id': seq};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late Gateway gateway;
  late ChatService service;

  /// Conversations: id -> other members.
  final rosters = <String, List<String>>{};

  Future<void> seedConversation(String id, List<String> others) async {
    rosters[id] = others;
    await db.insert('conversations', {
      'id': id,
      'type': others.length > 1 ? 'GROUP' : 'DIRECT',
      'title': 'Chat $id',
      'created_at': '2026-11-01T09:00:00Z',
    });
    for (final user in ['me', ...others]) {
      await db.insert('conversation_members', {
        'conversation_id': id,
        'user_id': user,
        'role': 'MEMBER',
        'joined_at': '2026-11-01T09:00:00Z',
      });
    }
  }

  var minute = 0;
  Future<void> seedMessage(
    String conv,
    int seq, {
    String from = 'me',
    String status = 'SENT',
    String? text,
  }) async {
    minute++;
    final at = DateTime.utc(2026, 11, 22, 9, minute).toIso8601String();
    await db.insert('messages', {
      'local_id': '$conv-$seq',
      'conversation_id': conv,
      'sender_id': from,
      'seq_id': seq,
      'text': text ?? '$conv message $seq',
      'status': status,
      'created_at': at,
      'updated_at': at,
    });
    await db.update(
      'conversation_members',
      {'last_synced_seq_id': seq},
      where: 'conversation_id = ? AND user_id = ?',
      whereArgs: [conv, 'me'],
    );
  }

  Future<void> setReadReceipts(bool on) => PrivacySettingsStore.update(
        PrivacySettings(
          avatarVisibility: 0,
          phoneVisibility: 0,
          emailVisibility: 0,
          lastSeenVisibility: 0,
          readReceiptsEnabled: on,
          findByUsername: true,
        ),
      );

  http.Client rest() => MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/conversations') {
          return http.Response(
            jsonEncode({
              'conversations': [
                for (final e in rosters.entries)
                  {
                    'id': e.key,
                    'type': e.value.length > 1 ? 'GROUP' : 'DIRECT',
                    'title': 'Chat ${e.key}',
                    'members': [
                      for (final u in ['me', ...e.value])
                        {'user_id': u, 'role': 'MEMBER'},
                    ],
                  },
              ],
            }),
            200,
          );
        }
        final one = RegExp(r'^/api/v1/conversations/([^/]+)$')
            .firstMatch(request.url.path);
        if (request.method == 'GET' && one != null) {
          final id = one.group(1)!;
          final others = rosters[id];
          if (others == null) return http.Response('{}', 404);
          return http.Response(
            jsonEncode({
              'id': id,
              'type': others.length > 1 ? 'GROUP' : 'DIRECT',
              'title': 'Chat $id',
              'members': [
                for (final u in ['me', ...others])
                  {'user_id': u, 'role': 'MEMBER'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

  setUp(() {
    ChatService.clearAllCachedIdentities();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    UserAvatarCache.instance =
        UserAvatarCache(network: HangingAvatarNetwork(), store: NoStore());
    rosters.clear();
    minute = 0;
    // Plugins the chat screen starts have no platform side in tests: the
    // audio player and recorder (incl. per-player event channels with
    // random ids) and notifications answer with an empty success.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) async {
      if (channel.startsWith('xyz.luan/audioplayers') ||
          channel.startsWith('com.llfbandit.record') ||
          channel.startsWith('dexterous.com/flutter/local_notifications')) {
        return const StandardMethodCodec().encodeSuccessEnvelope(null);
      }
      return handler == null ? null : await handler(message);
    };
    addTearDown(() => messenger.allMessagesHandler = null);
  });

  Future<void> boot(WidgetTester tester, Future<void> Function() seed) async {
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
      gateway = Gateway();
      await gateway.start();
      final client = rest();
      service = ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OnlineConnectivity(),
        webSocketConnector: (url, headers) =>
            WebSocket.connect(gateway.url, headers: headers),
      );
      await seed();
    });
  }

  /// Lets [ms] of real time pass in short slices, drawing frames between
  /// them. Work started by the screen runs on the test's fake clock and
  /// only advances while frames are pumped, so real time and frames must
  /// alternate (a long real-time wait alone can deadlock on SQLite).
  Future<void> wait(WidgetTester tester, [int ms = 300]) async {
    for (var elapsed = 0; elapsed < ms; elapsed += 10) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// Starts [start] and alternates real time with frames until it is done.
  Future<T> drive<T>(WidgetTester tester, Future<T> Function() start) async {
    var done = false;
    T? result;
    Object? error;
    await tester.runAsync(() async {
      start().then((value) {
        result = value;
        done = true;
      }, onError: (Object e) {
        error = e;
        done = true;
      });
    });
    for (var i = 0; i < 600 && !done; i++) {
      await wait(tester, 10);
    }
    if (!done) fail('timed out');
    if (error != null) throw error!;
    return result as T;
  }

  Future<void> pumpList(WidgetTester tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(400, 1600) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ChatScreen(service: service)),
    ));
    // The rows come in with a staggered entrance: wait until they are all
    // drawn (and their live connection is up).
    for (var i = 0; i < 40; i++) {
      await wait(tester, 100);
      if (find.byType(ChatListItem).evaluate().length >= rosters.length) {
        break;
      }
    }
    await wait(tester, 300);
  }

  Future<void> shutdown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await wait(tester, 200);
    await drive(tester, () async {
      await service.dispose();
      await gateway.stop();
    });
    await wait(tester, 200);
    await drive(tester, () => db.close());
    // Let the disposed service's retry/backoff timers on the fake clock run
    // out.
    await tester.pump(const Duration(minutes: 5));
  }

  /// The tick on a conversation's row: (icon, label, colour), or null.
  (IconData, String, Color)? tickOf(WidgetTester tester, String conv) {
    final found = find.descendant(
      of: find.byKey(ValueKey(conv)),
      matching: find.byKey(const ValueKey('chat-list-tick')),
    );
    if (found.evaluate().isEmpty) return null;
    final icon = tester.widget<Icon>(found);
    return (icon.icon!, icon.semanticLabel!, icon.color!);
  }

  bool isGrey((IconData, String, Color)? tick) =>
      tick != null && tick.$3 != chatListReadTickColor(NexusPalette.light);
  bool isRed((IconData, String, Color)? tick) =>
      tick != null && tick.$3 == chatListReadTickColor(NexusPalette.light);

  testWidgets('1-4: Sent one grey check, Delivered two grey, Read two blue; '
      'an incoming last message has none', (tester) async {
    await boot(tester, () async {
      await setReadReceipts(true);
      await seedConversation('sent', ['peer']);
      await seedMessage('sent', 1, status: 'SENT');
      await seedConversation('delivered', ['peer']);
      await seedMessage('delivered', 1, status: 'DELIVERED');
      await seedConversation('read', ['peer']);
      await seedMessage('read', 1, status: 'READ');
      await seedConversation('incoming', ['peer']);
      await seedMessage('incoming', 1, status: 'READ');
      await seedMessage('incoming', 2, from: 'peer', status: 'DELIVERED');
    });
    await pumpList(tester);

    final sent = tickOf(tester, 'sent');
    expect(sent?.$1, Icons.done_rounded);
    expect(sent?.$2, 'Sent');
    expect(isGrey(sent), isTrue);

    final delivered = tickOf(tester, 'delivered');
    expect(delivered?.$1, Icons.done_all_rounded);
    expect(delivered?.$2, 'Delivered');
    expect(isGrey(delivered), isTrue);

    final read = tickOf(tester, 'read');
    expect(read?.$1, Icons.done_all_rounded);
    expect(read?.$2, 'Read');
    expect(isRed(read), isTrue);

    expect(tickOf(tester, 'incoming'), isNull,
        reason: 'the last message is the peer\'s');
    // Preview, unread count and order are unchanged by the ticks.
    expect(find.text('incoming message 2'), findsOneWidget);
    expect(find.text('read message 1'), findsOneWidget);

    await shutdown(tester);
  });

  testWidgets('a read message is blue as soon as the list opens: the '
      'read-receipt setting loads without opening a chat first',
      (tester) async {
    await boot(tester, () async {
      // Not loaded in memory yet; the device has its cached copy (read
      // receipts on), as after an app restart.
      PrivacySettingsStore.clear();
      await db.insert('privacy_settings', {
        'user_id': 'me',
        'read_receipts_enabled': 1,
        'cached_at': '2026-11-24T08:00:00Z',
      });
      await seedConversation('read', ['peer']);
      await seedMessage('read', 1, status: 'READ');
    });
    await pumpList(tester);
    await wait(tester, 500);

    final read = tickOf(tester, 'read');
    expect(read?.$2, 'Read');
    expect(isRed(read), isTrue,
        reason: 'was grey Delivered until a chat had been opened');

    await shutdown(tester);
  });

  testWidgets('read receipts off: a Read direct message shows grey '
      'Delivered, as in the chat; groups still show blue', (tester) async {
    await boot(tester, () async {
      await setReadReceipts(false);
      await seedConversation('direct', ['peer']);
      await seedMessage('direct', 1, status: 'READ');
      await seedConversation('group', ['p1', 'p2']);
      await seedMessage('group', 1, status: 'READ');
    });
    await pumpList(tester);

    final direct = tickOf(tester, 'direct');
    expect(direct?.$2, 'Delivered');
    expect(isGrey(direct), isTrue);
    expect(isRed(tickOf(tester, 'group')), isTrue);

    await shutdown(tester);
  });

  testWidgets('5: the recipient receives and reads while I stay on the '
      'list: the ticks update by themselves, my own echoes change nothing',
      (tester) async {
    await boot(tester, () async {
      await setReadReceipts(true);
      await seedConversation('d1', ['peer']);
      await seedMessage('d1', 1, from: 'peer', status: 'DELIVERED');
      await seedMessage('d1', 2, status: 'SENT');
    });
    await pumpList(tester);
    expect(tickOf(tester, 'd1')?.$2, 'Sent');

    await tester.runAsync(() async {
      await gateway.push(receipt('MESSAGE_READ', 'd1', 'me', 2));
      await gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'me', 2));
    });
    await wait(tester);
    expect(tickOf(tester, 'd1')?.$2, 'Sent', reason: 'my own echo');

    await tester.runAsync(
        () => gateway.push(receipt('MESSAGE_DELIVERED', 'd1', 'peer', 2)));
    await wait(tester);
    final delivered = tickOf(tester, 'd1');
    expect(delivered?.$2, 'Delivered');
    expect(isGrey(delivered), isTrue);

    await tester.runAsync(
        () => gateway.push(receipt('MESSAGE_READ', 'd1', 'peer', 2)));
    await wait(tester);
    final read = tickOf(tester, 'd1');
    expect(read?.$2, 'Read');
    expect(isRed(read), isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'no loading flash while updating');

    await shutdown(tester);
  });

  testWidgets('a message I send while on the list shows one check once the '
      'server accepts it', (tester) async {
    await boot(tester, () async {
      await seedConversation('d1', ['peer']);
      await seedMessage('d1', 1, from: 'peer', status: 'DELIVERED');
    });
    await pumpList(tester);
    expect(tickOf(tester, 'd1'), isNull);

    gateway.nextAckSeq = 2;
    await drive(tester, () => service.sendTextMessage(
          localId: 'new-1',
          conversationId: 'd1',
          text: 'on my way',
        ));
    await wait(tester, 500);

    expect(find.text('on my way'), findsOneWidget);
    expect(tickOf(tester, 'd1')?.$2, 'Sent');

    await shutdown(tester);
  });

  testWidgets('6: after a reconnect the right status is restored; my own '
      'cursors ahead of the recipient\'s keep one check', (tester) async {
    await boot(tester, () async {
      await setReadReceipts(true);
      await seedConversation('a', ['peer']);
      await seedMessage('a', 5, status: 'SENT');
      await seedConversation('b', ['peer']);
      await seedMessage('b', 5, status: 'SENT');
    });
    await pumpList(tester);

    // Reconnect sync: in "a" the recipient read everything; in "b" only my
    // own cursors moved (the reported incident).
    gateway.batchFor['a'] =
        batch(delivered: {'me': 5, 'peer': 5}, reads: {'me': 5, 'peer': 5});
    gateway.batchFor['b'] =
        batch(delivered: {'me': 5, 'peer': 4}, reads: {'me': 5, 'peer': 4});
    await drive(tester, () async {
      await service.syncConversation('a');
      await service.syncConversation('b');
    });
    await wait(tester);

    expect(tickOf(tester, 'a')?.$2, 'Read');
    expect(isRed(tickOf(tester, 'a')), isTrue);
    expect(tickOf(tester, 'b')?.$2, 'Sent');

    await shutdown(tester);
  });

  testWidgets('7-8: opening and closing a chat keeps the last message\'s '
      'status, and the chat shows the same status', (tester) async {
    await boot(tester, () async {
      await setReadReceipts(true);
      await seedConversation('d1', ['peer']);
      await seedMessage('d1', 1, from: 'peer', status: 'DELIVERED');
      await seedMessage('d1', 2, status: 'DELIVERED', text: 'see you soon');
    });
    await pumpList(tester);
    final before = tickOf(tester, 'd1');
    expect(before?.$2, 'Delivered');

    await tester.tap(find.text('see you soon'));
    final inChat = find.descendant(
      of: find.byType(ChatDetailScreen),
      matching: find.textContaining('see you soon', findRichText: true),
    );
    for (var i = 0; i < 60 && inChat.evaluate().isEmpty; i++) {
      await wait(tester, 100);
    }
    await wait(tester, 300);
    expect(find.byType(ChatDetailScreen), findsOneWidget);

    // The bubble of that message carries the same status.
    final bubbleTick = find.descendant(
      of: find.byType(ChatDetailScreen),
      matching: find.byWidgetPredicate(
        (w) => w is Icon && w.semanticLabel == 'Delivered',
      ),
    );
    expect(bubbleTick, findsWidgets);

    Navigator.of(tester.element(find.byType(ChatDetailScreen))).pop();
    await wait(tester, 800);
    expect(find.byType(ChatDetailScreen), findsNothing);

    final after = tickOf(tester, 'd1');
    expect(after?.$2, before?.$2,
        reason: 'reading the peer\'s message is my own read, not a receipt');
    expect(after?.$3, before?.$3);
    final stored = await drive(tester, () => db.query('messages',
        columns: ['status'], where: 'local_id = ?', whereArgs: ['d1-2']));
    expect(stored.single['status'], 'DELIVERED');

    await shutdown(tester);
  });
}
