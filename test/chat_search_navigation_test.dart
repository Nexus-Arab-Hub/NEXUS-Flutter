import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/chat_search_navigation.dart';

void main() {
  group('search match navigation rules', () {
    test('a new search starts on the newest match', () {
      expect(initialSearchMatchIndex(5), 4);
      expect(initialSearchMatchIndex(1), 0);
      expect(initialSearchMatchIndex(0), 0);
    });

    test('up steps to older matches and stops at the oldest', () {
      expect(stepSearchMatchIndex(4, -1, 5), 3);
      expect(stepSearchMatchIndex(1, -1, 5), 0);
      expect(stepSearchMatchIndex(0, -1, 5), isNull, reason: 'no wrap');
    });

    test('down steps to newer matches and stops at the newest', () {
      expect(stepSearchMatchIndex(0, 1, 5), 1);
      expect(stepSearchMatchIndex(4, 1, 5), isNull, reason: 'no wrap');
    });

    test('no matches: nothing to step to', () {
      expect(stepSearchMatchIndex(0, 1, 0), isNull);
      expect(stepSearchMatchIndex(0, -1, 0), isNull);
    });

    test('arrows are enabled only when a match exists in that direction', () {
      expect(canStepToOlderMatch(4, 5), isTrue);
      expect(canStepToNewerMatch(4, 5), isFalse);
      expect(canStepToOlderMatch(0, 5), isFalse);
      expect(canStepToNewerMatch(0, 5), isTrue);
      expect(canStepToOlderMatch(0, 1), isFalse);
      expect(canStepToNewerMatch(0, 1), isFalse);
      expect(canStepToOlderMatch(0, 0), isFalse);
      expect(canStepToNewerMatch(0, 0), isFalse);
    });
  });

  group('revealListItem on a lazily built chat list', () {
    const itemCount = 300;
    // Uneven heights, like text / image / voice bubbles.
    double heightOf(int i) => 40 + (i * 37) % 160;

    late ScrollController controller;
    late Map<int, GlobalKey> keys;

    Future<void> pumpList(WidgetTester tester) async {
      controller = ScrollController();
      keys = {};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: controller,
            itemCount: itemCount,
            itemBuilder: (context, i) => SizedBox(
              key: keys.putIfAbsent(i, () => GlobalKey()),
              height: heightOf(i),
              child: Text('message $i'),
            ),
          ),
        ),
      ));
      // Like the chat: the user starts at the newest message.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
    }

    BuildContext? contextOf(int i) => keys[i]?.currentContext;

    bool isOnScreen(WidgetTester tester, int i) {
      final finder = find.text('message $i');
      if (finder.evaluate().isEmpty) return false;
      final rect = tester.getRect(find.byKey(keys[i]!));
      final screen = Offset.zero & tester.view.physicalSize /
          tester.view.devicePixelRatio;
      return rect.top >= screen.top - 0.5 && rect.bottom <= screen.bottom + 0.5;
    }

    Future<bool> reveal(WidgetTester tester, int index,
        {bool Function()? isCurrent}) async {
      final done = revealListItem(
        controller: controller,
        index: index,
        itemCount: itemCount,
        contextOf: contextOf,
        isCurrent: isCurrent,
      );
      // Let the jumps and the final scroll animation run.
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      return done;
    }

    testWidgets('reaches a far-away older message that was never built', (
      tester,
    ) async {
      await pumpList(tester);
      expect(contextOf(3), isNull, reason: 'off-screen, not built');

      expect(await reveal(tester, 3), isTrue);
      expect(isOnScreen(tester, 3), isTrue);
    });

    testWidgets('walks back down to a newer message', (tester) async {
      await pumpList(tester);
      await reveal(tester, 3);

      expect(await reveal(tester, 290), isTrue);
      expect(isOnScreen(tester, 290), isTrue);
    });

    testWidgets('steps through matches one by one, each scrolled into view', (
      tester,
    ) async {
      await pumpList(tester);
      const matches = [12, 87, 150, 233, 298];

      // Newest first, then "up" through older matches.
      for (final i in matches.reversed) {
        expect(await reveal(tester, i), isTrue, reason: 'match $i');
        expect(isOnScreen(tester, i), isTrue, reason: 'match $i on screen');
      }
    });

    testWidgets('a superseded request stops without scrolling', (
      tester,
    ) async {
      await pumpList(tester);
      final before = controller.offset;

      final revealed = await reveal(tester, 3, isCurrent: () => false);

      expect(revealed, isFalse);
      expect(controller.offset, before);
    });

    testWidgets('3000 messages: reaches both ends within the step budget', (
      tester,
    ) async {
      const longCount = 3000;
      final longController = ScrollController();
      final longKeys = <int, GlobalKey>{};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: longController,
            itemCount: longCount,
            itemBuilder: (context, i) => SizedBox(
              key: longKeys.putIfAbsent(i, () => GlobalKey()),
              height: heightOf(i),
              child: Text('long $i'),
            ),
          ),
        ),
      ));
      longController.jumpTo(longController.position.maxScrollExtent);
      await tester.pump();

      Future<bool> go(int index) async {
        final done = revealListItem(
          controller: longController,
          index: index,
          itemCount: longCount,
          contextOf: (i) => longKeys[i]?.currentContext,
        );
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        return done;
      }

      for (final target in [0, 2999, 1500]) {
        expect(await go(target), isTrue, reason: 'message $target');
        expect(find.text('long $target'), findsOneWidget);
        final rect = tester.getRect(find.byKey(longKeys[target]!));
        expect(rect.top >= -0.5 && rect.bottom <= 600.5, isTrue,
            reason: 'message $target on screen');
      }
    });

    testWidgets('an index outside the list is ignored', (tester) async {
      await pumpList(tester);
      expect(await reveal(tester, itemCount), isFalse);
      expect(await reveal(tester, -1), isFalse);
    });
  });
}
