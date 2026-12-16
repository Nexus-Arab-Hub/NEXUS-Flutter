import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/download_progress.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

const storageUrl = 'https://files.example.test/chat/v?X-Amz-Signature=s';
const mb = 1024 * 1024;

ChatMessage video({int sizeBytes = 12 * mb}) => ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: 'them',
      senderName: 'Them',
      senderUsername: 'them',
      senderAvatar: '',
      isMe: false,
      kind: ChatMessageKind.attachment,
      isDeleted: false,
      text: 'clip.mp4',
      status: ChatMessageStatus.sent,
      seqId: 1,
      createdAt: DateTime(2026, 12, 15, 9),
      attachment: ChatAttachment(
        assetId: 'asset-v',
        fileName: 'clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: sizeBytes,
        duration: const Duration(seconds: 42),
      ),
    );

void main() {
  group('DownloadProgress', () {
    test('label: received and total in the total\'s unit', () {
      expect(
        const DownloadProgress(received: 3 * mb + mb ~/ 10, total: 12 * mb)
            .label,
        '3.1 / 12.0 MB',
      );
      expect(
        const DownloadProgress(received: 300 * 1024, total: 2 * mb).label,
        '0.3 / 2.0 MB',
      );
      expect(const DownloadProgress(received: 5 * mb, total: 0).label,
          '5.0 MB', reason: 'size unknown: what has arrived');
    });

    test('fraction, and null while the size is unknown', () {
      expect(const DownloadProgress(received: 3, total: 12).fraction, .25);
      expect(const DownloadProgress(received: 30, total: 12).fraction, 1);
      expect(const DownloadProgress(received: 3, total: 0).fraction, isNull);
    });

    test('listeners hear whole percents, not every chunk', () {
      final progress = ChatDownloadProgress();
      var calls = 0;
      progress.addListener(() => calls++);
      for (var r = 0; r <= 1000; r++) {
        progress.update('a', r, 1000);
      }
      expect(calls, 101, reason: '0% to 100%');
      progress.finish('a');
      expect(progress.of('a'), isNull);
      expect(calls, 102);
      progress.dispose();
    });
  });

  test('a streamed download reports its progress against the size',
      () async {
    final tmp = await Directory.systemTemp.createTemp('dl_progress');
    addTearDown(() => tmp.delete(recursive: true));
    final payload = List<int>.filled(2 * mb, 7);
    final workspace = WorkspaceService(
      client: MockClient.streaming((request, _) async => http.StreamedResponse(
            Stream.fromIterable([
              payload.sublist(0, mb),
              payload.sublist(mb),
            ]),
            200,
            contentLength: payload.length,
          )),
    );
    final seen = <(int, int)>[];
    await workspace.downloadPresignedToFile(
      presignedUrl: storageUrl,
      target: File('${tmp.path}/v.mp4'),
      onProgress: (received, total) => seen.add((received, total)),
    );
    expect(seen, [(0, 2 * mb), (mb, 2 * mb), (2 * mb, 2 * mb)],
        reason: 'the size comes from Content-Length when not given');
  });

  group('video bubble', () {
    Future<void> pump(WidgetTester tester, ChatDownloadProgress? p) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: video(),
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              downloadProgress: p,
            ),
          ),
        ));

    final chip = find.byKey(const ValueKey('video-meta-chip'));
    final ring = find.byKey(const ValueKey('video-download-ring'));

    testWidgets('before downloading: length and size, no ring',
        (tester) async {
      await pump(tester, ChatDownloadProgress());
      expect(tester.widget<Text>(chip).data, '0:42 · 12.0 MB');
      expect(ring, findsNothing);
    });

    testWidgets('while downloading: a ring and how much has arrived',
        (tester) async {
      final progress = ChatDownloadProgress();
      addTearDown(progress.dispose);
      await pump(tester, progress);

      progress.update('asset-v', 3 * mb, 12 * mb);
      await tester.pump();
      expect(tester.widget<Text>(chip).data, '3.0 / 12.0 MB');
      expect(ring, findsOneWidget);
      final indicator = tester.widget<CircularProgressIndicator>(
        find.descendant(
          of: ring,
          matching: find.byType(CircularProgressIndicator),
        ),
      );
      expect(indicator.value, .25);

      progress.finish('asset-v');
      await tester.pump();
      expect(ring, findsNothing);
      expect(tester.widget<Text>(chip).data, '0:42 · 12.0 MB');
    });

    testWidgets('another file downloading leaves this video alone',
        (tester) async {
      final progress = ChatDownloadProgress();
      addTearDown(progress.dispose);
      await pump(tester, progress);
      progress.update('asset-other', mb, 4 * mb);
      await tester.pump();
      expect(ring, findsNothing);
    });
  });
}
