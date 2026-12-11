// Shots of message bubbles: text and edge-to-edge photos.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

import 'harness.dart';

void main() {
  setUpAll(loadUxFonts);
  testWidgets('bubbles', (t) async {
    final im = img.Image(width: 400, height: 300);
    for (var y = 0; y < 300; y++) {
      for (var x = 0; x < 400; x++) {
        im.setPixelRgb(x, y, 90 + y ~/ 3, 150 + y ~/ 4, 230 - x ~/ 4);
      }
    }
    final bytes = img.encodePng(im);
    ChatMessage m(String id, bool me, {String? text, bool photo = false}) =>
        ChatMessage(
          localId: id,
          conversationId: 'c1',
          senderId: me ? 'me' : 'u2',
          senderName: 'Sara Ahmed',
          isMe: me,
          kind: photo ? ChatMessageKind.attachment : ChatMessageKind.text,
          text: text,
          attachment: photo
              ? ChatAttachment(
                  assetId: 'a$id',
                  fileName: 'p.png',
                  mimeType: 'image/png',
                  sizeBytes: 10,
                  pixelWidth: 400,
                  pixelHeight: 300,
                )
              : null,
          status: ChatMessageStatus.read,
          seqId: int.parse(id),
          createdAt: DateTime(2026, 12, 9, 0, 49),
        );
    Widget b(ChatMessage msg) => ConversationMessageBubble(
          message: msg,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          inlineImageBytes: msg.attachment == null ? null : bytes,
        );
    phone(t);
    await t.pumpWidget(app(Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 60, 12, 12),
        children: [
          b(m('1', false, text: 'Did you see the new message info screen?')),
          b(m('2', true, text: 'Yes! It looks great')),
          b(m('3', false, photo: true)),
          b(m('4', true, photo: true)),
          b(m('5', true, text: 'wow')),
        ],
      ),
    )));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await settle(t, 10);
    await snap(t, 'after_bubbles');
  });
}
