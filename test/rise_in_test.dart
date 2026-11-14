import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_glass.dart';

void main() {
  testWidgets('a previously shown row skips its entrance when remounted',
      (tester) async {
    final seen = <String>{};

    Widget row(String id) => MaterialApp(
          home: RiseIn(
            key: ValueKey(id),
            shouldAnimate: () => seen.add(id),
            child: Text(id),
          ),
        );

    Finder opacityOf(String id) => find.ancestor(
          of: find.text(id),
          matching: find.byType(Opacity),
        );

    await tester.pumpWidget(row('first'));
    expect(tester.widget<Opacity>(opacityOf('first')).opacity, 0);
    await tester.pumpAndSettle();

    await tester.pumpWidget(row('second'));
    expect(tester.widget<Opacity>(opacityOf('second')).opacity, 0);
    await tester.pumpAndSettle();

    await tester.pumpWidget(row('first'));
    expect(find.text('first'), findsOneWidget);
    expect(opacityOf('first'), findsNothing);
  });
}
