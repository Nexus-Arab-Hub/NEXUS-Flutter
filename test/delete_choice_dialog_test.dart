import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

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

  testWidgets('delete action and confirmation have readable text in dark mode',
      (tester) async {
    final theme = NexusThemeController.instance;
    final wasDark = theme.value;
    theme.value = true;
    addTearDown(() => theme.value = wasDark);
    await pump(tester, message());

    void expectReadable(String label) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      final ink = paragraph.text.style!.color!;
      const surface = Color(0xFF1C1018);
      final contrast =
          (ink.computeLuminance() + .05) / (surface.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: label);
    }

    await tester.longPress(find.textContaining('hello', findRichText: true));
    await tester.pumpAndSettle();
    expectReadable('Delete Message');
    await tester.tap(find.text('Delete Message'));
    await tester.pumpAndSettle();
    expectReadable('Delete message?');
  });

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

    testWidgets(
      'a received message offers only Delete for me for a regular member',
      (tester) async {
        final received = message(isMe: false);
        final calls = await pump(tester, received, withEveryone: false);
        await openDeleteChoice(tester);

        expect(find.text('Delete for everyone'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('delete-for-me')));
        await tester.pumpAndSettle();

        expect(calls.forMe, [received]);
        expect(calls.everyone, isEmpty);
      },
    );

    testWidgets(
      'a group administrator can delete a received message for everyone',
      (tester) async {
        final received = message(isMe: false);
        final calls = await pump(tester, received);
        await openDeleteChoice(tester);

        expect(find.text('Delete for me'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('delete-for-everyone')));
        await tester.pumpAndSettle();

        expect(calls.everyone, [received]);
        expect(calls.forMe, isEmpty);
      },
    );

    testWidgets('if "for me" is not wired, only delete-for-everyone is offered',
        (tester) async {
      final calls = await pump(tester, message(), withForMe: false);
      await openDeleteChoice(tester);

      final forMe = tester.widget<NexusActRow>(
        find.byKey(const ValueKey('delete-for-me')),
      );
      expect(forMe.onTap, isNull);

      await tester.tap(find.byKey(const ValueKey('delete-for-everyone')));
      await tester.pumpAndSettle();
      expect(calls.everyone, hasLength(1));
    });
  });

  test(
    'a regular member cannot request server deletion of a received message',
    () {
      final received = message(isMe: false);
      expect(
        ChatService.canRequestMessageDeletionFromClient(received),
        isFalse,
      );
      expect(
        ChatService.canRequestMessageDeletionFromClient(message()),
        isTrue,
      );
      for (final role in [ConversationRole.admin, ConversationRole.owner]) {
        expect(
          ChatService.canRequestMessageDeletionFromClient(received, role: role),
          isTrue,
        );
        expect(
          ChatService.canRequestMessageDeletionFromClient(
            message(seqId: null),
            role: role,
          ),
          isFalse,
        );
      }
    },
  );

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

      final entry = tester.widget<NexusActRow>(
        find.widgetWithText(NexusActRow, 'Delete Message'),
      );
      expect(entry.onTap, isNull);
      expect(calls.forMe, isEmpty);
    });
  });
}
