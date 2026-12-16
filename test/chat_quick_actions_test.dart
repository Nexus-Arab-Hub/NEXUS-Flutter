import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage msg(
  String id, {
  ChatMessageKind kind = ChatMessageKind.text,
  bool deleted = false,
}) {
  final voice = kind == ChatMessageKind.voice;
  return ChatMessage(
    localId: id,
    clientLabel: id,
    conversationId: 'c1',
    senderId: 'them',
    senderName: 'Them',
    senderUsername: 'them',
    senderAvatar: '',
    isMe: false,
    kind: deleted ? ChatMessageKind.deleted : kind,
    isDeleted: deleted,
    text: voice ? 'voice_$id.m4a' : 'hello $id',
    status: ChatMessageStatus.sent,
    seqId: int.parse(id.substring(1)),
    createdAt: DateTime(2026, 12, 15, 9),
    attachment: voice
        ? ChatAttachment(
            assetId: 'asset-$id',
            fileName: 'voice_$id.m4a',
            mimeType: 'audio/mp4',
            sizeBytes: 1000,
          )
        : null,
  );
}

void main() {
  group('voice notes play one after another', () {
    const v = ChatMessageKind.voice;

    test('the next message, when it is a voice note', () {
      final chat = [msg('m1', kind: v), msg('m2', kind: v), msg('m3')];
      expect(nextVoiceNoteAfter(chat, 'm1')?.localId, 'm2');
    });

    test('stops at anything else, at the end, or a deleted note', () {
      final chat = [
        msg('m1', kind: v),
        msg('m2'),
        msg('m3', kind: v),
        msg('m4', kind: v, deleted: true),
        msg('m5', kind: v),
      ];
      expect(nextVoiceNoteAfter(chat, 'm1'), isNull, reason: 'text next');
      expect(nextVoiceNoteAfter(chat, 'm3'), isNull, reason: 'deleted next');
      expect(nextVoiceNoteAfter(chat, 'm5'), isNull, reason: 'last one');
      expect(nextVoiceNoteAfter(chat, 'gone'), isNull);
    });
  });

  testWidgets('a double tap on the bubble calls onDoubleTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: msg('m1'),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDoubleTap: () => taps++,
        ),
      ),
    ));
    final text = find.textContaining('hello m1', findRichText: true);
    await tester.tap(text);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(text);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
