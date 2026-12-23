import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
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

const storageUrl = 'https://files.example.test/chat/asset-1?X-Amz-Signature=s';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final wave = Uint8List.fromList(List.generate(24, (i) => i * 10));

  group('upload fields', () {
    test('a voice note sends its length and waveform', () {
      final fields = voiceUploadFields(
        mimeType: 'audio/mp4',
        duration: const Duration(milliseconds: 7300),
        waveform: wave,
      );
      final audio = (fields['metadata']! as Map)['audio'] as Map;
      expect(audio['duration_ms'], 7300);
      expect(base64Decode(audio['waveform'] as String), wave);
      expect(audio['is_voice_note'], isTrue);
      expect(fields.keys, ['metadata'], reason: 'nothing at the top level');
    });

    test("a short note's few bars are stretched to the 16 the server needs",
        () {
      final few = Uint8List.fromList([10, 200, 50, 90, 30]);
      final fields = voiceUploadFields(mimeType: 'audio/mp4', waveform: few);
      final audio = (fields['metadata']! as Map)['audio'] as Map;
      final sent = base64Decode(audio['waveform'] as String);
      expect(sent.length, minUploadWaveformBars);
      expect(sent.first, 10);
      expect(sent.last, 30);
      expect(sent.toSet(), few.toSet(), reason: 'only the measured levels');
      expect(audio.containsKey('duration_ms'), isFalse);
    });

    test('other files and bad values send nothing', () {
      expect(
        voiceUploadFields(
          mimeType: 'image/png',
          duration: const Duration(seconds: 3),
          waveform: wave,
        ),
        isEmpty,
      );
      expect(
        voiceUploadFields(
          mimeType: 'audio/mp4',
          duration: Duration.zero,
          waveform: Uint8List(200),
        ),
        isEmpty,
      );
      expect(
        voiceUploadFields(
          mimeType: 'audio/mp4',
          duration: const Duration(hours: 2),
        ),
        isEmpty,
      );
    });
  });

  group('reading metadata_json', () {
    test('reads duration_ms and a base64 waveform', () {
      final parsed = parseVoiceAssetMetadata(jsonEncode({
        'duration_seconds': 7.3,
        'duration_ms': 7300,
        'waveform': base64Encode(wave),
      }));
      expect(parsed.duration, const Duration(milliseconds: 7300));
      expect(parsed.waveform, wave);
    });

    test('reads the assets service shape: {source, audio: {...}}', () {
      for (final input in [
        // GetResponse.asset.metadata (protojson: int64 as a string).
        {
          'source': 'METADATA_SOURCE_CLIENT',
          'audio': {
            'duration_ms': '7300',
            'duration_seconds': 7.3,
            'waveform': base64Encode(wave),
            'is_voice_note': true,
          },
        },
        // The deprecated metadata_json string of the same.
        jsonEncode({
          'source': 'client',
          'audio': {'duration_ms': 7300, 'waveform': base64Encode(wave)},
        }),
      ]) {
        final parsed = parseVoiceAssetMetadata(input);
        expect(parsed.duration, const Duration(milliseconds: 7300));
        expect(parsed.waveform, wave);
      }
    });

    test('falls back to duration_seconds and a list waveform', () {
      final parsed = parseVoiceAssetMetadata({
        'duration_seconds': 2.5,
        'waveform': [for (final v in wave) v],
      });
      expect(parsed.duration, const Duration(milliseconds: 2500));
      expect(parsed.waveform, wave);
    });

    test('empty, broken or out-of-range metadata gives nothing', () {
      for (final input in [null, '', '{}', 'not json', '[]']) {
        final parsed = parseVoiceAssetMetadata(input);
        expect(parsed.duration, isNull, reason: '$input');
        expect(parsed.waveform, isNull, reason: '$input');
      }
      final bad = parseVoiceAssetMetadata({
        'duration_ms': -5,
        'waveform': base64Encode(Uint8List(200)),
      });
      expect(bad.duration, isNull);
      expect(bad.waveform, isNull);
    });
  });

  group('with the backend', () {
    late Database db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues(
        {'access_token': jwtFor('me')},
      );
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
    });

    tearDown(() async {
      await db.close();
    });

    ChatService serviceWith(http.Client client) => ChatService(
          client: client,
          workspace: WorkspaceService(client: client),
          authSession: AuthSession(() async {}),
          connectivityFactory: () => OfflineConnectivity(),
          webSocketConnector: (url, headers) =>
              Future<WebSocket>.error(const SocketException('offline')),
        );

    test('the upload request carries the voice fields', () async {
      Map<String, dynamic>? body;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/conversations/upload')) {
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'asset_id': 'asset-1', 'upload_url': storageUrl}),
            200,
          );
        }
        if (request.method == 'PUT') return http.Response('', 200);
        return http.Response('{}', 404);
      });

      await serviceWith(client).uploadConversationAsset(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: 'voice_1.m4a',
        mimeType: 'audio/mp4',
        bytes: List<int>.filled(100, 1),
        voiceDuration: const Duration(milliseconds: 4200),
        voiceWaveform: wave,
      );

      final audio = (body!['metadata'] as Map)['audio'] as Map;
      expect(audio['duration_ms'], 4200);
      expect(audio['waveform'], base64Encode(wave));
      expect(audio['is_voice_note'], isTrue);
      expect(body!.containsKey('duration_ms'), isFalse);
      expect(body!['mime_type'], 'audio/mp4');
    });

    test('a photo upload carries its size, whatever the file is called',
        () async {
      Map<String, dynamic>? body;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/conversations/upload')) {
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'asset_id': 'asset-1', 'upload_url': storageUrl}),
            200,
          );
        }
        return http.Response('', 200);
      });
      await serviceWith(client).uploadConversationAsset(
        conversationId: 'c1',
        ownerId: 'me',
        fileName: 'IMG_1.png',
        mimeType: 'image/jpeg',
        bytes: List<int>.filled(100, 1),
        pixelWidth: 300,
        pixelHeight: 400,
      );
      expect(body!['metadata'], {
        'image': {'extension': 'jpg', 'width': 300, 'height': 400},
      });
    });

    test('the asset read returns the length and waveform', () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/conversations/download')) {
          return http.Response(
            jsonEncode({
              'asset': {
                'id': 'asset-1',
                'original_filename': 'voice_1.m4a',
                'mime_type': 'audio/mp4',
                'size_bytes': '100',
                // As the assets service returns it now.
                'metadata': {
                  'source': 'METADATA_SOURCE_CLIENT',
                  'audio': {
                    'duration_ms': '4200',
                    'duration_seconds': 4.2,
                    'waveform': base64Encode(wave),
                    'is_voice_note': true,
                  },
                },
              },
              'download_url': storageUrl,
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final info = await serviceWith(client).downloadConversationAsset(
        conversationId: 'c1',
        assetId: 'asset-1',
        seqId: 3,
      );
      expect(info.duration, const Duration(milliseconds: 4200));
      expect(info.waveform, wave);
    });
  });
}
