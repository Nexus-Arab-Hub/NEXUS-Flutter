import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// A long list under a NexusFab wired like the Chats and Workspaces tabs.
class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final fab = NexusFabScroll();

  @override
  void dispose() {
    fab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: NotificationListener<ScrollNotification>(
          onNotification: fab.onScroll,
          child: ListView.builder(
            itemCount: 60,
            itemBuilder: (_, i) => SizedBox(height: 72, child: Text('row $i')),
          ),
        ),
        floatingActionButton: ValueListenableBuilder<bool>(
          valueListenable: fab,
          builder: (context, extended, _) => NexusFab(
            icon: Icons.edit_outlined,
            label: 'New chat',
            onPressed: () {},
            extended: extended,
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('the FAB drops its label while scrolling down and gets it back '
      'when scrolling up', (tester) async {
    await tester.pumpWidget(const _Harness());
    expect(find.text('New chat'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsNothing);
    // Still the round icon button, the same height.
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsOneWidget);
  });

  testWidgets('a list too short to scroll keeps the label', (tester) async {
    await tester.pumpWidget(const _Harness());
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsOneWidget);
  });

  testWidgets('a finger slipping back as it lifts does not widen it', (
    tester,
  ) async {
    await tester.pumpWidget(const _Harness());
    final finger = await tester.startGesture(const Offset(200, 500));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await finger.moveBy(const Offset(0, 2));
    await tester.pump(const Duration(milliseconds: 8));
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsNothing);
  });

  testWidgets('small at the very end, wide again at the top', (tester) async {
    await tester.pumpWidget(const _Harness());
    for (var i = 0; i < 6; i++) {
      await tester.fling(find.byType(ListView), const Offset(0, -300), 5000);
      await tester.pumpAndSettle();
    }
    expect(find.text('row 59'), findsOneWidget);
    expect(find.text('New chat'), findsNothing);
    tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsOneWidget);
  });
}
