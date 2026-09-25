import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';

void main() {
  group('Issue 1: ChatConversation.timeLabel 12-Hour AM/PM Format Tests', () {
    ChatConversation createConversationWithTime(int hour, int minute, {bool isUtc = false}) {
      final now = DateTime.now();
      DateTime dt;
      if (isUtc) {
        // Construct a UTC timestamp that corresponds to today's local hour:minute
        final localTarget = DateTime(now.year, now.month, now.day, hour, minute);
        dt = localTarget.toUtc();
      } else {
        dt = DateTime(now.year, now.month, now.day, hour, minute);
      }

      return ChatConversation(
        id: 'c1',
        name: 'Test Chat',
        description: '',
        avatarUrl: '',
        lastMessage: 'Hello',
        timestamp: dt,
        unreadCount: 0,
        isOnline: false,
        type: ChatType.direct,
      );
    }

    test('00:00 renders as 12:00 AM', () {
      final c = createConversationWithTime(0, 0);
      expect(c.timeLabel, equals('12:00 AM'));
    });

    test('01:05 renders as 1:05 AM', () {
      final c = createConversationWithTime(1, 5);
      expect(c.timeLabel, equals('1:05 AM'));
    });

    test('12:00 renders as 12:00 PM', () {
      final c = createConversationWithTime(12, 0);
      expect(c.timeLabel, equals('12:00 PM'));
    });

    test('13:05 renders as 1:05 PM', () {
      final c = createConversationWithTime(13, 5);
      expect(c.timeLabel, equals('1:05 PM'));
    });

    test('18:30 renders as 6:30 PM', () {
      final c = createConversationWithTime(18, 30);
      expect(c.timeLabel, equals('6:30 PM'));
    });

    test('23:59 renders as 11:59 PM', () {
      final c = createConversationWithTime(23, 59);
      expect(c.timeLabel, equals('11:59 PM'));
    });

    test('UTC timestamp is normalized to local before 12-hour formatting', () {
      // Create a UTC timestamp whose local representation is 18:30
      final c = createConversationWithTime(18, 30, isUtc: true);
      expect(c.timeLabel, equals('6:30 PM'));
    });

    test('Non-today timestamps retain expected labels', () {
      final now = DateTime.now();

      // Yesterday
      final yesterdayDt = DateTime(now.year, now.month, now.day - 1, 14, 0);
      final cYesterday = ChatConversation(
        id: 'c2',
        name: 'Chat Yesterday',
        description: '',
        avatarUrl: '',
        lastMessage: '',
        timestamp: yesterdayDt,
        unreadCount: 0,
        isOnline: false,
        type: ChatType.direct,
      );
      expect(cYesterday.timeLabel, equals('Yesterday'));

      // Older (e.g. 30 days ago)
      final oldDt = now.subtract(const Duration(days: 30));
      final cOld = ChatConversation(
        id: 'c3',
        name: 'Old Chat',
        description: '',
        avatarUrl: '',
        lastMessage: '',
        timestamp: oldDt,
        unreadCount: 0,
        isOnline: false,
        type: ChatType.direct,
      );
      expect(cOld.timeLabel, equals('${oldDt.month}/${oldDt.day}'));
    });
  });

  group('Issue 3: Media & Docs Voice/Audio Exclusion Simulation Tests', () {
    String extensionOf(String fileName) {
      final text = fileName.trim().toLowerCase();
      if (!text.contains('.')) return '';
      final ext = text.split('.').last.trim();
      if (ext.contains('/') || ext.contains('\\')) return '';
      return ext;
    }

    bool isAudioOrVoice(ChatMessage message, ChatAttachment attachment) {
      if (message.kind == ChatMessageKind.voice) return true;

      final mime = attachment.mimeType.trim().toLowerCase();
      if (mime.startsWith('audio/') || mime.contains('voice')) return true;

      var ext = extensionOf(attachment.fileName);
      if (ext.isEmpty && message.text != null) {
        ext = extensionOf(message.text!);
      }

      return const {
        'm4a',
        'mp3',
        'wav',
        'aac',
        'ogg',
        'opus',
        'flac',
        'amr',
      }.contains(ext);
    }

    bool isVideo(ChatAttachment attachment) {
      final mime = attachment.mimeType.toLowerCase();
      if (mime.startsWith('video/')) return true;
      final ext = extensionOf(attachment.fileName);
      return const {
        'mp4',
        'mov',
        'm4v',
        'mkv',
        'avi',
        'webm',
        '3gp',
        'flv',
        'wmv',
      }.contains(ext);
    }

    bool isImage(ChatAttachment attachment) {
      final mime = attachment.mimeType.toLowerCase();
      if (mime.startsWith('image/')) return true;
      final ext = extensionOf(attachment.fileName);
      return const {
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'bmp',
        'svg',
        'heic',
        'heif',
      }.contains(ext);
    }

    ChatMessage makeMsg({
      required String id,
      required String fileName,
      required String mimeType,
      ChatMessageKind kind = ChatMessageKind.attachment,
      String? text,
    }) {
      return ChatMessage(
        localId: id,
        conversationId: 'c1',
        senderId: 'user-1',
        senderName: 'User One',
        isMe: false,
        kind: kind,
        text: text,
        status: ChatMessageStatus.sent,
        createdAt: DateTime.now(),
        attachment: ChatAttachment(
          assetId: 'asset-$id',
          fileName: fileName,
          mimeType: mimeType,
          sizeBytes: 1024,
        ),
      );
    }

    test('Images and videos are routed to Media', () {
      final items = [
        makeMsg(id: '1', fileName: 'photo.jpg', mimeType: 'image/jpeg'),
        makeMsg(id: '2', fileName: 'picture.png', mimeType: 'image/png'),
        makeMsg(id: '3', fileName: 'clip.mp4', mimeType: 'video/mp4'),
        makeMsg(id: '4', fileName: 'movie.mov', mimeType: 'video/quicktime'),
      ];

      for (final msg in items) {
        final attachment = msg.attachment!;
        expect(isAudioOrVoice(msg, attachment), isFalse, reason: '${attachment.fileName} should not be audio');
        final goesToMedia = isImage(attachment) || isVideo(attachment);
        expect(goesToMedia, isTrue, reason: '${attachment.fileName} should go to Media');
      }
    });

    test('Documents and files are routed to Docs and NOT excluded', () {
      final docs = [
        makeMsg(id: '5', fileName: 'contract.pdf', mimeType: 'application/pdf'),
        makeMsg(id: '6', fileName: 'report.docx', mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        makeMsg(id: '7', fileName: 'budget.xlsx', mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
        makeMsg(id: '8', fileName: 'slides.pptx', mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation'),
        makeMsg(id: '9', fileName: 'archive.zip', mimeType: 'application/zip'),
      ];

      for (final msg in docs) {
        final attachment = msg.attachment!;
        expect(isAudioOrVoice(msg, attachment), isFalse, reason: '${attachment.fileName} should not be audio');
        final goesToMedia = isImage(attachment) || isVideo(attachment);
        expect(goesToMedia, isFalse, reason: '${attachment.fileName} should NOT go to Media');
        // Because it does not go to Media, it lands in Docs
      }
    });

    test('Voice and audio messages are excluded from both Media and Docs', () {
      final audioItems = [
        makeMsg(id: '10', fileName: 'voice_note.m4a', mimeType: 'audio/m4a', kind: ChatMessageKind.voice),
        makeMsg(id: '11', fileName: 'voice_note.m4a', mimeType: 'audio/mp4'),
        makeMsg(id: '12', fileName: 'audio_track.mp3', mimeType: 'audio/mpeg'),
        makeMsg(id: '13', fileName: 'voice_memo.wav', mimeType: 'audio/wav'),
        makeMsg(id: '14', fileName: 'sample.aac', mimeType: 'audio/aac'),
        makeMsg(id: '15', fileName: 'podcast.ogg', mimeType: 'audio/ogg'),
        makeMsg(id: '16', fileName: 'recording.opus', mimeType: 'audio/opus'),
        makeMsg(id: '17', fileName: 'music.flac', mimeType: 'audio/flac'),
        makeMsg(id: '18', fileName: 'note.amr', mimeType: 'audio/amr'),
        makeMsg(id: '19', fileName: 'unknown_audio', mimeType: 'audio/custom'),
      ];

      for (final msg in audioItems) {
        final attachment = msg.attachment!;
        expect(isAudioOrVoice(msg, attachment), isTrue,
            reason: '${attachment.fileName} (${attachment.mimeType}, kind=${msg.kind}) must be excluded from both Media and Docs');
      }
    });
  });
}
