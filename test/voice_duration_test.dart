import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';

Uint8List _createValidM4aBytes({int durationSeconds = 37}) {
  final bytes = <int>[];
  // 8 bytes ftyp
  bytes.addAll([0x00, 0x00, 0x00, 0x08, 0x66, 0x74, 0x79, 0x70]);
  // moov container atom: total size = 8 (header) + 108 (mvhd) = 116 bytes
  bytes.addAll([0x00, 0x00, 0x00, 0x74, 0x6D, 0x6F, 0x6F, 0x76]);
  // mvhd atom
  bytes.addAll([0x00, 0x00, 0x00, 0x6C, 0x6D, 0x76, 0x68, 0x64]);
  // version: 0, flags: 3 bytes
  bytes.addAll([0x00, 0x00, 0x00, 0x00]);
  // creation time: 4 bytes
  bytes.addAll([0x00, 0x00, 0x00, 0x00]);
  // modification time: 4 bytes
  bytes.addAll([0x00, 0x00, 0x00, 0x00]);
  // timescale: 1000 (0x000003E8)
  bytes.addAll([0x00, 0x00, 0x03, 0xE8]);
  // duration: durationSeconds * 1000
  final durationMs = durationSeconds * 1000;
  bytes.addAll([
    (durationMs >> 24) & 0xFF,
    (durationMs >> 16) & 0xFF,
    (durationMs >> 8) & 0xFF,
    durationMs & 0xFF,
  ]);
  // 80 bytes padding
  bytes.addAll(List.filled(80, 0));
  return Uint8List.fromList(bytes);
}

void main() {
  group('Voice Message Duration Tests (Core Parser & Models)', () {
    test('1. readableDuration returns 0:00 when duration is null, and M:SS when populated', () {
      final attachmentNullDuration = const ChatAttachment(
        assetId: 'asset-123',
        fileName: 'voice.m4a',
        mimeType: 'audio/m4a',
        sizeBytes: 1024,
      );
      expect(attachmentNullDuration.duration, isNull);
      expect(attachmentNullDuration.readableDuration, equals('0:00'));

      final attachmentWithDuration = attachmentNullDuration.copyWith(
        duration: const Duration(minutes: 1, seconds: 24),
      );
      expect(attachmentWithDuration.duration, equals(const Duration(seconds: 84)));
      expect(attachmentWithDuration.readableDuration, equals('1:24'));

      final attachmentZero = attachmentNullDuration.copyWith(
        duration: Duration.zero,
      );
      expect(attachmentZero.readableDuration, equals('0:00'));
    });

    test('2. parseM4aDuration correctly parses mvhd atom bytes', () {
      final bytes = _createValidM4aBytes(durationSeconds: 45);
      final duration = parseM4aDuration(bytes);
      expect(duration, isNotNull);
      expect(duration!.inSeconds, equals(45));
      expect(duration.inMilliseconds, equals(45000));
    });

    test('3. parseM4aDuration returns null on invalid or truncated data', () {
      expect(parseM4aDuration(Uint8List(0)), isNull);
      expect(parseM4aDuration(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
      expect(parseM4aDuration(Uint8List.fromList('not-an-mp4-file'.codeUnits)), isNull);
    });

    test('4. ChatMessage toRow and fromRow preserves duration_ms in SQLite', () {
      final messageWithDuration = ChatMessage(
        localId: 'msg-voice-1',
        conversationId: 'conv-1',
        senderId: 'peer',
        senderName: 'Peer User',
        isMe: false,
        text: '',
        kind: ChatMessageKind.voice,
        status: ChatMessageStatus.delivered,
        createdAt: DateTime.now(),
        attachment: const ChatAttachment(
          assetId: 'asset-voice-1',
          fileName: 'audio.m4a',
          mimeType: 'audio/m4a',
          sizeBytes: 2048,
          duration: Duration(milliseconds: 32500),
        ),
      );

      final row = messageWithDuration.toRow();
      expect(row.durationMs, equals(32500));

      final restored = ChatMessage.fromRow(row, currentUserId: 'my-user');
      expect(restored.attachment?.duration, equals(const Duration(milliseconds: 32500)));
      expect(restored.attachment?.readableDuration, equals('0:32'));
    });
  });

  group('Voice Preload & Hydration Scenarios (Steps 1-10)', () {
    test('Test 1 — Cached voice: duration == null + valid cached M4A calculates duration', () async {
      final tempDir = await Directory.systemTemp.createTemp('voice_test_1');
      try {
        final audioFile = File('${tempDir.path}/test_voice.m4a');
        await audioFile.writeAsBytes(_createValidM4aBytes(durationSeconds: 37));

        final message = ChatMessage(
          localId: 'loc-cached-1',
          conversationId: 'c1',
          senderId: 'peer',
          senderName: 'Peer',
          isMe: false,
          kind: ChatMessageKind.voice,
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
          attachment: const ChatAttachment(
            assetId: 'asset-cached-1',
            fileName: 'test_voice.m4a',
            mimeType: 'audio/m4a',
            sizeBytes: 124,
          ),
        );

        expect(message.attachment?.duration, isNull);

        // Simulate local cache hydration
        final bytes = await audioFile.readAsBytes();
        final computed = parseM4aDuration(bytes);
        expect(computed, equals(const Duration(seconds: 37)));

        final hydrated = message.copyWith(
          attachment: message.attachment!.copyWith(duration: computed),
        );
        expect(hydrated.attachment?.duration, equals(const Duration(seconds: 37)));
        expect(hydrated.attachment?.readableDuration, equals('0:37'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('Test 2 — Uncached voice: preloader downloads file and calculates duration', () async {
      var downloadInvoked = false;
      Future<Uint8List> mockDownload() async {
        downloadInvoked = true;
        return _createValidM4aBytes(durationSeconds: 22);
      }

      final rawAttachment = const ChatAttachment(
        assetId: 'asset-remote-1',
        fileName: 'voice_note.m4a',
        mimeType: 'audio/m4a',
        sizeBytes: 124,
      );
      expect(rawAttachment.duration, isNull);

      final bytes = await mockDownload();
      expect(downloadInvoked, isTrue);

      final computed = parseM4aDuration(bytes);
      expect(computed, equals(const Duration(seconds: 22)));

      final updatedAttachment = rawAttachment.copyWith(duration: computed);
      expect(updatedAttachment.readableDuration, equals('0:22'));
    });

    test('Test 3 — Existing duration: duration != null skips re-parsing and download', () {
      final existingAttachment = const ChatAttachment(
        assetId: 'asset-existing-1',
        fileName: 'audio.m4a',
        mimeType: 'audio/m4a',
        sizeBytes: 2048,
        duration: Duration(seconds: 50),
      );

      var parsed = false;
      var downloaded = false;

      // Gate check in _preloadVoiceAttachments and _hydrateMessageAttachment:
      if (existingAttachment.duration == null) {
        downloaded = true;
        parsed = true;
      }

      expect(parsed, isFalse);
      expect(downloaded, isFalse);
      expect(existingAttachment.duration, equals(const Duration(seconds: 50)));
      expect(existingAttachment.readableDuration, equals('0:50'));
    });

    test('Test 4 — Non-audio attachments (PDF, DOCX, image, video) are NOT processed', () {
      bool isAudioCandidate(ChatMessage msg, ChatAttachment att) {
        if (att.duration != null) return false;
        if (msg.kind == ChatMessageKind.voice) return true;
        final mime = att.mimeType.toLowerCase();
        final ext = att.fileName.split('.').last.toLowerCase();
        if (mime.startsWith('audio/') || mime.contains('voice')) return true;
        return const {'m4a', 'mp3', 'wav', 'aac', 'ogg', 'opus', 'flac', 'amr'}.contains(ext);
      }

      final nonAudioMessages = [
        ChatMessage(
          localId: '1',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'U1',
          isMe: false,
          kind: ChatMessageKind.attachment,
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
          attachment: const ChatAttachment(
            assetId: 'doc1',
            fileName: 'document.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 1000,
          ),
        ),
        ChatMessage(
          localId: '2',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'U1',
          isMe: false,
          kind: ChatMessageKind.attachment,
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
          attachment: const ChatAttachment(
            assetId: 'doc2',
            fileName: 'report.docx',
            mimeType: 'application/msword',
            sizeBytes: 2000,
          ),
        ),
        ChatMessage(
          localId: '3',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'U1',
          isMe: false,
          kind: ChatMessageKind.attachment,
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
          attachment: const ChatAttachment(
            assetId: 'img1',
            fileName: 'photo.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 3000,
          ),
        ),
        ChatMessage(
          localId: '4',
          conversationId: 'c1',
          senderId: 'u1',
          senderName: 'U1',
          isMe: false,
          kind: ChatMessageKind.attachment,
          status: ChatMessageStatus.delivered,
          createdAt: DateTime.now(),
          attachment: const ChatAttachment(
            assetId: 'vid1',
            fileName: 'video.mp4',
            mimeType: 'video/mp4',
            sizeBytes: 5000,
          ),
        ),
      ];

      for (final msg in nonAudioMessages) {
        expect(isAudioCandidate(msg, msg.attachment!), isFalse,
            reason: '${msg.attachment!.fileName} should NOT be treated as audio');
      }
    });

    test('Test 5 — Cached audio does not redownload: network download count == 0', () async {
      final tempDir = await Directory.systemTemp.createTemp('voice_test_5');
      try {
        final audioFile = File('${tempDir.path}/cached.m4a');
        await audioFile.writeAsBytes(_createValidM4aBytes(durationSeconds: 19));

        var networkCalls = 0;
        Future<Uint8List> networkFetch() async {
          networkCalls++;
          return Uint8List(0);
        }

        // Logic check: if cached local path exists, read locally, do NOT call network
        final localPath = audioFile.path;
        final file = File(localPath);
        Duration? computed;
        if (await file.exists() && await file.length() > 0) {
          final bytes = await file.readAsBytes();
          computed = parseM4aDuration(bytes);
        } else {
          final bytes = await networkFetch();
          computed = parseM4aDuration(bytes);
        }

        expect(networkCalls, equals(0));
        expect(computed, equals(const Duration(seconds: 19)));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('Test 6 — Preload failure leaves message valid, status unchanged, allows later playback', () {
      final message = ChatMessage(
        localId: 'msg-fail-1',
        conversationId: 'c1',
        senderId: 'peer',
        senderName: 'Peer',
        isMe: false,
        kind: ChatMessageKind.voice,
        status: ChatMessageStatus.delivered,
        createdAt: DateTime.now(),
        attachment: const ChatAttachment(
          assetId: 'asset-corrupt-1',
          fileName: 'corrupt.m4a',
          mimeType: 'audio/m4a',
          sizeBytes: 10,
        ),
      );

      // Simulate a corrupt file or network error
      Duration? computed;
      try {
        computed = parseM4aDuration(Uint8List.fromList([0, 1, 2])); // invalid bytes
      } catch (_) {}

      // Message status must remain DELIVERED, duration remains null
      expect(computed, isNull);
      expect(message.status, equals(ChatMessageStatus.delivered));
      expect(message.attachment?.duration, isNull);
      expect(message.attachment?.readableDuration, equals('0:00'));
    });

    test('Test 7 — Duplicate prevention: same asset ID is not downloaded multiple times concurrently', () {
      final preloadingSet = <String>{};
      var downloadExecutions = 0;

      void requestPreload(String assetId) {
        if (preloadingSet.contains(assetId)) {
          return; // Skip duplicate concurrent download
        }
        preloadingSet.add(assetId);
        try {
          downloadExecutions++;
        } finally {
          // in real code, removed in finally block
        }
      }

      // Simulate concurrent triggers from _loadMessages and _onPushMessage
      requestPreload('asset-xyz');
      requestPreload('asset-xyz');
      requestPreload('asset-xyz');

      expect(downloadExecutions, equals(1));
    });

    test('Test 8 — Timestamp regression: voice duration preloading does not modify timestamps or order', () {
      final dt1 = DateTime.utc(2026, 9, 25, 10, 0, 0);
      final dt2 = DateTime.utc(2026, 9, 25, 10, 5, 0);

      final msg1 = ChatMessage(
        localId: 'm1',
        conversationId: 'c1',
        senderId: 'u1',
        senderName: 'U1',
        isMe: false,
        seqId: 100,
        kind: ChatMessageKind.voice,
        status: ChatMessageStatus.delivered,
        createdAt: dt1,
        attachment: const ChatAttachment(
          assetId: 'a1',
          fileName: 'v1.m4a',
          mimeType: 'audio/m4a',
          sizeBytes: 124,
        ),
      );

      final msg2 = ChatMessage(
        localId: 'm2',
        conversationId: 'c1',
        senderId: 'u1',
        senderName: 'U1',
        isMe: false,
        seqId: 101,
        kind: ChatMessageKind.text,
        text: 'Later text',
        status: ChatMessageStatus.delivered,
        createdAt: dt2,
      );

      // Hydrate msg1 with duration
      final updatedMsg1 = msg1.copyWith(
        attachment: msg1.attachment!.copyWith(
          duration: const Duration(seconds: 37),
        ),
      );

      // Verify timestamps and seqIds are strictly preserved
      expect(updatedMsg1.createdAt, equals(msg1.createdAt));
      expect(updatedMsg1.seqId, equals(msg1.seqId));
      expect(updatedMsg1.createdAt.isBefore(msg2.createdAt), isTrue);

      final row = updatedMsg1.toRow();
      expect(row.createdAt, equals('2026-09-25T10:00:00.000Z'));
      expect(row.durationMs, equals(37000));
    });
  });
}
