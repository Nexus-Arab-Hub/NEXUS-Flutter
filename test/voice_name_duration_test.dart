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
}
