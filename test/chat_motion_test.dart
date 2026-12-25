import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// Small movements of the chat: each plays for a change, never for a row
/// that is only scrolled into view, and never with animations turned off.
void main() {
  Widget app(Widget child, {bool still = false}) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: NexusScope(palette: NexusPalette.light, child: page!),
    ),
    home: Scaffold(
      body: Align(alignment: Alignment.bottomCenter, child: child),
    ),
  );

  ChatMessage message([List<String> reactions = const []]) => ChatMessage(
    localId: 'm1',
    conversationId: 'c1',
    senderId: 'sara',
    senderName: 'Sara',
    isMe: false,
    kind: ChatMessageKind.text,
    text: 'hello',
    status: ChatMessageStatus.delivered,
    seqId: 1,
    createdAt: DateTime.utc(2026, 12, 25),
    reactions: [
      for (final (i, emoji) in reactions.indexed)
        ChatReaction(
          userId: 'u$i',
          emoji: emoji,
          createdAt: DateTime.utc(2026, 12, 25),
        ),
    ],
  );

  double scaleAround(WidgetTester tester, Finder child) => tester
      .widget<ScaleTransition>(
        find.ancestor(of: child, matching: find.byType(ScaleTransition)).first,
      )
      .scale
      .value;

  group('reactions', () {
    Widget bubble(List<String> reactions, {bool still = false}) => app(
      ConversationMessageBubble(
        message: message(reactions),
        isHighlighted: false,
        searchQuery: '',
        onRetry: () {},
        onDeleteUnsent: () {},
      ),
      still: still,
    );
    double scale(WidgetTester tester) =>
        scaleAround(tester, find.text('👍'));

    testWidgets('bounce when they change, not when first shown', (
      tester,
    ) async {
      await tester.pumpWidget(bubble(['👍']));
      expect(scale(tester), 1);
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(bubble(['👍', '👍']));
      expect(scale(tester), closeTo(.7, .01));
      await tester.pumpAndSettle();
      expect(scale(tester), 1);

      // The same reactions again (a sync): nothing moves.
      await tester.pumpWidget(bubble(['👍', '👍']));
      expect(scale(tester), 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the first one on a message bounces too', (tester) async {
      await tester.pumpWidget(bubble([]));
      await tester.pumpWidget(bubble(['👍']));
      expect(scale(tester), closeTo(.7, .01));
      await tester.pumpAndSettle();
      await tester.pumpWidget(bubble([]));
      expect(find.text('👍'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stay still with animations off', (tester) async {
      await tester.pumpWidget(bubble([], still: true));
      await tester.pumpWidget(bubble(['👍'], still: true));
      expect(scale(tester), 1);
    });
  });

  testWidgets('the unread count beats when it goes up, not when it is read', (
    tester,
  ) async {
    Widget row(int unread, {bool still = false}) => app(
      ChatListItem(
        chat: ChatConversation(
          id: 'c1',
          name: 'Sara',
          avatarUrl: '',
          lastMessage: 'hi',
          timestamp: DateTime(2026, 12, 25),
          unreadCount: unread,
          isOnline: false,
          type: ChatType.direct,
        ),
        onTap: () {},
      ),
      still: still,
    );
    Future<double> middle(int count) async {
      await tester.pump(const Duration(milliseconds: 80));
      return scaleAround(tester, find.text('$count'));
    }

    await tester.pumpWidget(row(2));
    expect(await middle(2), 1);
    await tester.pumpWidget(row(3));
    expect(await middle(3), greaterThan(1.1));
    await tester.pumpAndSettle();
    expect(scaleAround(tester, find.text('3')), 1);
    await tester.pumpWidget(row(1));
    expect(await middle(1), 1);
    await tester.pumpWidget(row(0));
    await tester.pumpWidget(row(1)); // a new message in a chat all read
    expect(await middle(1), greaterThan(1.1));
    await tester.pumpAndSettle();
    await tester.pumpWidget(row(1, still: true));
    await tester.pumpWidget(row(5, still: true));
    expect(await middle(5), 1);
  });

  group('composer', () {
    Widget composer(
      TextEditingController text, {
      ChatReplyPreview? reply,
      bool still = false,
    }) => app(
      ConversationComposer(
        controller: text,
        replyingTo: reply,
        pendingOfflineCount: 0,
        isRecording: false,
        onSendText: () {},
        onCancelReply: () {},
        onRetryAll: () {},
        onStartVoiceRecording: () async {},
      ),
      still: still,
    );
    final mic = find.byIcon(Icons.mic_rounded);
    final send = find.byIcon(Icons.send_rounded);

    testWidgets('the mic turns into the send arrow, and works at once', (
      tester,
    ) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(composer(text));
      expect(scaleAround(tester, mic), 1);
      text.text = 'a';
      await tester.pump();
      expect((mic.evaluate().length, send.evaluate().length), (0, 1));
      expect(find.byTooltip('Send message'), findsOneWidget);
      expect(scaleAround(tester, send), closeTo(.6, .01));
      await tester.pump(const Duration(milliseconds: 70));
      expect(scaleAround(tester, send), inExclusiveRange(.6, 1));
      await tester.pump(const Duration(milliseconds: 80));
      expect(scaleAround(tester, send), 1);
      // More letters: nothing moves again.
      text.text = 'ab';
      await tester.pump();
      expect(scaleAround(tester, send), 1);
      text.text = '';
      await tester.pump();
      expect(scaleAround(tester, mic), closeTo(.6, .01));
    });

    testWidgets('the reply bar opens and closes smoothly', (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      double height() =>
          tester.getSize(find.byType(ConversationComposer)).height;
      await tester.pumpWidget(composer(text));
      await tester.pumpAndSettle();
      final closed = height();
      await tester.pumpWidget(composer(text, reply: ChatReplyPreview.fromMessage(message())));
      await tester.pump(const Duration(milliseconds: 50));
      final opening = height();
      await tester.pumpAndSettle();
      final open = height();
      expect(opening, inExclusiveRange(closed, open));
      expect(open, greaterThan(closed + 40));
      await tester.pumpWidget(composer(text));
      await tester.pump(const Duration(milliseconds: 50));
      expect(height(), inExclusiveRange(closed, open));
      await tester.pumpAndSettle();
      expect(height(), closed);
    });

    testWidgets('with animations off everything is there at once', (
      tester,
    ) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(composer(text, still: true));
      final closed = tester.getSize(find.byType(ConversationComposer)).height;
      text.text = 'a';
      await tester.pumpWidget(composer(text, reply: ChatReplyPreview.fromMessage(message()), still: true));
      final open = tester.getSize(find.byType(ConversationComposer)).height;
      expect(open, greaterThan(closed + 40));
      expect(scaleAround(tester, send), 1);
      expect((mic.evaluate().length, send.evaluate().length), (0, 1));
      expect(tester.getSize(find.byType(ConversationComposer)).height, open);
      expect(tester.takeException(), isNull);
    });
  });
}
