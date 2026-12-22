import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, TextDirection direction) =>
      tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(12),
                child: NexusCommentBubble(
                  initials: 'AL',
                  tone: NexusTone.neutral,
                  name: 'Aline',
                  time: 'Just now',
                  text: 'can we have meeting for more details',
                  mine: true,
                  child: SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );

  for (final direction in TextDirection.values) {
    testWidgets('time sits on the name line, across from it ($direction)', (
      tester,
    ) async {
      await pump(tester, direction);
      final name = tester.getRect(find.text('Aline'));
      final time = tester.getRect(find.byKey(const ValueKey('comment-time')));
      final body = tester.getRect(
        find.text('can we have meeting for more details'),
      );

      expect(time.center.dy, closeTo(name.center.dy, 2));
      expect(time.bottom, lessThan(body.top));
      // In the bubble's end corner: 14 px padding from its edge.
      final card = tester.getRect(find.byType(AnimatedContainer));
      if (direction == TextDirection.ltr) {
        expect(time.left, greaterThan(name.right));
        expect(time.right, closeTo(card.right - 15, 1.5));
      } else {
        expect(time.right, lessThan(name.left));
        expect(time.left, closeTo(card.left + 15, 1.5));
      }
    });
  }

  group('own comment actions', () {
    Future<List<String>> pumpMine(WidgetTester tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: NexusCommentBubble(
                initials: 'AL',
                tone: NexusTone.neutral,
                name: 'Aline',
                time: 'Just now',
                text: 'OK',
                mine: true,
                onEdit: () => calls.add('edit'),
                onDelete: () => calls.add('delete'),
                child: const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      return calls;
    }

    testWidgets('hidden behind ⋮, next to the time', (tester) async {
      await pumpMine(tester);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Delete'), findsNothing);

      final menu = find.byKey(const ValueKey('comment-menu'));
      final time = tester.getRect(find.byKey(const ValueKey('comment-time')));
      final icon = tester.getRect(
        find.descendant(of: menu, matching: find.byType(Icon)),
      );
      expect(icon.center.dy, closeTo(time.center.dy, 3));
      expect(icon.left, greaterThan(time.right));
      // Android's minimum touch target.
      final button = tester.getSize(
        find.descendant(of: menu, matching: find.byType(IconButton)),
      );
      expect(button.width, greaterThanOrEqualTo(48));
      expect(button.height, greaterThanOrEqualTo(48));
    });

    testWidgets('⋮ > Delete calls onDelete', (tester) async {
      final calls = await pumpMine(tester);
      await tester.tap(find.byKey(const ValueKey('comment-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(calls, ['delete']);
    });

    testWidgets('long press opens a sheet; Edit calls onEdit', (tester) async {
      final calls = await pumpMine(tester);
      await tester.longPress(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(calls, ['edit']);
    });

    testWidgets("someone else's comment has no menu", (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NexusCommentBubble(
              initials: 'AB',
              tone: NexusTone.neutral,
              name: 'Ahmed',
              time: 'Yesterday',
              text: 'Hi',
              child: SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('comment-menu')), findsNothing);
      await tester.longPress(find.text('Hi'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNothing);
    });
  });
}
