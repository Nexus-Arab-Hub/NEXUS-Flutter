import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_palette.dart';
import 'nexus_theme_controller.dart';

/// Page shell of the redesign: animated colour blobs on the ground colour,
/// the light/dark palette (cross-faded on switch) and the status-bar style.
class NexusBackdrop extends StatelessWidget {
  const NexusBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) {
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: isDark ? 1 : 0),
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeInOutCubic,
          builder: (context, t, _) {
            final palette =
                NexusPalette.lerp(NexusPalette.light, NexusPalette.night, t);
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: palette.isDark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              child: NexusScope(
                palette: palette,
                child: ColoredBox(
                  color: palette.ground,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(child: _AmbientBlobs(colors: palette.blobs)),
                      child,
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Provides the current (animated) light/dark palette without painting a
/// background — for chrome such as the bottom navigation bar.
class NexusThemeScope extends StatelessWidget {
  const NexusThemeScope({super.key, required this.builder});

  final Widget Function(BuildContext context, NexusPalette palette) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: isDark ? 1 : 0),
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
        builder: (context, t, _) {
          final palette =
              NexusPalette.lerp(NexusPalette.light, NexusPalette.night, t);
          return NexusScope(
            palette: palette,
            child: Builder(builder: (context) => builder(context, palette)),
          );
        },
      ),
    );
  }
}

/// Four large blurred circles drifting on slow loops (12–18 s in the design).
class _AmbientBlobs extends StatefulWidget {
  const _AmbientBlobs({required this.colors});

  final List<Color> colors;

  @override
  State<_AmbientBlobs> createState() => _AmbientBlobsState();
}

class _AmbientBlobsState extends State<_AmbientBlobs>
    with WidgetsBindingObserver {
  /// One drift cycle, as before.
  static const Duration _cycle = Duration(seconds: 40);

  /// The blobs move about 3 px a second under a 34 px blur, so ten
  /// updates a second look the same as one per frame, while the app no
  /// longer has to draw 60-120 frames a second just for the background.
  static const Duration _step = Duration(milliseconds: 100);

  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;
  bool _appVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _appVisible = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Off for routes covered by another one, like a ticker would be.
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appVisible = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final run = !_reduceMotion && _tickerEnabled && _appVisible;
    if (run && _timer == null) {
      _clock.start();
      _timer = Timer.periodic(_step, (_) {
        final cycleUs = _cycle.inMicroseconds;
        _phase.value = (_clock.elapsedMicroseconds % cycleUs) / cycleUs;
      });
    } else if (!run && _timer != null) {
      _timer!.cancel();
      _timer = null;
      _clock.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 34, sigmaY: 34),
          child: CustomPaint(
            painter: _BlobPainter(_phase, widget.colors),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.animation, this.colors) : super(repaint: animation);

  final ValueListenable<double> animation;
  final List<Color> colors;

  // Centre (on a 390 x 844 canvas), radius, drift direction, phase.
  static const List<List<double>> _blobs = [
    [330, 80, 140, 34, -26, 0.00],
    [20, 370, 110, -40, 30, 0.35],
    [330, 664, 120, 34, -26, 0.60],
    [210, 514, 70, -40, 30, 0.15],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 390;
    final sy = size.height / 844;
    final s = math.min(sx, sy * 1.2);
    for (var i = 0; i < _blobs.length && i < colors.length; i++) {
      final b = _blobs[i];
      final a = (animation.value + b[5]) * 2 * math.pi;
      // Very slow, small drift so the background feels alive but calm.
      final dx = math.sin(a) * b[3] * 0.45 * s;
      final dy = math.sin(a * 2 + i) * b[4] * 0.4 * s;
      final grow = 1 + 0.03 * math.sin(a + i * .8);
      canvas.drawCircle(
        Offset(b[0] * sx + dx, b[1] * sy + dy),
        b[2] * s * grow,
        Paint()..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter oldDelegate) =>
      oldDelegate.colors != colors;
}
