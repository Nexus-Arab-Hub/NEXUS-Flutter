import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  testWidgets('icon tiles have no white line along their top edge', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: NexusScope(
        palette: NexusPalette.night,
        child: const Center(
          child: NexusIconTile(
            icon: Icons.contrast_rounded,
            background: Color(0xFF3A1E26),
            foreground: Color(0xFFF7B6C4),
          ),
        ),
      ),
    ));
    final tile = find.byType(NexusIconTile);
    expect(
      find.descendant(of: tile, matching: find.byType(ColoredBox)),
      findsNothing,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(Positioned)),
      findsNothing,
    );
    expect(find.byIcon(Icons.contrast_rounded), findsOneWidget);
  });
}
