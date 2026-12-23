import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/attachment_outbox.dart';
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

class Online implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => true;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Records every frame the app sends.
class FakeSocket extends Stream<dynamic> implements WebSocket {
  FakeSocket(this.sent);
  final List<Map<String, dynamic>> sent;
  final _incoming = StreamController<dynamic>();
  bool _closed = false;

  /// A frame from the server.
  void receive(Map<String, dynamic> frame) => _incoming.add(jsonEncode(frame));

  @override
  int get readyState => _closed ? WebSocket.closed : WebSocket.open;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  set pingInterval(Duration? value) {}
  @override
  void add(dynamic data) =>
      sent.add(jsonDecode(data as String) as Map<String, dynamic>);
  @override
  Future<void> close([int? code, String? reason]) async {
    if (_closed) return;
    _closed = true;
    unawaited(_incoming.close());
  }

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hands each upload an asset id; storage waits for [gate] when set.
class FakeBackend {
  final List<Map<String, dynamic>> asked = [];
  final List<List<int>> stored = [];
  Completer<void>? gate;
  int status = 200;

  late final http.Client client = MockClient((request) async {
    if (request.url.path.endsWith('/conversations/upload')) {
      asked.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (status != 200) return http.Response('{"error":"no"}', status);
      final id = 'asset-${asked.length}';
      return http.Response(
        jsonEncode({
          'asset_id': id,
          'upload_url': 'https://files.example.test/$id',
        }),
        200,
      );
    }
    if (request.method == 'PUT') {
      await gate?.future;
      stored.add(request.bodyBytes);
      return http.Response('', 200);
    }
    // Not 404: that means "conversation deleted" and removes it here.
    return http.Response('{}', 503);
  });
}

class FakeGallery extends ImagePickerPlatform {
  FakeGallery(this.paths);
  final List<String> paths;
  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) async => [
    for (final p in paths) XFile(p),
  ];
}

/// A real 1x1 PNG.
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late Directory dir;
  late FakeBackend backend;
  late List<Map<String, dynamic>> frames;
  late bool socketUp;
  late ChatService chat;

  Future<void> start() async {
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
    await db.insert('conversations', {
      'id': 'c1',
      'type': 'DIRECT',
      'title': 'Sara',
      'created_at': '2026-10-16T09:00:00Z',
    });
    dir = await Directory.systemTemp.createTemp('nexus_attach_');
    backend = FakeBackend();
    frames = [];
    socketUp = true;
    chat = ChatService(
      client: backend.client,
      workspace: WorkspaceService(client: backend.client),
      authSession: AuthSession(() async {}),
      connectivityFactory: Online.new,
      webSocketConnector: (_, _) async => socketUp
          ? FakeSocket(frames)
          : throw const SocketException('offline'),
    );
  }

  Future<void> stop() async {
    await chat.dispose();
    await db.close();
    // Windows may still hold a file open for a moment.
    try {
      await dir.delete(recursive: true);
    } on FileSystemException catch (_) {}
  }

  /// What the chat saves before uploading.
  Future<File> saved(
    String id, {
    String caption = 'at the beach',
    String status = 'PENDING',
    DateTime? at,
    bool details = true,
    String name = 'IMG_1.png',
  }) async {
    final file = File('${dir.path}/${id}_$name');
    await file.writeAsBytes(png);
    final when = (at ?? DateTime.now()).toUtc().toIso8601String();
    if (details) {
      await chat.attachments.saveDetails(
        localAssetId: 'local_file:${file.path}',
        fileName: name,
        mimeType: 'image/png',
        sizeBytes: png.length,
      );
    }
    await chat.messagesDao.insertPendingMessage(
      MessageRow(
        localId: id,
        conversationId: 'c1',
        senderId: 'me',
        text: caption,
        assetId: 'local_file:${file.path}',
        replyToSeqId: 7,
        status: 'PENDING',
        createdAt: when,
        updatedAt: when,
      ),
    );
    if (status == 'FAILED') await chat.messagesDao.markMessageFailed(id);
    return file;
  }

  Future<MessageRow?> row(String id) => chat.messagesDao.getMessageByLocalId(id);

  /// Every message that went out, by either way of sending.
  List<Map<String, dynamic>> sent() => [
    for (final f in frames)
      if (f['type'] == 'SEND_MESSAGE')
        f
      else if (f['type'] == 'SEND_BATCH')
        ...(f['messages'] as List).cast<Map<String, dynamic>>(),
  ];

  Future<void> until(FutureOr<bool> Function() done) async {
    for (var i = 0; i < 160; i++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    fail('condition not met in 4s');
  }

  group('AttachmentOutbox', () {
    setUp(start);
    tearDown(stop);

    test('tells the server a photo\'s size, and a video\'s size and length',
        () async {
      await saved('p1');
      await chat.attachments.send('p1');
      expect(backend.asked.single['metadata'], {
        'image': {'extension': 'png', 'width': 1, 'height': 1},
      });

      final video = await saved('v1', name: 'clip.mov', details: false);
      await video.writeAsBytes(
        await File('test/fixtures/video_turned.mov').readAsBytes(),
      );
      await chat.attachments.send('v1');
      final sentVideo = (backend.asked.last['metadata'] as Map)['video'] as Map;
      expect(sentVideo['extension'], 'mov');
      expect((sentVideo['width'], sentVideo['height']), (48, 64));
      expect(sentVideo['duration_ms'], closeTo(2000, 50));
    });

    test('uploads, then sends with its caption and reply', () async {
      final file = await saved('p1');
      final news = <Map<String, dynamic>>[];
      final sub = chat.frames.listen((f) {
        if (f['type'] == frameTypeAttachmentState) news.add(f);
      });
      await chat.attachments.send('p1');
      await until(() => news.isNotEmpty);
      await sub.cancel();

      expect(backend.asked.single['file_name'], 'IMG_1.png');
      expect(backend.stored.single, png);
      expect(sent().single['local_id'], 'p1');
      expect(sent().single['text'], 'at the beach');
      expect(sent().single['asset_id'], 'asset-1');
      expect(sent().single['replied_to_seq_id'], 7);
      expect((await row('p1'))!.assetId, 'asset-1');
      expect(news.single['state'], ChatUploadState.uploaded);

      final cached = await chat.assetCacheDao.getAssetCache('asset-1');
      expect(cached!.localPath, file.path);
      expect(cached.pixelWidth, 1);
      expect(await file.exists(), isTrue);
      expect(
        await chat.assetCacheDao.getAssetCache('local_file:${file.path}'),
        isNull,
      );
    });

    test('asked twice, uploads and sends once', () async {
      await saved('p1');
      await Future.wait([
        chat.attachments.send('p1'),
        chat.attachments.send('p1'),
        chat.attachments.retry('p1'),
      ]);
      expect(backend.asked, hasLength(1));
      expect(sent(), hasLength(1));
    });

    test('left unfinished by a closed app: sent on the next connection, '
        'in order', () async {
      final now = DateTime.now();
      await saved('p2', at: now.subtract(const Duration(minutes: 1)));
      await saved('p1', at: now.subtract(const Duration(minutes: 2)));
      await chat.connect();
      await until(() => sent().length == 2);
      expect(sent().map((f) => f['local_id']), ['p1', 'p2']);
    });

    test('a photo from days ago is not sent by itself; it can be retried',
        () async {
      await saved('old', at: DateTime.now().subtract(const Duration(days: 3)));
      await chat.connect();
      await until(() async => (await row('old'))!.status == 'FAILED');
      expect(backend.asked, isEmpty);

      await chat.attachments.retry('old');
      expect(sent().single['local_id'], 'old');
    });

    test('retry keeps the caption', () async {
      await saved('p1', status: 'FAILED');
      await chat.attachments.retry('p1');
      expect((await row('p1'))!.text, 'at the beach');
      expect(sent().single['text'], 'at the beach');
      expect(backend.asked.single['file_name'], 'IMG_1.png');
    });

    test('a file saved by an older version still has its name and type',
        () async {
      await saved('p1', details: false);
      await chat.attachments.send('p1');
      expect(backend.asked.single['file_name'], 'IMG_1.png');
      expect(backend.asked.single['mime_type'], 'image/png');
    });

    test('no connection after the upload: stays pending, then goes out',
        () async {
      await saved('p1');
      socketUp = false;
      await chat.attachments.send('p1');
      expect((await row('p1'))!.status, 'PENDING');
      expect((await row('p1'))!.assetId, 'asset-1');
      expect(sent(), isEmpty);

      socketUp = true;
      await chat.connect();
      await until(() => sent().isNotEmpty);
      expect(sent().single['local_id'], 'p1');
      expect(backend.asked, hasLength(1), reason: 'not uploaded again');
    });

    test('a refused upload fails the message and says so', () async {
      await saved('p1');
      backend.status = 500;
      final failed = chat.frames.firstWhere(
        (f) => f['type'] == frameTypeAttachmentState,
      );
      await chat.attachments.send('p1');
      expect((await row('p1'))!.status, 'FAILED');
      expect((await failed)['state'], ChatUploadState.failed);
      expect(sent(), isEmpty);
    });

    test('one failing does not stop the next', () async {
      final gone = await saved('p1');
      await gone.delete();
      await saved('p2');
      final first = chat.attachments.send('p1');
      await chat.attachments.send('p2', after: first);
      expect((await row('p1'))!.status, 'FAILED');
      expect(sent().single['local_id'], 'p2');
    });

    test('deleted during the upload: never sent', () async {
      await saved('deleted');
      backend.gate = Completer();
      final sending = chat.attachments.send('deleted');
      await until(() => backend.asked.isNotEmpty);
      await chat.deleteUnsentMessage('deleted');
      backend.gate!.complete();
      await sending;
      expect(sent(), isEmpty);
      expect(await row('deleted'), isNull);
    });
  });

  group('the chat screen', () {
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');

    Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (done()) return;
      }
      fail('condition not met; on screen: ${tester.widgetList<RichText>(find.byType(RichText)).map((t) => t.text.toPlainText()).toList()}');
    }

    Future<void> openChat(WidgetTester tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
      messenger.setMockMethodCallHandler(pathProvider, (_) async => dir.path);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatDetailScreen(
            service: chat,
            chat: ChatConversation(
              id: 'c1',
              name: 'Sara',
              avatarUrl: '',
              lastMessage: '',
              timestamp: DateTime(2026, 10, 16),
              unreadCount: 0,
              isOnline: false,
              type: ChatType.direct,
            ),
          ),
        ),
      );
    }

    /// Audio players listen on channels with random names: ignore those.
    void Function() ignoreMissingPlugins() {
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException) return;
        original?.call(details);
      };
      return () => FlutterError.onError = original;
    }

    testWidgets('three photos picked, chat closed during the first upload: '
        'all three are sent, in order', (tester) async {
      final restore = ignoreMissingPlugins();
      await tester.runAsync(start);
      final paths = [
        for (var i = 1; i <= 3; i++) '${dir.path}${Platform.pathSeparator}pick$i.png',
      ];
      for (final p in paths) {
        File(p).writeAsBytesSync(png);
      }
      ImagePickerPlatform.instance = FakeGallery(paths);
      backend.gate = Completer();

      await openChat(tester);
      final attach = find.byIcon(Icons.attach_file_rounded);
      await pumpUntil(tester, () => attach.evaluate().isNotEmpty);
      await tester.tap(attach);
      final gallery = find.byIcon(Icons.photo_library_outlined);
      await pumpUntil(tester, () => gallery.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(gallery);
      final send = find.byKey(const ValueKey('review-send'));
      await pumpUntil(tester, () => send.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(send);
      await pumpUntil(tester, () => backend.asked.isNotEmpty);

      await tester.pumpWidget(const SizedBox()); // left the chat
      final sentBefore = sent().length;
      backend.gate!.complete();
      await pumpUntil(tester, () => sent().length == 3);
      final names = [for (final a in backend.asked) a['file_name']];
      final assets = [for (final f in sent()) f['asset_id']];
      await tester.runAsync(stop);
      restore();

      expect(sentBefore, 0);
      expect(names, ['pick1.png', 'pick2.png', 'pick3.png']);
      expect(assets, ['asset-1', 'asset-2', 'asset-3']);
    });

    testWidgets('Retry on a captioned photo, then leaving: sent with its '
        'caption', (tester) async {
      final restore = ignoreMissingPlugins();
      await tester.runAsync(() async {
        await start();
        await saved(
          'p1',
          status: 'FAILED',
          at: DateTime.now().subtract(const Duration(hours: 1)),
        );
        await db.update('messages', {
          'updated_at': DateTime.now()
              .subtract(const Duration(hours: 1))
              .toUtc()
              .toIso8601String(),
        });
      });
      backend.gate = Completer();

      await openChat(tester);
      final retry = find.text('Retry');
      await pumpUntil(tester, () => retry.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      final captionShown = find
          .textContaining('at the beach', findRichText: true)
          .evaluate()
          .length;
      await tester.tap(retry);
      await pumpUntil(tester, () => backend.asked.isNotEmpty);
      final retryWhileUploading = retry.evaluate().length;

      await tester.pumpWidget(const SizedBox());
      backend.gate!.complete();
      await pumpUntil(tester, () => sent().isNotEmpty);
      final message = sent().single;
      await tester.runAsync(stop);
      restore();

      expect(captionShown, 1);
      expect(retryWhileUploading, 0);
      expect(message['text'], 'at the beach');
      expect(message['asset_id'], 'asset-1');
    });
  });
}
