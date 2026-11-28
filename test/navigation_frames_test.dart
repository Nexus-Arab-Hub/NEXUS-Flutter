import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_backdrop.dart';
import 'package:nexus/widgets/nexus_ui/nexus_controls.dart';
import 'package:nexus/screens/main_layout.dart';

/// Frames [child] asks for over [span] of idle time (time passes without
/// drawing; a frame is counted, then drawn, only when one was requested).
Future<int> framesRequested(
  WidgetTester tester,
  Widget child, {
  required Duration span,
  Duration settle = const Duration(seconds: 2),
}) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pump(settle);
  const tick = Duration(microseconds: 16667);
  var frames = 0;
  for (var t = Duration.zero; t < span; t += tick) {
    await tester.binding.delayed(tick);
    if (tester.binding.hasScheduledFrame) {
      frames++;
      await tester.pump();
    }
  }
  return frames;
}

void main() {
  testWidgets('idle bottom navigation requests no animation frames', (
    tester,
  ) async {
    final frames = await framesRequested(
      tester,
      ChatTabBar(page: 0, selectedIndex: 0, onTap: (_) {}),
      span: const Duration(seconds: 14),
    );
    expect(frames, 0);
  });

  testWidgets('a hidden tab (TickerMode off) asks for no frames: backdrop '
      'and button glow both pause', (tester) async {
    final hidden = await framesRequested(
      tester,
      TickerMode(
        enabled: false,
        child: NexusBackdrop(
          child: Center(
            child: NexusButton(label: 'Add', onPressed: () {}),
          ),
        ),
      ),
      span: const Duration(seconds: 2),
    );
    final shown = await framesRequested(
      tester,
      NexusBackdrop(
        child: Center(
          child: NexusButton(label: 'Add', onPressed: () {}),
        ),
      ),
      span: const Duration(seconds: 2),
      // After the button's one sheen sweep (1.5 s delay + ~1.5 s).
      settle: const Duration(seconds: 4),
    );
    expect(hidden, 0);
    // C2: a visible primary button is idle too; its glow no longer loops.
    expect(shown, 0, reason: 'the button glow used to animate forever');
  });
}
