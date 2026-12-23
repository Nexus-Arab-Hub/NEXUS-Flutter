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
import 'package:nexus/screens/conversation_management.dart';
import 'package:nexus/screens/conversation_media_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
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

enum Server { hangs, offline }

ChatMember member(String id, {bool isMe = false, String name = ''}) =>
    ChatMember(
      userId: id,
      username: id,
      displayName: name,
      avatarUrl: '',
      role: ConversationRole.member,
      isMe: isMe,
    );

/// The chat as the chat list hands it over: name and members only.
final chat = ChatConversation(
  id: 'c1',
  name: 'Sara Ahmed',
  avatarUrl: '',
  lastMessage: '',
  timestamp: DateTime(2026, 10, 16),
  unreadCount: 0,
  isOnline: false,
  type: ChatType.direct,
  members: [member('me', isMe: true, name: 'Me'), member('sara', name: 'Sara Ahmed')],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late ChatService service;
  late List<String> requests;
  void Function(FlutterErrorDetails)? originalOnError;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    UserAvatarCache.instance =
        UserAvatarCache(network: HangingAvatarNetwork(), store: NoStore());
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
  });

  /// [messages] text messages (every 5th an attachment), optionally with
  /// cached attachment metadata, plus Sara's cached profile.
  Future<void> seed(
    WidgetTester tester, {
    required Server server,
    int messages = 30,
    bool attachmentMetadataCached = false,
    Duration? profileAge,
    String email = 'sara@uni.edu',
    http.Client? client,
  }) async {
    requests = [];
    // Audio plugins have no test implementation; only that is ignored (as
    // in the other chat-screen tests), every other error still fails.
    originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };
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
        'title': 'Sara Ahmed',
        'created_at': '2026-10-16T09:00:00Z',
      });
      for (final id in ['me', 'sara']) {
        await db.insert('conversation_members', {
          'conversation_id': 'c1',
          'user_id': id,
          'role': 'MEMBER',
          'joined_at': '2026-10-16T09:00:00Z',
        });
      }
      if (profileAge != null) {
        await db.insert('users', {
          'id': 'sara',
          'username': 'sara',
          'display_name': 'Sara Ahmed',
          'email': email,
          'phone': '+20 100 000',
          'bio': 'Teaching assistant',
          'fetched_at':
              DateTime.now().toUtc().subtract(profileAge).toIso8601String(),
        });
      }
      for (var seq = 1; seq <= messages; seq++) {
        final at = DateTime.utc(2026, 10, 16, 9).add(Duration(minutes: seq));
        final attachment = seq % 5 == 0;
        await db.insert('messages', {
          'local_id': 'm$seq',
          'conversation_id': 'c1',
          'sender_id': 'sara',
          'seq_id': seq,
          'text': attachment ? '' : 'cached message $seq',
          if (attachment) 'asset_id': 'a$seq',
          'status': 'DELIVERED',
          'created_at': at.toIso8601String(),
          'updated_at': at.toIso8601String(),
        });
        if (attachment && attachmentMetadataCached) {
          await db.insert('asset_cache', {
            'asset_id': 'a$seq',
            'file_name': 'notes$seq.pdf',
            'mime_type': 'application/pdf',
            'size_bytes': 1000,
            'download_state': 'NOT_DOWNLOADED',
          });
        }
      }
      final http.Client http_ = client ??
          MockClient((request) {
            requests.add('${request.method} ${request.url.path}');
            if (server == Server.hangs) {
              return Completer<http.Response>().future;
            }
            throw http.ClientException('offline');
          });
      service = ChatService(
        client: http_,
        workspace: WorkspaceService(client: http_),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );
    });
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;
  }

  /// One step: real time for SQLite to answer, then 10 ms of screen time.
  /// The screen's async work only continues on a pump, so each sequential
  /// local read costs about one step: N steps ≈ N reads, and the screen's
  /// clock (which drives the slow-read loader) advances 10 ms per read —
  /// close to a device, where a read takes well under that.
  Future<void> step(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }

  bool loaderShown() => find.byType(NexusLoader).evaluate().isNotEmpty;
  bool shows(String text) =>
      find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  group('opening a cached chat', () {
    testWidgets('server never answers, attachments not yet described: '
        'cached messages at once, no loader, no network wait', (tester) async {
      await seed(tester, server: Server.hangs);
      await tester.pumpWidget(
          MaterialApp(home: ChatDetailScreen(chat: chat, service: service)));

      var loaderSeen = false;
      int? shownAfterSteps;
      final requestsBeforeShown = <String>[];
      for (var i = 0; i < 60 && shownAfterSteps == null; i++) {
        await step(tester);
        loaderSeen |= loaderShown();
        if (shows('cached message')) {
          shownAfterSteps = i + 1;
          requestsBeforeShown.addAll(requests);
        }
      }
      // Keep watching a while: the loader must not appear later either.
      for (var i = 0; i < 40; i++) {
        await step(tester);
        loaderSeen |= loaderShown();
      }
      final headerName = shows('Sara Ahmed');
      await teardown(tester);

      expect(shownAfterSteps, isNotNull, reason: 'cached messages shown');
      expect(shownAfterSteps, lessThanOrEqualTo(40),
          reason: 'after local reads only (under the 400 ms slow-read '
              'threshold), not after a network timeout');
      expect(loaderSeen, isFalse, reason: 'no loader for a cached chat');
      expect(requestsBeforeShown,
          isNot(contains('POST /api/v1/conversations/download')),
          reason: 'attachment details are not fetched before showing');
      expect(headerName, isTrue);
    });

    testWidgets('offline: cached messages stay, never replaced by an error',
        (tester) async {
      await seed(tester, server: Server.offline);
      await tester.pumpWidget(
          MaterialApp(home: ChatDetailScreen(chat: chat, service: service)));
      var loaderSeen = false;
      for (var i = 0; i < 150; i++) {
        await step(tester);
        loaderSeen |= loaderShown();
      }
      final stillShown = shows('cached message 29');
      final errorCard = shows('Could not load messages');
      await teardown(tester);

      expect(stillShown, isTrue);
      expect(errorCard, isFalse);
      expect(loaderSeen, isFalse);
    });

    testWidgets('reopening a chat whose attachments are described locally '
        'asks the server for none of them', (tester) async {
      await seed(tester, server: Server.hangs, attachmentMetadataCached: true);
      await tester.pumpWidget(
          MaterialApp(home: ChatDetailScreen(chat: chat, service: service)));
      for (var i = 0; i < 20; i++) {
        await step(tester);
      }
      final downloads = requests
          .where((r) => r == 'POST /api/v1/conversations/download')
          .length;
      final shown = shows('cached message');
      await teardown(tester);

      expect(shown, isTrue);
      expect(downloads, 0);
    });

    testWidgets('a chat with nothing cached says it is checking, without a '
        'loader, while the server is slow', (tester) async {
      await seed(tester, server: Server.hangs, messages: 0);
      await tester.pumpWidget(
          MaterialApp(home: ChatDetailScreen(chat: chat, service: service)));
      var loaderSeen = false;
      for (var i = 0; i < 6; i++) {
        await step(tester);
        loaderSeen |= loaderShown();
      }
      final checking = shows('Checking for messages');
      final claimsEmpty = shows('No messages yet');
      await teardown(tester);

      expect(loaderSeen, isFalse);
      expect(checking, isTrue, reason: 'truthful: not known to be empty yet');
      expect(claimsEmpty, isFalse);
    });
  });

  group('Contact Info', () {
    Future<void> open(WidgetTester tester) => tester.pumpWidget(MaterialApp(
          home: ConversationManagementScreen(chat: chat, service: service),
        ));

    testWidgets('shared-media card is omitted when the history has no media',
        (tester) async {
      await seed(tester, server: Server.offline, messages: 4);
      await open(tester);
      for (var i = 0; i < 10; i++) {
        await step(tester);
      }
      final visible = shows('Media, links and docs');
      final hasThemePicker = shows('Chat theme');
      await teardown(tester);

      expect(visible, isFalse);
      expect(hasThemePicker, isFalse);
    });

    testWidgets('shared photos show no file name; files keep theirs', (
      tester,
    ) async {
      await seed(
        tester,
        server: Server.offline,
        messages: 10,
        attachmentMetadataCached: true,
      );
      await tester.runAsync(
        () => db.update(
          'asset_cache',
          {'file_name': 'scaled_41.jpg', 'mime_type': 'image/jpeg'},
          where: 'asset_id = ?',
          whereArgs: ['a10'],
        ),
      );
      await open(tester);
      for (var i = 0; i < 20 && !shows('notes5.pdf'); i++) {
        await step(tester);
      }
      final file = find.ancestor(
        of: find.text('notes5.pdf'),
        matching: find.byType(InkWell),
      );
      final photo = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Photo',
      );
      final sizes = [tester.getSize(photo), tester.getSize(file.first)];
      final photoName = shows('scaled_41.jpg');
      await teardown(tester);

      expect(photoName, isFalse);
      expect(sizes[0].height, sizes[1].height);
    });

    testWidgets('shared-media card previews actual cached documents',
        (tester) async {
      await seed(tester, server: Server.offline, messages: 5,
          attachmentMetadataCached: true);
      await open(tester);
      for (var i = 0; i < 20 && !shows('notes5.pdf'); i++) {
        await step(tester);
      }
      final visible = shows('Media, links and docs');
      final documentName = shows('notes5.pdf');
      await teardown(tester);

      expect(visible, isTrue);
      expect(documentName, isTrue);
    });

    testWidgets('a recently cached profile shows at once; the server never '
        'answers', (tester) async {
      await seed(tester,
          server: Server.hangs, profileAge: const Duration(minutes: 5));
      await open(tester);
      var loaderSeen = false;
      for (var i = 0; i < 6; i++) {
        await step(tester);
        loaderSeen |= loaderShown();
      }
      final name = shows('Sara Ahmed');
      final bio = shows('Teaching assistant');
      final email = shows('sara@uni.edu');
      await teardown(tester);

      expect(loaderSeen, isFalse);
      expect(name, isTrue);
      expect(bio, isTrue);
      expect(email, isTrue);
    });

    testWidgets('Contact Info hides the phone for now, even when it is '
        'shared; bio and email stay', (tester) async {
      await seed(tester,
          server: Server.hangs, profileAge: const Duration(minutes: 5));
      await open(tester);
      for (var i = 0; i < 6; i++) {
        await step(tester);
      }
      final phoneLabel = shows('Phone');
      final phoneNumber = shows('+20 100 000');
      final bioLabel = shows('Bio');
      final emailLabel = shows('Email');
      final email = shows('sara@uni.edu');
      await teardown(tester);

      expect(phoneLabel, isFalse);
      expect(phoneNumber, isFalse);
      expect(bioLabel, isTrue);
      expect(emailLabel, isTrue);
      expect(email, isTrue);
    });

    testWidgets('an old cached profile never shows its private fields; they '
        'are pending, then "not available" offline', (tester) async {
      await seed(tester,
          server: Server.hangs, profileAge: const Duration(hours: 3));
      await open(tester);
      var emailEverShown = false;
      for (var i = 0; i < 6; i++) {
        await step(tester);
        emailEverShown |= shows('sara@uni.edu') || shows('+20 100 000');
      }
      final name = shows('Sara Ahmed');
      final pending = find.text('…').evaluate().length;
      await teardown(tester);

      expect(name, isTrue, reason: 'name from the cache at once');
      expect(emailEverShown, isFalse);
      // The Phone row is hidden for now, so only bio and email.
      expect(pending, 2, reason: 'bio and email are pending');

      await seed(tester,
          server: Server.offline, profileAge: const Duration(hours: 3));
      await open(tester);
      for (var i = 0; i < 10; i++) {
        await step(tester);
        emailEverShown |= shows('sara@uni.edu');
      }
      final unavailable = find.text('Not available offline').evaluate().length;
      final stillNamed = shows('Sara Ahmed');
      await teardown(tester);

      expect(emailEverShown, isFalse);
      expect(unavailable, 2, reason: 'bio and email (phone is hidden)');
      expect(stillNamed, isTrue, reason: 'cached content stays offline');
    });

    testWidgets('the server\'s answer is what is shown: a field no longer '
        'shared reads "Not shared", never the old cached value',
        (tester) async {
      late http.Client client;
      client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/api/v1/conversations/c1')) {
          return http.Response(
            jsonEncode({
              'id': 'c1',
              'type': 'DIRECT',
              'title': '',
              'members': [
                {'user_id': 'me', 'role': 'MEMBER'},
                {'user_id': 'sara', 'role': 'MEMBER'},
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/api/v1/users/sara')) {
          return http.Response(
            jsonEncode({
              'user': {
                'id': 'sara',
                'username': 'sara',
                'display_name': 'Sara Ahmed',
                'bio': 'Teaching assistant',
                // email and phone no longer shared
              },
            }),
            200,
          );
        }
        if (path.endsWith('/api/v1/users/me')) {
          return http.Response(
            jsonEncode({'user': {'id': 'me', 'display_name': 'Me', 'bio': ''}}),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      await seed(tester,
          server: Server.hangs,
          profileAge: const Duration(hours: 3),
          client: client);
      await open(tester);
      var oldEmailShown = false;
      for (var i = 0; i < 20; i++) {
        await step(tester);
        oldEmailShown |= shows('sara@uni.edu');
      }
      final notShared = find.text('Not shared').evaluate().length;
      final bio = shows('Teaching assistant');
      await teardown(tester);

      expect(oldEmailShown, isFalse);
      expect(notShared, 1, reason: 'email, as the server says (phone is '
          'hidden)');
      expect(bio, isTrue);
    });
  });

  testWidgets('stickers are not listed on the media page; the indicator '
      'follows a drag', (
    tester,
  ) async {
    await seed(tester, server: Server.offline, messages: 5,
        attachmentMetadataCached: true);
    await tester.runAsync(() => db.update('asset_cache', {
      'file_name': 'sticker_5.png',
      'mime_type': 'image/png',
    }, where: 'asset_id = ?', whereArgs: ['a5']));
    await tester.pumpWidget(MaterialApp(
      home: ConversationMediaScreen(chat: chat, service: service),
    ));
    for (var i = 0; i < 20 && !shows('No media shared yet'); i++) {
      await step(tester);
    }

    final indicator = find.byKey(const ValueKey('segmented-tabs-indicator'));
    final initial = tester.getTopLeft(indicator).dx;
    final gesture = await tester.startGesture(const Offset(680, 420));
    await gesture.moveBy(const Offset(-150, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-270, 0));
    await tester.pump();
    final duringDrag = tester.getTopLeft(indicator).dx;
    final isFractional = tester.widget<NexusSegmentedTabs>(
      find.byType(NexusSegmentedTabs),
    ).indicatorPosition!;
    await gesture.up();
    await tester.pumpAndSettle();

    // No Stickers tab: the sent sticker is in no tab and no count.
    final stickerTab = find.text('Stickers').evaluate().length;
    final tabs = tester.widget<NexusSegmentedTabs>(find.byType(NexusSegmentedTabs));
    final finalIndex = tabs.selected;
    final counts = tabs.counts;
    await teardown(tester);

    expect(duringDrag, greaterThan(initial + 12));
    expect(isFractional, allOf(greaterThan(0), lessThan(1)));
    expect(stickerTab, 0);
    expect(finalIndex, lessThan(ConversationMediaTab.values.length));
    expect(counts, [0, 0, 0]);
  });

  group('getCachedConversationDetails', () {
    testWidgets('fresh profiles are trusted, old ones are not, and another '
        'session gets nothing', (tester) async {
      await seed(tester,
          server: Server.hangs, profileAge: const Duration(minutes: 1));
      late ({ChatConversation conversation, Set<String> freshProfileIds})?
          fresh;
      late ({ChatConversation conversation, Set<String> freshProfileIds})?
          afterLogout;
      await tester.runAsync(() async {
        fresh = await service.getCachedConversationDetails('c1');
        // Logout: the account's database must not answer any more.
        await TokenStorage().clearTokens();
        afterLogout = await service.getCachedConversationDetails('c1');
      });
      await teardown(tester);

      final sara =
          fresh!.conversation.members.firstWhere((m) => m.userId == 'sara');
      expect(fresh!.freshProfileIds, {'sara'});
      expect(sara.email, 'sara@uni.edu');
      expect(fresh!.conversation.name, 'Sara Ahmed');
      expect(afterLogout, isNull);
    });
  });
}
