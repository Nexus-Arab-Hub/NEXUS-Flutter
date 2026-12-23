import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/swipe_actions.dart';

/// Rows of the last page of three, as the chat list is the last tab.
void main() {
  late List<String> done;
  late ValueNotifier<String?> open;
  late PageController pages;

  Future<void> pump(WidgetTester tester, {bool rtl = false}) async {
    done = [];
    open = ValueNotifier(null);
    pages = PageController(initialPage: 2);
    addTearDown(open.dispose);
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            body: PageView(
              controller: pages,
              children: [
                const SizedBox(),
                const SizedBox(),
                ListView(
                  children: [
                    for (var i = 0; i < 20; i++)
                      SwipeActions(
                        key: ValueKey('row $i'),
                        id: '$i',
                        openId: open,
                        actions: [
                          for (final name in ['Unread', 'Pin'])
                            SwipeAction(
                              icon: Icons.push_pin_rounded,
                              label: '$name $i',
                              semanticLabel: '$name chat',
                              onTap: () => done.add('$name $i'),
                            ),
                        ],
                        child: ListTile(
                          title: Text('chat $i'),
                          onTap: () => done.add('open $i'),
                          onLongPress: () => done.add('menu $i'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> drag(WidgetTester tester, String text, double dx) async {
    await tester.timedDrag(
      find.text(text),
      Offset(dx, 0),
      const Duration(milliseconds: 600),
      warnIfMissed: false, // an open row takes the taps itself
    );
    await tester.pumpAndSettle();
  }

  for (final rtl in [false, true]) {
    final toStart = rtl ? 1.0 : -1.0;
    group(rtl ? 'Arabic' : 'English', () {
      testWidgets('toward the start: the buttons, and they work', (
        tester,
      ) async {
        await pump(tester, rtl: rtl);
        await drag(tester, 'chat 1', 130 * toStart);
        expect(open.value, '1');
        expect(pages.page, 2);
        await tester.tap(find.text('Pin 1'));
        await tester.pumpAndSettle();
        expect(done, ['Pin 1']);
        expect(find.text('Pin 1'), findsNothing); // closed again
        expect(open.value, isNull);
      });

      testWidgets('toward the end: still the previous tab', (tester) async {
        await pump(tester, rtl: rtl);
        await drag(tester, 'chat 1', -500 * toStart);
        expect(pages.page, 1);
        expect(open.value, isNull);
        expect(done, isEmpty);
      });

      testWidgets('an open row closes when swiped back, not the tab', (
        tester,
      ) async {
        await pump(tester, rtl: rtl);
        await drag(tester, 'chat 1', 130 * toStart);
        await drag(tester, 'chat 1', -200 * toStart);
        expect(find.text('Pin 1'), findsNothing);
        expect(pages.page, 2);
      });
    });
  }

  testWidgets('a short swipe springs back', (tester) async {
    await pump(tester);
    await drag(tester, 'chat 1', -45);
    expect(find.text('Pin 1'), findsNothing);
    expect(open.value, isNull);
    await tester.tap(find.text('chat 1'));
    await tester.longPress(find.text('chat 1'));
    expect(done, ['open 1', 'menu 1']);
  });

  testWidgets('one row at a time; a tap on the open one only closes it', (
    tester,
  ) async {
    await pump(tester);
    await drag(tester, 'chat 1', -130);
    await drag(tester, 'chat 3', -130);
    expect(find.text('Pin 1'), findsNothing);
    expect(find.text('Pin 3'), findsOneWidget);
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey('row 3'))) +
          const Offset(300, 20),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pin 3'), findsNothing);
    expect(done, isEmpty);
  });

  testWidgets('scrolling is untouched', (tester) async {
    await pump(tester);
    await tester.drag(find.text('chat 5'), const Offset(-12, -300));
    await tester.pumpAndSettle();
    expect(find.text('chat 0'), findsNothing);
    expect(open.value, isNull);
  });

  testWidgets('a screen reader is offered the same actions', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(find.text('chat 1'));
    final data = node.getSemanticsData();
    final ids = [
      ...?data.customSemanticsActionIds,
      ...?node.parent?.getSemanticsData().customSemanticsActionIds,
    ];
    expect(
      ids.map((id) => CustomSemanticsAction.getAction(id)?.label),
      containsAll(['Pin chat', 'Unread chat']),
    );
    handle.dispose();
  });
}
