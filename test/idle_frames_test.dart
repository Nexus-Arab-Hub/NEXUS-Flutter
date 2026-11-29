import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/classroom_theme.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// Frames [child] asks for over [span] after [settle] (time passes without
/// drawing; a frame is counted, then drawn, only when one was requested).
///
/// With Impeller every frame re-renders the whole screen, blurs included,
/// so anything that animates forever keeps the GPU busy while the user does
/// nothing. A trace of idle Home showed 60 frames a second (GPU ~94% busy)
/// from such loops.
Future<int> framesRequested(
  WidgetTester tester,
  Widget child, {
  Duration span = const Duration(seconds: 5),
  Duration settle = const Duration(seconds: 4),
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
  tearDown(() => NexusThemeController.instance.value = false);

  testWidgets('workspace art (Home, Workspaces) is drawn once: no frames',
      (tester) async {
    final frames = await framesRequested(
      tester,
      const Center(
        child: SizedBox(
          width: 300,
          height: 160,
          child: ClassroomArt(
            theme: ClassroomTheme(
              colors: [Color(0xFF8FB4FF), Color(0xFF5B8DEF), Color(0xFF2B4C9B)],
              pattern: 3,
              icon: Icons.school_rounded,
            ),
            shine: false,
          ),
        ),
      ),
    );
    expect(frames, 0, reason: 'the doodle used to drift at 60 fps forever');
  });

  testWidgets('the app background asks for no frames while idle',
      (tester) async {
    final frames = await framesRequested(
      tester,
      const NexusBackdrop(child: SizedBox.expand()),
    );
    expect(frames, 0, reason: 'the blobs used to update 10 times a second');
  });

  testWidgets('an avatar ring rests still (no decorative spin)',
      (tester) async {
    // Eye comfort: the ring no longer turns when it appears.
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(child: NexusAvatarRing(size: 60, child: SizedBox())),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.binding.hasScheduledFrame, isFalse,
        reason: 'decorative motion is off');

    final later = await framesRequested(
      tester,
      const Center(child: NexusAvatarRing(size: 60, child: SizedBox())),
      settle: const Duration(seconds: 4),
    );
    expect(later, 0, reason: 'it used to spin forever');
  });

  testWidgets('a list-row ring never animates', (tester) async {
    final frames = await framesRequested(
      tester,
      const Center(
        child: NexusAvatarRing(size: 52, spin: false, child: SizedBox()),
      ),
      settle: Duration.zero,
    );
    expect(frames, 0);
  });

  testWidgets('a primary button rests after its one sheen sweep (C2)',
      (tester) async {
    // Its 2.8 s "breathing" glow used to loop forever: measured on the
    // emulator, Tasks / Profile / Edit Profile drew 42-46 frames a second
    // with nothing happening.
    final frames = await framesRequested(
      tester,
      Center(child: NexusButton(label: 'Save', onPressed: () {})),
      settle: const Duration(seconds: 4),
    );
    expect(frames, 0);
  });

  testWidgets('a forced sheen sweeps once after its delay, then stops',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 100,
          child: SheenSweep(
            force: true,
            duration: Duration(milliseconds: 9000),
            delay: Duration(milliseconds: 600),
          ),
        ),
      ),
    ));
    // The one sweep: 22% of 9 s, after a 0.6 s delay.
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'sweeping');
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // A full cycle later nothing is scheduled again.
    await tester.pump(const Duration(seconds: 10));
    var frames = 0;
    for (var i = 0; i < 300; i++) {
      await tester.binding.delayed(const Duration(microseconds: 16667));
      if (tester.binding.hasScheduledFrame) {
        frames++;
        await tester.pump();
      }
    }
    expect(frames, 0, reason: 'it used to sweep every 9 s forever');
  });
}
