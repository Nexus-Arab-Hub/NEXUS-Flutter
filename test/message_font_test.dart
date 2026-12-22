import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/theme/app_typography.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

const _text = 'السلام عليكم يا جماعة';

/// The same text being typed and already sent, on one screen.
Future<void> _pump(WidgetTester tester, {double scale = 1}) async {
  final controller = TextEditingController(text: _text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: NexusMaterialTheme.of(NexusPalette.light),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(800, 600),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          body: Column(
            children: [
              ConversationMessageBubble(
                message: ChatMessage(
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
                  text: _text,
                  status: ChatMessageStatus.sent,
                  seqId: 2,
                  createdAt: DateTime(2026, 12, 22, 21, 19),
                ),
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                onDeleteUnsent: () {},
              ),
              ConversationComposer(
                controller: controller,
                replyingTo: null,
                pendingOfflineCount: 0,
                isRecording: false,
                onSendText: () {},
                onCancelReply: () {},
                onRetryAll: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

RenderParagraph _sent(WidgetTester tester) => tester.renderObject(
  find.byWidgetPredicate(
    (w) => w is RichText && w.text.toPlainText() == _text,
  ),
);

RenderEditable _typed(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;

void main() {
  for (final scale in [1.0, 1.4]) {
    testWidgets('a message keeps its font once sent (text size x$scale)', (
      tester,
    ) async {
      await _pump(tester, scale: scale);
      final sent = _sent(tester);
      final typed = _typed(tester);
      final a = sent.text.style!;
      final b = typed.text!.style!;

      expect(a.fontFamily, AppTypography.sansFamily);
      expect(b.fontFamily, a.fontFamily);
      expect(b.fontWeight, a.fontWeight);
      expect(b.fontSize, a.fontSize);
      expect(b.height, a.height);
      expect(sent.textScaler.scale(15), 15 * scale);
      expect(typed.textScaler.scale(15), 15 * scale);
    });
  }
}
