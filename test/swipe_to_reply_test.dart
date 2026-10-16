import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/swipe_to_reply.dart';

ChatMessage message({
  String id = 'm1',
  bool isMe = false,
  int? seqId = 7,
  String text = 'hello',
  bool deleted = false,
}) =>
    ChatMessage(
      localId: id,
      clientLabel: 'c-$id',
      conversationId: 'c1',
      senderId: isMe ? 'me' : 'peer',
      senderName: isMe ? 'Me' : 'Peer',
      senderUsername: isMe ? 'me' : 'peer',
      senderAvatar: '',
      isMe: isMe,
      kind: deleted ? ChatMessageKind.deleted : ChatMessageKind.text,
      isDeleted: deleted,
      text: text,
      status: ChatMessageStatus.sent,
      seqId: seqId,
      createdAt: DateTime(2026, 10, 16, 9),
    );

Widget host(Widget child, {TextDirection direction = TextDirection.ltr}) =>
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: child),
      ),
    );

void main() {
  group('SwipeToReply', () {
    Future<void> pumpSwipe(
      WidgetTester tester, {
      required VoidCallback onReply,
      TextDirection direction = TextDirection.ltr,
      bool enabled = true,
    }) async {
      await tester.pumpWidget(host(
        SwipeToReply(
          enabled: enabled,
          onReply: onReply,
          child: const SizedBox(
            key: ValueKey('content'),
            width: 300,
            height: 60,
            child: Center(child: Text('bubble')),
          ),
        ),
        direction: direction,
      ));
    }

    double contentDx(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(const ValueKey('content'))).dx;

    testWidgets('swiping toward the end (LTR: right) past the threshold replies once',
        (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(40, 0)); // total 70 > 56
      await tester.pump();

      // Visual feedback while dragging: bubble slides, icon appears.
      expect(contentDx(tester), greaterThan(startDx));
      expect(find.byKey(const ValueKey('swipe-reply-icon')), findsOneWidget);
      expect(replies, 0, reason: 'replies on release, not mid-drag');

      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 1);
      expect(contentDx(tester), startDx, reason: 'springs back after reply');
      expect(find.byKey(const ValueKey('swipe-reply-icon')), findsNothing);
    });

    testWidgets('a short swipe does not reply and resets smoothly', (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(10, 0)); // 40 < 56
      await tester.pump();
      expect(contentDx(tester), greaterThan(startDx));

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(contentDx(tester), greaterThan(startDx),
          reason: 'still animating back');
      await tester.pumpAndSettle();

      expect(contentDx(tester), startDx);
      expect(replies, 0);
    });

    testWidgets('dragging past the threshold then back below it cancels the reply',
        (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(40, 0)); // 80 -> clamped past threshold
      await gesture.moveBy(const Offset(-60, 0)); // back under
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('a cancelled gesture resets without replying', (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(replies, 0);
      expect(contentDx(tester), startDx);
    });

    testWidgets('swiping the wrong way (LTR: left) does nothing', (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump();
      expect(contentDx(tester), startDx, reason: 'never slides the wrong way');
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('RTL: swiping left replies and the bubble slides left',
        (tester) async {
      var replies = 0;
      await pumpSwipe(
        tester,
        onReply: () => replies++,
        direction: TextDirection.rtl,
      );
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(contentDx(tester), lessThan(startDx));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 1);
    });

    testWidgets('RTL: swiping right does nothing', (tester) async {
      var replies = 0;
      await pumpSwipe(
        tester,
        onReply: () => replies++,
        direction: TextDirection.rtl,
      );

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(60, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('each swipe replies exactly once (no duplicate triggers)',
        (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++);

      for (var i = 1; i <= 2; i++) {
        final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
        await gesture.moveBy(const Offset(40, 0));
        await gesture.moveBy(const Offset(40, 0));
        await gesture.moveBy(const Offset(40, 0)); // keep going past the cap
        await gesture.up();
        await tester.pumpAndSettle();
        expect(replies, i);
      }
    });

    testWidgets('the slide is capped at maxOffset', (tester) async {
      await pumpSwipe(tester, onReply: () {});
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(300, 0));
      await tester.pump();

      expect(contentDx(tester) - startDx, lessThanOrEqualTo(76.0));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('disabled: no slide and no reply', (tester) async {
      var replies = 0;
      await pumpSwipe(tester, onReply: () => replies++, enabled: false);
      final startDx = contentDx(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.text('bubble')));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(contentDx(tester), startDx);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('a vertical scroll in a list never replies and still scrolls',
        (tester) async {
      var replies = 0;
      await tester.pumpWidget(host(
        ListView.builder(
          itemCount: 30,
          itemBuilder: (context, index) => SwipeToReply(
            onReply: () => replies++,
            child: SizedBox(height: 80, child: Center(child: Text('row $index'))),
          ),
        ),
      ));

      final gesture = await tester.startGesture(tester.getCenter(find.text('row 2')));
      // Mostly vertical with a little horizontal wobble, like a real thumb.
      await gesture.moveBy(const Offset(6, -40));
      await gesture.moveBy(const Offset(8, -60));
      await gesture.moveBy(const Offset(5, -80));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 0);
      expect(find.text('row 0'), findsNothing, reason: 'the list scrolled');
    });

    testWidgets('a horizontal drag that starts on a nested drag target (seek bar) wins',
        (tester) async {
      var replies = 0;
      var seekUpdates = 0;
      await tester.pumpWidget(host(
        SwipeToReply(
          onReply: () => replies++,
          child: SizedBox(
            width: 300,
            height: 60,
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (_) => seekUpdates++,
                child: const SizedBox(
                  key: ValueKey('seek'),
                  width: 200,
                  height: 40,
                ),
              ),
            ),
          ),
        ),
      ));

      final gesture = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('seek'))));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(60, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(seekUpdates, greaterThan(0));
      expect(replies, 0, reason: 'the seek bar owns drags that start on it');
    });

    testWidgets('taps and long presses on the child still work', (tester) async {
      var taps = 0;
      var longPresses = 0;
      await tester.pumpWidget(host(
        SwipeToReply(
          onReply: () {},
          child: GestureDetector(
            onTap: () => taps++,
            onLongPress: () => longPresses++,
            child: const SizedBox(width: 200, height: 60, child: Text('x')),
          ),
        ),
      ));

      await tester.tap(find.text('x'));
      await tester.longPress(find.text('x'));
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(longPresses, 1);
    });

    testWidgets('exposes a Reply accessibility action for non-swipe users',
        (tester) async {
      var replies = 0;
      final handle = tester.ensureSemantics();
      await pumpSwipe(tester, onReply: () => replies++);

      final data = tester.getSemantics(find.text('bubble')).getSemanticsData();
      expect(data.customSemanticsActionIds, isNotEmpty);
      handle.dispose();
    });
  });

  group('ConversationMessageBubble swipe-to-reply', () {
    Future<void> pumpBubble(
      WidgetTester tester,
      ChatMessage msg, {
      required ValueChanged<ChatMessage> onReply,
      bool isGroup = false,
      TextDirection direction = TextDirection.ltr,
      VoidCallback? onDoubleTap,
    }) async {
      await tester.pumpWidget(host(
        ConversationMessageBubble(
          message: msg,
          isHighlighted: false,
          searchQuery: '',
          onDoubleTap: onDoubleTap,
          onReply: () => onReply(msg),
          onRetry: () {},
          onDeleteMessage: (_) {},
          onDeleteForMe: (_) {},
          isGroup: isGroup,
        ),
        direction: direction,
      ));
    }

    /// A deliberate swipe: three steps, comfortably past slop + threshold.
    Future<void> swipeRight(WidgetTester tester, {double dx = 120}) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.textContaining('hello', findRichText: true)),
      );
      for (var i = 0; i < 3; i++) {
        await gesture.moveBy(Offset(dx / 3, 0));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('incoming message in a direct chat', (tester) async {
      ChatMessage? replied;
      await pumpBubble(tester, message(id: 'in1'), onReply: (m) => replied = m);
      await swipeRight(tester);
      expect(replied?.localId, 'in1');
    });

    testWidgets('outgoing message in a group chat', (tester) async {
      ChatMessage? replied;
      await pumpBubble(
        tester,
        message(id: 'out1', isMe: true),
        onReply: (m) => replied = m,
        isGroup: true,
      );
      await swipeRight(tester);
      expect(replied?.localId, 'out1');
    });

    testWidgets('RTL layout: leftward swipe replies', (tester) async {
      ChatMessage? replied;
      await pumpBubble(
        tester,
        message(id: 'rtl1', text: 'hello'),
        onReply: (m) => replied = m,
        direction: TextDirection.rtl,
      );
      await swipeRight(tester, dx: -120);
      expect(replied?.localId, 'rtl1');
    });

    testWidgets('a deleted-for-everyone placeholder cannot be replied to',
        (tester) async {
      var replies = 0;
      await pumpBubble(
        tester,
        message(id: 'del', deleted: true, text: 'hello'),
        onReply: (_) => replies++,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ConversationMessageBubble)),
      );
      await gesture.moveBy(const Offset(50, 0));
      await gesture.moveBy(const Offset(50, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 0);
    });

    testWidgets('double-tap no longer starts a reply', (tester) async {
      var replies = 0;
      await pumpBubble(tester, message(), onReply: (_) => replies++);
      await tester.tap(find.textContaining('hello', findRichText: true));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.textContaining('hello', findRichText: true));
      await tester.pumpAndSettle();
      expect(replies, 0);
    });

    testWidgets('long press still opens the message actions, without a reply entry',
        (tester) async {
      var replies = 0;
      await pumpBubble(tester, message(isMe: true), onReply: (_) => replies++);
      await tester.longPress(find.textContaining('hello', findRichText: true));
      await tester.pumpAndSettle();

      expect(find.text('Delete Message'), findsOneWidget);
      expect(find.text('Reply'), findsNothing);
      expect(replies, 0);
    });
  });
}
