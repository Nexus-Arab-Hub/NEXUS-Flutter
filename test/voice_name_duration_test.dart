import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/models/chat_models.dart';

void main() {
  test('the length round-trips through the file name', () {
    final name =
        voiceNoteFileName(DateTime(2026, 12, 11), const Duration(milliseconds: 6400));
    expect(name, startsWith('voice_'));
    expect(name, endsWith('_6400ms.m4a'));
    expect(voiceDurationFromFileName(name), const Duration(milliseconds: 6400));
  });

  test('older names and other files give no length', () {
    expect(voiceDurationFromFileName('voice_1765411200000.m4a'), isNull);
    expect(voiceDurationFromFileName('report_500ms.m4a'), isNull);
    expect(voiceDurationFromFileName('voice_1_0ms.m4a'), isNull);
    expect(voiceDurationFromFileName(null), isNull);
  });

  test('a received voice note shows its length before it is downloaded', () {
    final message = ChatMessage.fromRow(
      MessageRow(
        localId: 'l1',
        conversationId: 'c1',
        senderId: 'them',
        seqId: 7,
        text: 'voice_1765411200000_6400ms.m4a',
        assetId: 'asset-1',
        status: 'SENT',
        createdAt: '2026-12-11T10:00:00Z',
        updatedAt: '2026-12-11T10:00:00Z',
      ),
      currentUserId: 'me',
    );
    expect(message.attachment?.duration, const Duration(milliseconds: 6400));
  });

  test('a length measured from the file still wins', () {
    final message = ChatMessage.fromRow(
      MessageRow(
        localId: 'l1',
        conversationId: 'c1',
        senderId: 'them',
        seqId: 7,
        text: 'voice_1765411200000_6400ms.m4a',
        assetId: 'asset-1',
        durationMs: 6000,
        status: 'SENT',
        createdAt: '2026-12-11T10:00:00Z',
        updatedAt: '2026-12-11T10:00:00Z',
      ),
      currentUserId: 'me',
    );
    expect(message.attachment?.duration, const Duration(milliseconds: 6000));
  });

  final bars = Uint8List.fromList(
    [for (var i = 0; i < 24; i++) (i * 37 + 11) % 256],
  );

  test('the waveform round-trips through the name, well under 250 chars', () {
    final name = voiceNoteFileName(
      DateTime(2026, 12, 12),
      const Duration(milliseconds: 6400),
      waveform: bars,
    );
    expect(name.length, lessThan(100));
    expect(RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name), isTrue,
        reason: 'safe in a file name');
    expect(voiceWaveformFromFileName(name), bars);
    expect(voiceDurationFromFileName(name), const Duration(milliseconds: 6400));
  });

  test('names without a waveform, and broken ones, give none', () {
    expect(voiceWaveformFromFileName('voice_1_6400ms.m4a'), isNull);
    expect(voiceWaveformFromFileName('voice_1_6400ms_w.m4a'), isNull);
    expect(voiceWaveformFromFileName('voice_1_6400ms_w!!.m4a'), isNull);
    expect(voiceWaveformFromFileName('photo_w${'A' * 10}.m4a'), isNull);
  });

  test('a received voice note draws its waveform before any download', () {
    final name = voiceNoteFileName(
      DateTime(2026, 12, 12),
      const Duration(milliseconds: 6400),
      waveform: bars,
    );
    final message = ChatMessage.fromRow(
      MessageRow(
        localId: 'l1',
        conversationId: 'c1',
        senderId: 'them',
        seqId: 7,
        text: name,
        assetId: 'asset-1',
        status: 'SENT',
        createdAt: '2026-12-12T10:00:00Z',
        updatedAt: '2026-12-12T10:00:00Z',
      ),
      currentUserId: 'me',
    );
    expect(message.voiceWaveform, bars);
    expect(message.kind, ChatMessageKind.voice);
    expect(message.attachment?.duration, const Duration(milliseconds: 6400));
  });

  test('a text message that looks like the name is not a voice note', () {
    final message = ChatMessage.fromRow(
      MessageRow(
        localId: 'l2',
        conversationId: 'c1',
        senderId: 'them',
        seqId: 8,
        text: voiceNoteFileName(DateTime(2026), const Duration(seconds: 2),
            waveform: bars),
        status: 'SENT',
        createdAt: '2026-12-12T10:00:00Z',
        updatedAt: '2026-12-12T10:00:00Z',
      ),
      currentUserId: 'me',
    );
    expect(message.voiceWaveform, isNull);
  });

  group('a voice note arriving live (chat open)', () {
    final wave = Uint8List.fromList([for (var i = 0; i < 40; i++) i * 6]);
    final name = voiceNoteFileName(
      DateTime(2026, 12, 12, 10),
      const Duration(milliseconds: 7300),
      waveform: wave,
    );
    Map<String, dynamic> push() => {
          'message': {
            'local_id': 'l1',
            'conversation_id': 'c1',
            'sender_id': 'other',
            'seq_id': 9,
            'asset_id': 'asset-9',
            'text': name,
            'created_at': '2026-12-12T10:00:00Z',
          },
        };

    test('shows its length and wave at once, before any download', () {
      final m = ChatMessage.fromGatewayMessage(push(), currentUserId: 'me');
      expect(m.attachment!.duration, const Duration(milliseconds: 7300));
      expect(m.attachment!.fileName, name);
      expect(m.voiceWaveform, isNotNull);
      expect(m.voiceWaveform, voiceWaveformFromFileName(name));
    });

    test('the echo of my own note keeps what my phone knew', () {
      const mine = ChatAttachment(
        assetId: 'asset-9',
        fileName: 'voice.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 900,
        uploadState: ChatUploadState.uploaded,
        duration: Duration(seconds: 7),
      );
      const echo = ChatAttachment(
        assetId: 'asset-9',
        fileName: 'asset-9',
        mimeType: '',
        sizeBytes: 0,
        uploadState: ChatUploadState.uploaded,
      );
      final merged = mergeIncomingAttachment(mine, echo)!;
      expect(merged.duration, const Duration(seconds: 7));
      expect(merged.fileName, 'voice.m4a');
      expect(merged.mimeType, 'audio/mp4');
      expect(merged.sizeBytes, 900);
    });
  });
}
