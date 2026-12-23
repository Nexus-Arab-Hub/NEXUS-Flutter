import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/utils/video_details.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

import 'attachment_outbox_test.dart' show png;

void main() {
  group('reading a video', () {
    test('its length and size', () async {
      // Two seconds, the header at the end of the file.
      final video = await readVideoDetails(
        File('test/fixtures/video_64x48_2s.mp4'),
      );
      expect(video!.duration!.inMilliseconds, closeTo(2000, 50));
      expect((video.width, video.height), (64, 48));
    });

    test('filmed upright: the size as it is shown', () async {
      final video = await readVideoDetails(
        File('test/fixtures/video_turned.mov'),
      );
      expect((video!.width, video.height), (48, 64));
    });

    test('anything else, cut short, or missing: nothing', () async {
      expect(
        await readVideoDetails(File('test/picture_details_test.dart')),
        isNull,
      );
      expect(await readVideoDetails(File('test/none.mp4')), isNull);
      final whole = File('test/fixtures/video_64x48_2s.mp4').readAsBytesSync();
      final cut = File('${Directory.systemTemp.path}/nexus_cut.mp4')
        ..writeAsBytesSync(whole.sublist(0, whole.length - 200));
      addTearDown(cut.deleteSync);
      expect(await readVideoDetails(cut), isNull);
    });
  });

  group('sent with the upload', () {
    test('a photo: its size, and the extension of its type', () {
      expect(pictureUploadFields(mimeType: 'image/jpeg', width: 30, height: 40), {
        'metadata': {
          'image': {'extension': 'jpg', 'width': 30, 'height': 40},
        },
      });
    });

    test('a video: its length too', () {
      expect(
        pictureUploadFields(
          mimeType: 'video/quicktime',
          width: 1080,
          height: 1920,
          duration: const Duration(milliseconds: 12500),
        ),
        {
          'metadata': {
            'video': {
              'extension': 'mov',
              'width': 1080,
              'height': 1920,
              'duration_ms': 12500,
            },
          },
        },
      );
    });

    test('nothing the backend would reject the upload for', () {
      Map<String, Object> f(String mime, {int? w, int? h, Duration? d}) =>
          pictureUploadFields(mimeType: mime, width: w, height: h, duration: d);
      expect(f('image/jpeg'), isEmpty);
      expect(f('image/jpeg', w: 0, h: 10), isEmpty);
      expect(f('image/jpeg', w: 20000, h: 10), isEmpty);
      expect(f('image/heic', w: 10, h: 10), isEmpty);
      expect(f('audio/mp4', d: const Duration(seconds: 3)), isEmpty);
      expect(f('application/pdf', w: 10, h: 10), isEmpty);
      expect(f('video/mp4', d: const Duration(hours: 5)), isEmpty);
    });
  });

  test('read back from the server, numbers as text included', () {
    final video = parsePictureAssetMetadata({
      'source': 'METADATA_SOURCE_CLIENT',
      'video': {'width': 1080, 'height': 1920, 'duration_ms': '12500'},
    });
    expect((video.width, video.height), (1080, 1920));
    expect(video.duration, const Duration(milliseconds: 12500));
    final photo = parsePictureAssetMetadata(
      jsonEncode({
        'image': {'width': 30, 'height': 40},
      }),
    );
    expect((photo.width, photo.height, photo.duration), (30, 40, null));
    for (final bad in [
      null,
      '',
      'x',
      7,
      {'image': 3},
      {
        'image': {'width': 0, 'height': 40},
      },
      {
        'audio': {'duration_ms': 5},
      },
    ]) {
      expect(parsePictureAssetMetadata(bad).width, isNull, reason: '$bad');
      expect(parsePictureAssetMetadata(bad).duration, isNull, reason: '$bad');
    }
  });

  testWidgets('a waiting photo takes its shape when told; a shown one keeps it', (
    tester,
  ) async {
    Future<double> height({int? w, int? h, Uint8List? bytes}) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ConversationMessageBubble(
              message: ChatMessage(
                localId: 'm1',
                conversationId: 'c1',
                senderId: 'sara',
                senderName: 'Sara',
                isMe: false,
                kind: ChatMessageKind.attachment,
                text: '',
                attachment: ChatAttachment(
                  assetId: 'p1',
                  fileName: 'a.png',
                  mimeType: 'image/png',
                  sizeBytes: 9,
                  pixelWidth: w,
                  pixelHeight: h,
                ),
                status: ChatMessageStatus.delivered,
                createdAt: DateTime(2026, 12, 24),
              ),
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              inlineImageBytes: bytes,
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(ConversationMessageBubble)).height;
    }

    final unknown = await height();
    final upright = await height(w: 300, h: 400);
    expect(upright, greaterThan(unknown + 100));
    expect(await height(w: 300, h: 400, bytes: png), upright);

    await tester.pumpWidget(const SizedBox());
    final shown = await height(bytes: png);
    expect(await height(w: 300, h: 400, bytes: png), shown);
  });
}
