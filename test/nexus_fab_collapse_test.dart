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
  bool extended = true;
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            final next = nexusFabExtendedAfter(n);
            if (next != null && next != extended) {
              setState(() => extended = next);
            }
            return false;
          },
          child: ListView.builder(
            itemCount: 60,
            itemBuilder: (_, i) => SizedBox(height: 72, child: Text('row $i')),
          ),
        ),
        floatingActionButton: NexusFab(
          icon: Icons.edit_outlined,
          label: 'New chat',
          onPressed: () {},
          extended: extended,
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
}
