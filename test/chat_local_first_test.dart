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

/// A server that never answers: every request stays pending forever.
http.Client hangingClient(List<String> requests) => MockClient((request) {
      requests.add('${request.method} ${request.url.path}');
      return Completer<http.Response>().future;
    });

/// Avatar network that never answers either.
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

  late Database db;
  late List<String> requests;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    requests = [];

    UserAvatarCache.instance =
        UserAvatarCache(network: HangingAvatarNetwork(), store: NoStore());
  });

  /// Platform plugins the chat screen touches (audio player, notifications);
  /// none matter here. Set inside the test: the binding resets mocks first.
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

  testWidgets('cached messages stay selectable while every network call hangs', (
    tester,
  ) async {
    mockPlugins();
    // Each audio player also listens on an event channel named after a
    // random player id, which can't be mocked by name: ignore only that.
    // Restored before any expect (a test-framework requirement).
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };
    late ChatService service;

    await tester.runAsync(() async {
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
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
      for (var seq = 1; seq <= 3; seq++) {
        await db.insert('messages', {
          'local_id': 'm$seq',
          'conversation_id': 'c1',
          'sender_id': seq.isOdd ? 'sara' : 'me',
          'seq_id': seq,
          'text': 'cached message $seq',
          'status': seq.isOdd ? 'DELIVERED' : 'SENT',
          'created_at': '2026-10-16T09:00:0${seq}Z',
          'updated_at': '2026-10-16T09:00:0${seq}Z',
        });
      }

      final hanging = hangingClient(requests);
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

    // Let the SQLite reads finish (real I/O), then draw.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.textContaining('cached message 3', findRichText: true)
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }

    final shown = [
      for (var seq = 1; seq <= 3; seq++)
        find
            .textContaining('cached message $seq', findRichText: true)
            .evaluate()
            .length,
    ];
    final pendingRequests = List<String>.of(requests);

    String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });

      final composer = find.byType(TextField);
      await tester.enterText(composer, 'unsent draft');
      final received = find.text('cached message 3', findRichText: true);
      await tester.longPress(received);
      await tester.pump(const Duration(milliseconds: 300));
      final enteredSelection = find.text('1 selected').evaluate().isNotEmpty;
      if (enteredSelection) {
        await tester.tapAt(tester.getCenter(
          find.text('cached message 2', findRichText: true),
        ));
        await tester.pump();
        expect(find.text('2 selected'), findsOneWidget);
        expect(find.byTooltip('Delete message'), findsNothing);
        await tester.tapAt(tester.getCenter(
          find.text('cached message 2', findRichText: true),
        ));
        await tester.pump();
        await tester.tap(find.byTooltip('Delete message'));
        await tester.pumpAndSettle();
        expect(find.text('Delete for me'), findsOneWidget);
        expect(find.text('Delete for everyone'), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.text('Delete message?'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('1 selected'), findsNothing);
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'unsent draft',
        );

        await tester.longPress(received);
        await tester.pump();
        await tester.tap(find.byTooltip('More message actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy text'));
        await tester.pumpAndSettle();
        expect(copiedText, 'cached message 3');
        // "Copied" lies over the newest message for a moment.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsNothing);

        await tester.longPress(received);
        await tester.pump();
        await tester.tap(find.byTooltip('Reply'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Replying to'), findsOneWidget);
        expect(find.text('cached message 3'), findsOneWidget);
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'unsent draft',
        );
        expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);

        // Editing my message takes over the field, then gives the draft back.
        await tester.longPress(find.text('cached message 2', findRichText: true));
        await tester.pump();
        await tester.tap(find.byTooltip('More message actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Editing message'), findsOneWidget);
        expect(find.textContaining('Replying to'), findsNothing);
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'cached message 2',
        );
        // Offline: refused with a message, and the edited text is not lost.
        await tester.enterText(composer, 'changed');
        await tester.pump();
        await tester.tap(find.byTooltip('Save changes'));
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.textContaining('Try editing again'), findsOneWidget);
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'changed',
        );
        // The snackbar covers the composer while it shows.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cancel editing'));
        await tester.pump();
        expect(find.text('Editing message'), findsNothing);
        expect(
          tester.widget<TextField>(composer).controller!.text,
          'unsent draft',
        );
        // Someone else's message offers no Edit.
        await tester.longPress(received);
        await tester.pump();
        await tester.tap(find.byTooltip('More message actions'));
        await tester.pumpAndSettle();
        expect(find.text('Edit'), findsNothing);
      }

      // Close the screen and the service, and let their timers (sync and
    // retry timeouts) run out; the hanging requests are simply abandoned.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;

    expect(enteredSelection, isTrue);
    expect(shown, [1, 1, 1],
        reason: 'all cached messages shown although the server never answered');
    expect(pendingRequests, isNotEmpty,
        reason: 'network calls were made, and were still pending');
  });
}
