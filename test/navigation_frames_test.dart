import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/nexus_backdrop.dart';
import 'package:nexus/widgets/nexus_ui/nexus_controls.dart';
import 'package:nexus/widgets/nexus_ui/nexus_motion.dart';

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
  testWidgets('the bottom-bar shine only animates while the light travels',
      (tester) async {
    // 12 s cycle, light travels for 22% of it (the bar's settings).
    final frames = await framesRequested(
      tester,
      const SizedBox(
        width: 300,
        height: 70,
        child: SheenSweep(force: true, delay: Duration(milliseconds: 1500)),
      ),
      settle: Duration.zero,
      span: const Duration(seconds: 13, milliseconds: 500),
    );
    // One sweep of 2.64 s at 60 Hz is ~158 frames; the old loop asked for
    // all ~810 frames of the window.
    expect(frames, inInclusiveRange(140, 180), reason: '$frames frames');
  });

  testWidgets('the shine still crosses the bar at the same moments',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 70,
          child: SheenSweep(force: true, delay: Duration(milliseconds: 1500)),
        ),
      ),
    ));
    bool lit() => find
        .descendant(
          of: find.byType(SheenSweep),
          matching: find.byType(DecoratedBox),
        )
        .evaluate()
        .isNotEmpty;

    // Advance like a device would: a frame every ~16 ms.
    Future<void> advance(Duration d) async {
      const frame = Duration(microseconds: 16667);
      for (var t = Duration.zero; t < d; t += frame) {
        await tester.pump(frame);
      }
    }

    await advance(const Duration(milliseconds: 1400));
    expect(lit(), isFalse, reason: 'before the first delay');
    await advance(const Duration(milliseconds: 700)); // 2.1 s
    expect(lit(), isTrue, reason: 'first sweep (1.5 s – 4.14 s)');
    await advance(const Duration(seconds: 3)); // 5.1 s
    expect(lit(), isFalse, reason: 'pause');
    await advance(const Duration(seconds: 9)); // 14.1 s
    expect(lit(), isTrue,
        reason: 'next sweep, one 12 s cycle later (13.5 s – 16.14 s)');
  });

  testWidgets('a hidden tab (TickerMode off) asks for no frames: backdrop '
      'and button glow both pause', (tester) async {
    final hidden = await framesRequested(
      tester,
      TickerMode(
        enabled: false,
        child: NexusBackdrop(
          child: Center(child: NexusButton(label: 'Add', onPressed: () {})),
        ),
      ),
      span: const Duration(seconds: 2),
    );
    final shown = await framesRequested(
      tester,
      NexusBackdrop(
        child: Center(child: NexusButton(label: 'Add', onPressed: () {})),
      ),
      span: const Duration(seconds: 2),
    );
    expect(hidden, 0);
    expect(shown, greaterThan(100), reason: 'visible glow still animates');
  });
}
