import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage message({
  int? seqId = 7,
  bool isMe = true,
  bool deleted = false,
  ChatMessageStatus status = ChatMessageStatus.sent,
}) =>
    ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: isMe ? 'me' : 'peer',
      senderName: isMe ? 'Me' : 'Peer',
      senderUsername: 'u',
      senderAvatar: '',
      isMe: isMe,
      kind: deleted ? ChatMessageKind.deleted : ChatMessageKind.text,
      isDeleted: deleted,
      text: 'hello',
      status: status,
      seqId: seqId,
      createdAt: DateTime(2026, 10, 16, 9),
    );

class Calls {
  final everyone = <ChatMessage>[];
  final forMe = <ChatMessage>[];
  var unsent = 0;
}

void main() {
  Future<Calls> pump(
    WidgetTester tester,
    ChatMessage msg, {
    bool withEveryone = true,
    bool withForMe = true,
  }) async {
    final calls = Calls();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: msg,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () => calls.unsent++,
          onDeleteMessage: withEveryone ? calls.everyone.add : null,
          onDeleteForMe: withForMe ? calls.forMe.add : null,
        ),
      ),
    ));
    return calls;
  }

  Future<void> openDeleteChoice(WidgetTester tester) async {
    await tester.longPress(find.textContaining('hello', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Message'));
    await tester.pumpAndSettle();
  }

  group('Delete confirmation offers two clearly different options', () {
    testWidgets('both options are shown and nothing is deleted yet',
        (tester) async {
      final calls = await pump(tester, message());
      await openDeleteChoice(tester);

      expect(find.text('Delete message?'), findsOneWidget);
      expect(find.text('Delete for everyone'), findsOneWidget);
      expect(find.text('Delete for me'), findsOneWidget);
      expect(find.textContaining('all participants'), findsOneWidget);
      expect(find.textContaining('on this device only'), findsOneWidget);

      expect(calls.everyone, isEmpty);
      expect(calls.forMe, isEmpty);
      expect(calls.unsent, 0);
    });

    testWidgets('"Delete for me" runs only the local callback', (tester) async {
      final calls = await pump(tester, message());
      await openDeleteChoice(tester);

      await tester.tap(find.byKey(const ValueKey('delete-for-me')));
      await tester.pumpAndSettle();

      expect(calls.forMe.map((m) => m.seqId), [7]);
      expect(calls.everyone, isEmpty,
          reason: 'the server delete request must not be used');
      expect(find.text('Delete message?'), findsNothing);
    });

    testWidgets('"Delete for everyone" runs only the existing server callback',
        (tester) async {
      final calls = await pump(tester, message());
      await openDeleteChoice(tester);

      await tester.tap(find.byKey(const ValueKey('delete-for-everyone')));
      await tester.pumpAndSettle();

      expect(calls.everyone.map((m) => m.seqId), [7]);
      expect(calls.forMe, isEmpty);
    });

    testWidgets('Cancel deletes nothing', (tester) async {
      final calls = await pump(tester, message());
      await openDeleteChoice(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(calls.everyone, isEmpty);
      expect(calls.forMe, isEmpty);
      expect(find.text('Delete message?'), findsNothing);
    });

    testWidgets("works for someone else's message in a group too", (tester) async {
      final calls = await pump(tester, message(isMe: false));
      await openDeleteChoice(tester);

      await tester.tap(find.byKey(const ValueKey('delete-for-me')));
      await tester.pumpAndSettle();

      expect(calls.forMe, hasLength(1));
      expect(calls.everyone, isEmpty);
    });

    testWidgets('if delete-for-everyone is unavailable, "for me" still works',
        (tester) async {
      final calls = await pump(tester, message(), withEveryone: false);
      await openDeleteChoice(tester);

      final everyone = tester.widget<ListTile>(
        find.byKey(const ValueKey('delete-for-everyone')),
      );
      expect(everyone.enabled, isFalse);

      await tester.tap(find.byKey(const ValueKey('delete-for-me')));
      await tester.pumpAndSettle();
      expect(calls.forMe, hasLength(1));
    });

    testWidgets('if "for me" is not wired, only delete-for-everyone is offered',
        (tester) async {
      final calls = await pump(tester, message(), withForMe: false);
      await openDeleteChoice(tester);

      final forMe = tester.widget<ListTile>(
        find.byKey(const ValueKey('delete-for-me')),
      );
      expect(forMe.enabled, isFalse);

      await tester.tap(find.byKey(const ValueKey('delete-for-everyone')));
      await tester.pumpAndSettle();
      expect(calls.everyone, hasLength(1));
    });
  });

  group('eligibility rules are preserved', () {
    testWidgets('an unsent message keeps the existing direct delete (no sheet)',
        (tester) async {
      final calls = await pump(
        tester,
        message(seqId: null, status: ChatMessageStatus.pending),
      );
      await tester.longPress(find.textContaining('hello', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Message'));
      await tester.pumpAndSettle();

      expect(calls.unsent, 1);
      expect(find.text('Delete message?'), findsNothing);
      expect(calls.forMe, isEmpty);
      expect(calls.everyone, isEmpty);
    });

    testWidgets('a message already deleted for everyone has no actions',
        (tester) async {
      await pump(tester, message(deleted: true));
      await tester.longPress(find.byType(ConversationMessageBubble));
      await tester.pumpAndSettle();

      expect(find.text('Delete Message'), findsNothing);
      expect(find.text('Delete for me'), findsNothing);
    });

    testWidgets('a message without a server id cannot be deleted for me',
        (tester) async {
      final calls = await pump(tester, message(seqId: null, isMe: false));
      await tester.longPress(find.textContaining('hello', findRichText: true));
      await tester.pumpAndSettle();

      final entry = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'Delete Message'),
      );
      expect(entry.enabled, isFalse);
      expect(calls.forMe, isEmpty);
    });
  });
}
