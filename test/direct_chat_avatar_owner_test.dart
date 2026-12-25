// In a one-to-one chat each person's avatar is their own photo or the default
// avatar, never the other person's photo.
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
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/screens/conversation_management.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/conversation_avatar.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/cover_resize_image.dart';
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

/// Who has which photo ('' = none), and each photo's bytes.
class Photos implements AvatarCacheNetwork {
  Photos(this.ids, this.bytes);
  final Map<String, String> ids;
  final Map<String, Uint8List> bytes;
  @override
  Future<String> fetchPhotoId(String userId) async => ids[userId] ?? '';
  @override
  Future<Uint8List> downloadPhoto(String photoId) async =>
      bytes[photoId] ?? (throw StateError('no such photo'));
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

/// The real service, with live events sent by the test.
class LiveChatService extends ChatService {
  LiveChatService({
    required http.Client super.client,
    required WorkspaceService super.workspace,
    required AuthSession super.authSession,
    required super.connectivityFactory,
    required super.webSocketConnector,
  });
  final live = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get frames => live.stream;
}

/// A valid 1x1 PNG of one colour, so no two photos share their bytes.
Uint8List png(int r, int g, int b) {
  int crc(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final byte in data) {
      c ^= byte;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
    }
    return c ^ 0xFFFFFFFF;
  }

  List<int> u32(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
  List<int> chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    return [...u32(data.length), ...body, ...u32(crc(body))];
  }

  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    ...chunk('IHDR', [...u32(1), ...u32(1), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', zlib.encode([0, r, g, b])),
    ...chunk('IEND', const []),
  ]);
}

final mine = png(200, 0, 0);
final saras = png(0, 200, 0);
final omars = png(0, 0, 200);
final broken = Uint8List.fromList(List.filled(64, 7));

const me = '11111111-1111-4111-8111-111111111111';
const sara = '22222222-2222-4222-8222-222222222222';
const omar = '33333333-3333-4333-8333-333333333333';
const myPhoto = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const saraPhoto = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const omarPhoto = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

ChatConversation chatWith(String id, String peer, String name) =>
    ChatConversation(
      id: id,
      name: name,
      avatarUrl: '',
      lastMessage: '',
      timestamp: DateTime(2026, 10, 16),
      unreadCount: 0,
      isOnline: false,
      type: ChatType.direct,
      // The signed-in user comes first, as for a chat they started.
      members: [
        for (final (who, label) in [(me, 'Manal'), (peer, name)])
          ChatMember(
            userId: who,
            username: '',
            displayName: label,
            avatarUrl: '',
            role: ConversationRole.member,
            isMe: who == me,
          ),
      ],
    );

final saraChat = chatWith('c1', sara, 'Sara Ahmed');
final omarChat = chatWith('c2', omar, 'Omar Haddad');

/// The photos drawn inside [area].
List<Uint8List> photosIn(WidgetTester tester, Finder area) => [
  for (final image in tester.widgetList<Image>(
    find.descendant(of: area, matching: find.byType(Image)),
  ))
    ?_bytesOf(image.image),
];

Uint8List? _bytesOf(ImageProvider provider) => switch (provider) {
  MemoryImage(:final bytes) => bytes,
  ResizeImage(:final imageProvider) => _bytesOf(imageProvider),
  CoverResizeImage(:final image) => _bytesOf(image),
  _ => null,
};

final header = find.byType(ConversationHeaderAvatar);
Finder initials(Finder area, String text) =>
    find.descendant(of: area, matching: find.text(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late LiveChatService service;
  void Function(FlutterErrorDetails)? originalOnError;

  Future<void> start(
    WidgetTester tester, {
    Map<String, String> ids = const {},
    Map<String, Uint8List> extra = const {},
  }) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor(me)});
    ChatService.clearAllCachedIdentities();
    UserAvatarCache.instance = UserAvatarCache(
      network: Photos(ids, {
        myPhoto: mine,
        saraPhoto: saras,
        omarPhoto: omars,
        ...extra,
      }),
      store: NoStore(),
    );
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
    originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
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
      AppDatabase.instance.attachDatabaseForTesting(db, me);
      for (final (id, peer, name) in [
        ('c1', sara, 'Sara Ahmed'),
        ('c2', omar, 'Omar Haddad'),
      ]) {
        await db.insert('conversations', {
          'id': id,
          'type': 'DIRECT',
          'title': name,
          'created_at': '2026-10-16T09:00:00Z',
        });
        for (final user in [me, peer]) {
          await db.insert('conversation_members', {
            'conversation_id': id,
            'user_id': user,
            'role': 'MEMBER',
            'joined_at': '2026-10-16T09:00:00Z',
          });
        }
        // A voice message from each side: they show their sender's photo.
        for (final (seq, sender) in [(1, me), (2, peer)]) {
          await db.insert('messages', {
            'local_id': '$id-m$seq',
            'conversation_id': id,
            'sender_id': sender,
            'seq_id': seq,
            'text': '',
            'asset_id': '$id-a$seq',
            'status': 'DELIVERED',
            'created_at': '2026-10-16T09:00:0${seq}Z',
            'updated_at': '2026-10-16T09:00:0${seq}Z',
          });
          await db.insert('asset_cache', {
            'asset_id': '$id-a$seq',
            'file_name': 'voice_$seq.m4a',
            'mime_type': 'audio/mp4',
            'size_bytes': 1000,
            'download_state': 'NOT_DOWNLOADED',
          });
        }
      }
      final client = MockClient((_) => throw http.ClientException('offline'));
      service = LiveChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );
    });
  }

  Future<void> settle(WidgetTester tester, [int steps = 40]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.live.close();
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;
  }

  Future<void> open(WidgetTester tester, ChatConversation chat) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChatDetailScreen(
          key: ValueKey(chat.id),
          chat: chat,
          service: service,
        ),
      ),
    );
    await settle(tester);
  }

  Finder bubbleOf(bool isMe) => find.byWidgetPredicate(
    (w) => w is ConversationMessageBubble && w.message.isMe == isMe,
  );

  for (final (name, ids) in [
    ('1. both have a photo', {me: myPhoto, sara: saraPhoto}),
    ('2. only I have a photo', {me: myPhoto}),
    ('3. only the other person has a photo', {sara: saraPhoto}),
    ('4. nobody has a photo', <String, String>{}),
  ]) {
    testWidgets('conversation, $name', (tester) async {
      await start(tester, ids: ids);
      await open(tester, saraChat);
      final inHeader = photosIn(tester, header);
      final headerInitials = initials(header, 'SA').evaluate().length;
      final myBubbles = bubbleOf(true).evaluate().length;
      final theirBubbles = bubbleOf(false).evaluate().length;
      final onMine = photosIn(tester, bubbleOf(true));
      final onTheirs = photosIn(tester, bubbleOf(false));
      await finish(tester);

      expect((myBubbles, theirBubbles), (1, 1));
      expect(inHeader, ids.containsKey(sara) ? [saras] : isEmpty);
      expect(headerInitials, ids.containsKey(sara) ? 0 : 1);
      expect(onMine, ids.containsKey(me) ? [mine] : isEmpty);
      expect(onTheirs, ids.containsKey(sara) ? [saras] : isEmpty);
    });
  }

  testWidgets('5. a photo that is not an image, or does not download, '
      'shows the default avatar', (tester) async {
    await start(
      tester,
      ids: {me: myPhoto, sara: 'broken-photo', omar: 'missing-photo'},
      extra: {'broken-photo': broken},
    );
    await open(tester, saraChat);
    final brokenInitials = initials(header, 'SA').evaluate().length;
    final brokenShowsMine = photosIn(tester, header).contains(mine);
    await open(tester, omarChat);
    final missingInitials = initials(header, 'OH').evaluate().length;
    final missingPhotos = photosIn(tester, header);
    await finish(tester);

    expect(brokenInitials, 1);
    expect(brokenShowsMine, isFalse);
    expect(missingInitials, 1);
    expect(missingPhotos, isEmpty);
  });

  testWidgets('6 + 7. switching chats and coming back keeps each photo '
      'with its owner', (tester) async {
    await start(tester, ids: {me: myPhoto, omar: omarPhoto});
    final seen = <List<Uint8List>>[];
    for (final chat in [saraChat, omarChat, saraChat, omarChat]) {
      await open(tester, chat);
      seen.add(photosIn(tester, header));
    }
    await finish(tester);

    expect(seen, [
      isEmpty,
      [omars],
      isEmpty,
      [omars],
    ]);
  });

  testWidgets('contact info after a live conversation update shows the other '
      'person, not me', (tester) async {
    await start(tester, ids: {me: myPhoto});
    await open(tester, saraChat);
    service.live.add({
      'type': 'CONVERSATION_UPDATED',
      'conversation': {
        'conversation_id': 'c1',
        'title': 'Sara Ahmed',
        'type': 'DIRECT',
        // As the server sends it: ids and roles, nothing about who I am.
        'members': [
          {'user_id': me, 'role': 'MEMBER'},
          {'user_id': sara, 'role': 'MEMBER'},
        ],
      },
    });
    await settle(tester, 10);
    final afterUpdate = photosIn(tester, header);
    await tester.tap(header);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final info = find.byType(ConversationManagementScreen);
    final opened = info.evaluate().length;
    final firstFrame = photosIn(tester, info);
    await settle(tester);
    final later = photosIn(tester, info);
    await finish(tester);

    expect(opened, 1);
    expect(afterUpdate, isEmpty);
    expect(firstFrame, isEmpty);
    expect(later, isEmpty);
  });

  testWidgets('chat list: my new photo does not appear on the chats of people '
      'without one', (tester) async {
    final newPhoto = png(9, 9, 9);
    await start(tester, ids: {me: myPhoto, omar: omarPhoto});
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ChatScreen(service: service))),
    );
    await settle(tester);
    // What Edit profile does after an upload.
    await tester.runAsync(() async {
      await UserAvatarCache.instance.photoFor(me);
      await UserAvatarCache.instance.updateUserPhoto(
        me,
        'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        newPhoto,
      );
    });
    await settle(tester);
    Finder row(String id) => find.byWidgetPredicate(
      (w) => w is ChatListAvatar && w.chat.id == id,
    );
    final rows = (row('c1').evaluate().length, row('c2').evaluate().length);
    final onSara = photosIn(tester, row('c1'));
    final onOmar = photosIn(tester, row('c2'));
    await finish(tester);

    expect(rows, (1, 1));
    expect(onSara, isEmpty);
    expect(onOmar, [omars]);
  });
}
