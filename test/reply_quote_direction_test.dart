import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/utils/text_direction.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage reply(String text, String quote) => ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: 'me',
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: true,
      kind: ChatMessageKind.text,
      isDeleted: false,
      text: text,
      status: ChatMessageStatus.sent,
      seqId: 2,
      createdAt: DateTime(2026, 12, 8, 21, 19),
      replyTo: ChatReplyPreview(
        localId: 'q1',
        senderId: 'other',
        senderName: 'Gamal',
        text: quote,
        kind: ChatMessageKind.text,
      ),
    );

Future<void> pumpBubble(
  WidgetTester tester,
  ChatMessage message, {
  TextDirection app = TextDirection.ltr,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: app,
      child: Scaffold(
        body: ConversationMessageBubble(
          message: message,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  for (final app in TextDirection.values) {
    testWidgets('a short quote fills the bubble above a long Arabic reply '
        '(${app.name} app)', (tester) async {
      await pumpBubble(
        tester,
        reply('لها دي عدلتها في النسخه إلي معايا من امبارح', 'ok'),
        app: app,
      );
      final quote = tester.getRect(find.byKey(const ValueKey('bubble-reply-row')));
      final text = tester.getRect(find.byType(RichText).last);
      expect(quote.width, greaterThanOrEqualTo(text.width - 0.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('under a wider quote, Arabic text sits on the right and English '
      'on the left', (tester) async {
    const longQuote = 'This is a much longer quoted message than the reply';
    await pumpBubble(tester, reply('تمام', longQuote));
    final quote = tester.getRect(find.byKey(const ValueKey('bubble-reply-row')));
    final arabic = tester.getRect(find.text('تمام', findRichText: true));
    // The time stays at the end, so the Arabic words sit just before it.
    expect(arabic.center.dx, greaterThan(quote.center.dx),
        reason: 'Arabic reply sits on the right side');

    await pumpBubble(tester, reply('ok', longQuote));
    final quote2 =
        tester.getRect(find.byKey(const ValueKey('bubble-reply-row')));
    final english = tester.getRect(find.text('ok', findRichText: true));
    expect((english.left - quote2.left).abs(), lessThan(2),
        reason: 'English reply starts on the left edge');
  });

  testWidgets('a field follows the language being typed', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TypingDirection(
          controller: controller,
          builder: (_, direction) =>
              TextField(controller: controller, textDirection: direction),
        ),
      ),
    ));
    TextDirection? fieldDirection() =>
        tester.widget<EditableText>(find.byType(EditableText)).textDirection;

    expect(fieldDirection(), isNull);
    await tester.enterText(find.byType(TextField), 'مرحبا hello');
    await tester.pump();
    expect(fieldDirection(), TextDirection.rtl);
    await tester.enterText(find.byType(TextField), 'hello مرحبا');
    await tester.pump();
    expect(fieldDirection(), TextDirection.ltr);
  });
}
