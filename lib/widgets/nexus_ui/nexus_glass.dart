import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'nexus_palette.dart';
import '../../l10n/l10n.dart';

/// The app's card: a solid surface with a 1 px hairline border. (Formerly
/// a blurred "liquid glass"; the name and parameters are kept so every
/// caller works unchanged. Glass-only parameters are now ignored.)
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 16,
    this.padding = const EdgeInsets.all(20),
    this.blurSigma = 14,
    this.tint,
    this.borderColor,
    this.shadow = true,
    this.sheen = false,
    this.sheenDelay = Duration.zero,
    this.sheenForce = false,
    this.interactive = false,
    this.groupedBackdrop = false,
    this.backdropEnabled = true,
  });

  /// Share the blur pass with sibling surfaces under the nearest
  /// [BackdropGroup] (e.g. the rows of a list), instead of blurring the
  /// background separately for each one. Same look; without a group
  /// above, it is an ordinary backdrop blur.
  final bool groupedBackdrop;
  final bool backdropEnabled;

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blurSigma;

  /// Optional colour laid over the white glass (e.g. the danger banner).
  final Color? tint;
  final Color? borderColor;
  final bool shadow;

  /// A band of light glides across the glass every few seconds.
  final bool sheen;
  final Duration sheenDelay;

  /// Keep the shine even though shines are reserved for the bottom bar.
  final bool sheenForce;

  /// A soft spotlight follows the finger / mouse over the glass.
  final bool interactive;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  /// Containers are rounder than their controls, but never pill-shaped:
  /// the old 22–28 px radii are capped at the card radius.
  static const double cardRadius = 16;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final radius = widget.radius >= 40
        ? widget.radius
        : math.min(widget.radius, cardRadius);
    final shape = BorderRadius.circular(radius);
    // Solid surface + 1 px hairline (docs/ux-redesign, V1): no backdrop
    // blur, gradient, rim light, sheen or touch spotlight. Same API, so
    // every screen picks the new look up at once, and the GPU no longer
    // blurs the background behind every card.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        color: p.glassTop,
        border: Border.all(color: widget.borderColor ?? p.glassBorder),
        boxShadow: widget.shadow && !p.isDark
            ? const [
                BoxShadow(
                  color: Color(0x0A14161B),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Stack(
          children: [
            if (widget.tint != null)
              Positioned.fill(child: ColoredBox(color: widget.tint!)),
            Padding(padding: widget.padding, child: widget.child),
          ],
        ),
      ),
    );
  }
}

class RiseIn extends StatefulWidget {
  const RiseIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offsetY = 18,
    this.duration = const Duration(milliseconds: 220),
    this.shouldAnimate,
  });

  final Widget child;
  final Duration delay;
  final double offsetY;
  final Duration duration;

  /// Called once when this instance mounts. Returning false skips the entrance.
  final bool Function()? shouldAnimate;

  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _t = CurvedAnimation(
    parent: _c,
    curve: const Cubic(.2, .8, .2, 1),
  );
  bool _started = false;
  bool _animate = true;
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _animate = (widget.shouldAnimate?.call() ?? true) && !reduceMotion;
    if (_animate) {
      // One orchestrated entrance: a screen's sections fade in together
      // instead of a staggered cascade, so content is readable at once.
      // Only a small fraction of a per-section delay is kept.
      final delay = Duration(
        milliseconds: math.min(widget.delay.inMilliseconds ~/ 4, 60),
      );
      if (delay == Duration.zero) {
        _c.forward();
      } else {
        _delay = Timer(delay, () {
          if (mounted) _c.forward();
        });
      }
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    if (_animate) {
      _t.dispose();
      _c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_animate) return widget.child;
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final v = _t.value;
        // Calm entrance: a short fade with a small lift (at most 8px) and
        // no scaling, so content never seems to jump around.
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, math.min(widget.offsetY, 4) * (1 - v)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Subtle press feedback for tappable controls.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = .95,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  bool _hover = false;

  void _set(bool v) {
    if ((v && !widget.enabled) || _down == v || !mounted) return;
    setState(() => _down = v);
  }

  void _setHover(bool v) {
    if (_hover == v || !mounted) return;
    setState(() => _hover = v);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Mouse only: a 2 px lift says "this is clickable" on desktop.
    final lift = _hover && !_down && widget.enabled && !still ? -2.0 : 0.0;
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (e) {
        if (e.kind == PointerDeviceKind.mouse) _setHover(true);
      },
      onExit: (_) => _setHover(false),
      child: Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: lift),
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          builder: (context, dy, child) =>
              Transform.translate(offset: Offset(0, dy), child: child),
          // Gentle press: never shrinks more than 2%, whatever a caller asks.
          child: AnimatedScale(
            scale: _down && widget.enabled
                ? math.max(widget.pressedScale, .98)
                : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Horizontal shake used for validation errors (wrong / incomplete code).
class ShakeOnChange extends StatefulWidget {
  const ShakeOnChange({super.key, required this.trigger, required this.child});

  /// Change this value to play the shake once.
  final int trigger;
  final Widget child;

  @override
  State<ShakeOnChange> createState() => _ShakeOnChangeState();
}

class _ShakeOnChangeState extends State<ShakeOnChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didUpdateWidget(ShakeOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value;
        final dx = (1 - t) * 10 * _wave(t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }

  static double _wave(double t) {
    // 4 back-and-forth swings that die out.
    const swings = 4;
    final x = (t * swings * 2) % 2;
    return x < 1 ? (x * 2 - 1) : (3 - x * 2);
  }
}

/// Placeholder rows shaped like the content they stand in for (avatar, a
/// title line, a shorter detail line) in the list card style. Static: no
/// animation, so waiting for data schedules no frames.
class NexusListSkeleton extends StatelessWidget {
  const NexusListSkeleton({
    super.key,
    this.count = 5,
    this.rowHeight = 76,
    this.avatar = true,
  });

  final int count;
  final double rowHeight;
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final bone = p.isDark
        ? Colors.white.withValues(alpha: .07)
        : const Color(0xFF14161B).withValues(alpha: .06);
    Widget bar(double widthFactor, double h) => FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          color: bone,
          borderRadius: BorderRadius.circular(h / 2),
        ),
      ),
    );
    return Semantics(
      label: context.l10n.loading2,
      child: ExcludeSemantics(
        child: Column(
          children: List.generate(count, (i) {
            // Slightly different line lengths so it reads as a list.
            final w = const [.62, .48, .7, .54, .66][i % 5];
            return Container(
              height: rowHeight,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: p.glassMid,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.glassBorder),
              ),
              child: Row(
                children: [
                  if (avatar) ...[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: bone,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(w, 12),
                        const SizedBox(height: 10),
                        bar(w * .7, 10),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}
