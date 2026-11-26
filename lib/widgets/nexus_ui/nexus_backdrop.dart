import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_palette.dart';
import 'nexus_theme_controller.dart';

/// Page shell of the redesign: animated colour blobs on the ground colour,
/// the light/dark palette (updated atomically) and the status-bar style.
class NexusBackdrop extends StatelessWidget {
  const NexusBackdrop({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) {
        final palette = isDark ? NexusPalette.night : NexusPalette.light;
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
  }
}

/// Provides the current light/dark palette without painting a
/// background — for chrome such as the bottom navigation bar.
class NexusThemeScope extends StatelessWidget {
  const NexusThemeScope({super.key, required this.builder});

  final Widget Function(BuildContext context, NexusPalette palette) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) {
        final palette = isDark ? NexusPalette.night : NexusPalette.light;
        return NexusScope(
          palette: palette,
          child: Builder(builder: (context) => builder(context, palette)),
        );
      },
    );
  }
}

/// Four large blurred circles drifting on slow loops (12–18 s in the design).
/// The soft colour blobs behind every screen, drawn once.
///
/// They used to drift (40 s cycle, updated 10 times a second). With
/// Impeller every update re-rendered the full-screen 34 px blur and every
/// layer above it, keeping the GPU ~12% busy on every screen, even idle;
/// the drift itself (about 3 px a second under the blur) was barely
/// visible. Now the backdrop only repaints when its colours change.
class _AmbientBlobs extends StatelessWidget {
  const _AmbientBlobs({required this.colors});

  final List<Color> colors;

  static const Animation<double> _still = AlwaysStoppedAnimation<double>(0);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 34, sigmaY: 34),
          child: CustomPaint(
            painter: _BlobPainter(_still, colors),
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
  bool shouldRepaint(_BlobPainter oldDelegate) => oldDelegate.colors != colors;
}
