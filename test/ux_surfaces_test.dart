import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  testWidgets('lightweight glass preserves content without backdrop filtering',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: NexusThemeScope(
      builder: (_, palette) => const GlassSurface(
        backdropEnabled: false,
        shadow: false,
        child: Text('Conversation'),
      ),
    )));
    expect(find.text('Conversation'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('initial placeholders have no spinner or recurring animation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: NexusThemeScope(
      builder: (_, palette) => const Scaffold(body: NexusListSkeleton()),
    )));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
