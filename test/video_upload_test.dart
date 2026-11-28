import 'dart:async';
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

/// A file whose size is reported without existing on disk (for limits).
class SizedFakeFile implements File {
  SizedFakeFile(this.size);
  final int size;
  @override
  String get path => '/fake/huge.mp4';
  @override
  Future<int> length() async => size;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// What the fake backend + storage saw.
class Recorded {
  Map<String, dynamic>? uploadPermissionBody;
  http.BaseRequest? put;
  List<int>? putBody;
  int requests = 0;
}

const storageUrl = 'https://files.example.test/chat/asset-1?X-Amz-Signature=s';

MockClient fakeBackend(
  Recorded seen, {
  int permissionStatus = 200,
  int putStatus = 200,
  bool putFails = false,
}) {
  return MockClient.streaming((request, body) async {
    seen.requests++;
    final bytes = await body.toBytes();
    if (request.url.path.endsWith('/api/v1/conversations/upload')) {
      seen.uploadPermissionBody =
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final response = permissionStatus == 200
          ? jsonEncode({'asset_id': 'asset-1', 'upload_url': storageUrl})
          : jsonEncode({'error': 'unauthorized'});
      return http.StreamedResponse(
        Stream.value(utf8.encode(response)),
        permissionStatus,
      );
    }
    if (request.method == 'PUT' && request.url.host == 'files.example.test') {
      seen.put = request;
      seen.putBody = bytes;
      if (putFails) throw http.ClientException('connection reset');
      return http.StreamedResponse(Stream.value(const <int>[]), putStatus);
    }
    return http.StreamedResponse(Stream.value(utf8.encode('{}')), 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late Directory tmp;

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
    tmp = await Directory.systemTemp.createTemp('nexus_video_');
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  ChatService serviceWith(http.Client client) => ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );

  Future<File> videoFile(String name, int size) async {
    final file = File('${tmp.path}/$name');
    await file.writeAsBytes(List<int>.generate(size, (i) => i % 251));
    return file;
  }

  group('video types', () {
    test('the backend\'s video types are allowed for chat; others are not',
        () {
      for (final mime in [
        'video/mp4',
        'video/quicktime',
        'video/webm',
        'video/x-msvideo',
      ]) {
        expect(ChatService.isAllowedChatAssetMimeType(mime), isTrue,
            reason: mime);
      }
      expect(ChatService.isAllowedChatAssetMimeType('video/x-matroska'),
          isFalse);
      expect(ChatService.isAllowedChatAssetMimeType('application/octet-stream'),
          isFalse);
      // Existing types keep working.
      expect(ChatService.isAllowedChatAssetMimeType('image/jpeg'), isTrue);
      expect(ChatService.isAllowedChatAssetMimeType('audio/mpeg'), isTrue);
      expect(ChatService.isAllowedChatAssetMimeType('application/pdf'), isTrue);
    });

    test('file names map to those types', () {
      expect(WorkspaceService.mimeFor('clip.mp4', null), 'video/mp4');
      expect(WorkspaceService.mimeFor('clip.M4V', null), 'video/mp4');
      expect(WorkspaceService.mimeFor('clip.mov', null), 'video/quicktime');
      expect(WorkspaceService.mimeFor('clip.webm', null), 'video/webm');
      expect(WorkspaceService.mimeFor('clip.avi', null), 'video/x-msvideo');
      expect(WorkspaceService.mimeFor('clip.mkv', null),
          'application/octet-stream');
    });

    test('videos and large non-image files are sent from their file', () {
      expect(ChatService.sendsFromFile(mimeType: 'video/mp4', sizeBytes: 10),
          isTrue);
      expect(
          ChatService.sendsFromFile(
              mimeType: 'application/zip', sizeBytes: 30 << 20),
          isTrue);
      expect(
          ChatService.sendsFromFile(
              mimeType: 'application/pdf', sizeBytes: 1 << 20),
          isFalse);
      // Images (inline preview) and audio (duration) stay in memory.
      expect(
          ChatService.sendsFromFile(mimeType: 'image/jpeg', sizeBytes: 50 << 20),
          isFalse);
      expect(
          ChatService.sendsFromFile(mimeType: 'audio/mpeg', sizeBytes: 50 << 20),
          isFalse);
    });

    test('transfer timeouts grow with the file instead of a fixed 2 min', () {
      expect(WorkspaceService.transferTimeoutFor(0).inSeconds, 120);
      // 100 MB at the 64 KiB/s floor: 120 s + 1600 s.
      expect(
        WorkspaceService.transferTimeoutFor(100 * 1024 * 1024).inSeconds,
        120 + 1600,
      );
    });
  });

  group('uploadConversationAssetFile', () {
    test('asks permission with the file\'s metadata, then streams the file '
        'to the presigned URL', () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      final file = await videoFile('holiday.mp4', 3 * 1024 * 1024 + 17);

      final attachment = await service.uploadConversationAssetFile(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: 'holiday.mp4',
        mimeType: 'video/mp4',
        file: file,
      );

      expect(seen.uploadPermissionBody, {
        'conversation_id': 'c1',
        'owner_id': 'me',
        'file_name': 'holiday.mp4',
        'mime_type': 'video/mp4',
        'size_bytes': 3 * 1024 * 1024 + 17,
      });
      final put = seen.put!;
      expect(put.method, 'PUT');
      expect(put, isA<http.StreamedRequest>(),
          reason: 'streamed from disk, not a buffered http.Request');
      expect(put.headers['Content-Type'], 'video/mp4');
      expect(put.contentLength, 3 * 1024 * 1024 + 17);
      expect(put.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')),
          reason: 'no app token sent to the storage host');
      expect(seen.putBody, await file.readAsBytes());

      expect(attachment.assetId, 'asset-1');
      expect(attachment.mimeType, 'video/mp4');
      expect(attachment.fileName, 'holiday.mp4');
      expect(attachment.sizeBytes, 3 * 1024 * 1024 + 17);
      await service.dispose();
    });

    test('an unsupported type fails locally, with no request', () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      final file = await videoFile('clip.mkv', 1000);
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'clip.mkv',
          mimeType: 'video/x-matroska',
          file: file,
        ),
        throwsA(isA<ChatServiceException>().having((e) => e.message,
            'message', contains('not supported'))),
      );
      expect(seen.requests, 0);
      await service.dispose();
    });

    test('a file over the 1 GB limit fails locally, with no request',
        () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'huge.mp4',
          mimeType: 'video/mp4',
          file: SizedFakeFile((1 << 30) + 1),
        ),
        throwsA(isA<ChatServiceException>().having(
            (e) => e.message, 'message', contains('1 GB'))),
      );
      expect(seen.requests, 0);
      await service.dispose();
    });

    test('an empty file fails locally', () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      final file = await videoFile('empty.mp4', 0);
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'empty.mp4',
          mimeType: 'video/mp4',
          file: file,
        ),
        throwsA(isA<ChatServiceException>()),
      );
      expect(seen.requests, 0);
      await service.dispose();
    });

    test('refused permission (401) stops before any upload', () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen, permissionStatus: 401));
      final file = await videoFile('clip.mp4', 1000);
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'clip.mp4',
          mimeType: 'video/mp4',
          file: file,
        ),
        throwsA(isA<ChatServiceException>()),
      );
      expect(seen.put, isNull);
      await service.dispose();
    });

    test('storage rejecting the PUT (413) is reported, not treated as sent',
        () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen, putStatus: 413));
      final file = await videoFile('clip.mp4', 1000);
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'clip.mp4',
          mimeType: 'video/mp4',
          file: file,
        ),
        // The status travels as data; the message is for the user (C10:
        // it used to read "Could not upload the file (HTTP 413). See the
        // MinIO error above.").
        throwsA(isA<ChatServiceException>()
            .having((e) => e.statusCode, 'statusCode', 413)
            .having((e) => e.message, 'message',
                'Couldn’t upload the file. Please try again.')),
      );
      await service.dispose();
    });

    test('a dropped connection during the upload is reported', () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen, putFails: true));
      final file = await videoFile('clip.mp4', 1000);
      await expectLater(
        service.uploadConversationAssetFile(
          conversationId: 'c1',
          ownerId: 'me',
          fileName: 'clip.mp4',
          mimeType: 'video/mp4',
          file: file,
        ),
        throwsA(isA<ChatServiceException>().having((e) => e.message,
            'message',
                'Couldn’t reach the server. Check your connection and try again.')),
      );
      await service.dispose();
    });
  });

  test('images, audio and documents still upload from memory, unchanged',
      () async {
    for (final (name, mime) in [
      ('photo.jpg', 'image/jpeg'),
      ('note.mp3', 'audio/mpeg'),
      ('notes.pdf', 'application/pdf'),
    ]) {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      final bytes = List<int>.generate(4096, (i) => i % 7);
      final attachment = await service.uploadConversationAsset(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: name,
        mimeType: mime,
        bytes: bytes,
      );
      expect(attachment.assetId, 'asset-1', reason: name);
      expect(seen.put, isA<http.Request>(), reason: name);
      expect(seen.putBody, bytes, reason: name);
      expect(seen.uploadPermissionBody!['mime_type'], mime);
      await service.dispose();
    }
  });

  group('voice-note audio types', () {
    test('aliases the server does not accept map to the ones it does', () {
      expect(ChatService.serverMimeTypeFor('audio/m4a'), 'audio/mp4');
      expect(ChatService.serverMimeTypeFor('audio/x-m4a'), 'audio/mp4');
      expect(ChatService.serverMimeTypeFor('audio/x-wav'), 'audio/wav');
      // Everything else is sent as it is.
      for (final mime in [
        'audio/mp4',
        'audio/mpeg',
        'video/mp4',
        'image/png',
        'application/pdf',
      ]) {
        expect(ChatService.serverMimeTypeFor(mime), mime);
      }
    });

    test('a voice note retried as audio/m4a is uploaded as audio/mp4',
        () async {
      final seen = Recorded();
      final service = serviceWith(fakeBackend(seen));
      final attachment = await service.uploadConversationAsset(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: 'voice_1.m4a',
        mimeType: 'audio/m4a',
        bytes: List<int>.filled(2048, 1),
      );
      expect(seen.uploadPermissionBody!['mime_type'], 'audio/mp4');
      expect(seen.put!.headers['Content-Type'], 'audio/mp4',
          reason: 'storage gets the same type the asset was registered with');
      expect(attachment.mimeType, 'audio/mp4');
      await service.dispose();
    });
  });

  group('downloadPresignedToFile', () {
    test('streams the body into the target file', () async {
      final payload = List<int>.generate(2 * 1024 * 1024, (i) => i % 13);
      final workspace = WorkspaceService(
        client: MockClient.streaming((request, _) async {
          return http.StreamedResponse(
            Stream.fromIterable([
              payload.sublist(0, 1 << 20),
              payload.sublist(1 << 20),
            ]),
            200,
          );
        }),
      );
      final target = File('${tmp.path}/video.mp4');
      final written = await workspace.downloadPresignedToFile(
        presignedUrl: storageUrl,
        target: target,
        expectedBytes: payload.length,
      );
      expect(written, payload.length);
      expect(await target.readAsBytes(), payload);
      expect(await File('${target.path}.part').exists(), isFalse);
    });

    test('a failed download leaves no file behind', () async {
      final workspace = WorkspaceService(
        client: MockClient((_) async => http.Response('denied', 403)),
      );
      final target = File('${tmp.path}/video.mp4');
      await expectLater(
        workspace.downloadPresignedToFile(
          presignedUrl: storageUrl,
          target: target,
        ),
        throwsA(isA<WorkspaceServiceException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message',
                'Couldn’t open the file. Please try again.')),
      );
      expect(await target.exists(), isFalse);
      expect(await File('${target.path}.part').exists(), isFalse);
    });
  });
}
