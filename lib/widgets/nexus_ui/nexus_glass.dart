import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';

import 'nexus_motion.dart';
import 'nexus_palette.dart';
import '../../l10n/l10n.dart';

/// Saturation boost applied to whatever is behind the glass, like the
/// `saturate(190%)` in the design's backdrop filter.
ColorFilter _saturate(double s) {
  final r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
  return ColorFilter.matrix(<double>[
    r + s, g, b, 0, 0, //
    r, g + s, b, 0, 0, //
    r, g, b + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);
}

/// Liquid-glass surface: blurred and saturated backdrop, a 150° translucent
/// white gradient, hairline border, a bright rim light along the top edge,
/// a soft inner glow at the bottom and an outer drop shadow.
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 28,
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
  Widget _backdrop({required ui.ImageFilter filter, required Widget child}) {
    if (!widget.backdropEnabled) return child;
    return widget.groupedBackdrop
        ? BackdropFilter.grouped(filter: filter, child: child)
        : BackdropFilter(filter: filter, child: child);
  }

  Offset? _light;
  bool _lit = false;

  /// Where the current touch went down; null once it turned into a drag.
  Offset? _downAt;

  void _down(Offset local) {
    if (!widget.interactive || !mounted) return;
    _downAt = local;
    setState(() {
      _light = local;
      _lit = true;
    });
  }

  void _move(Offset local) {
    // A scrolled-away row can still get the finger's events.
    if (!widget.interactive || !mounted) return;
    final downAt = _downAt;
    if (downAt == null) return;
    // Past the touch slop it's a scroll, not a press: the light goes out
    // and stops following (it rebuilt this card on every move event).
    if ((local - downAt).distance > kTouchSlop) {
      _downAt = null;
      _leave();
      return;
    }
    setState(() => _light = local);
  }

  void _leave() {
    _downAt = null;
    if (!widget.interactive || !_lit || !mounted) return;
    setState(() => _lit = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final radius = widget.radius;
    final shape = BorderRadius.circular(radius);
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: widget.shadow
            ? [
                BoxShadow(
                  color: p.shadow.withValues(alpha: p.isDark ? .18 : .06),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                  blurStyle: BlurStyle.outer,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: _backdrop(
          filter: ui.ImageFilter.compose(
            outer: _saturate(1.8),
            inner: ui.ImageFilter.blur(
              sigmaX: widget.blurSigma,
              sigmaY: widget.blurSigma,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(color: widget.borderColor ?? p.glassBorder),
              gradient: LinearGradient(
                begin: const Alignment(-0.6, -1),
                end: const Alignment(0.6, 1),
                colors: [p.glassTop, p.glassMid, p.glassBottom],
                stops: const [0, .46, 1],
              ),
            ),
            child: Stack(
              children: [
                if (widget.tint != null)
                  Positioned.fill(child: ColoredBox(color: widget.tint!)),
                // bottom inner glow
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 26,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [p.innerGlow, p.innerGlow.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
                // top rim light
                Positioned(
                  left: math.min(radius * .5, 28),
                  right: math.min(radius * .5, 28),
                  top: 0,
                  height: 1.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          p.rim.withValues(alpha: 0),
                          p.rim,
                          p.rim,
                          p.rim.withValues(alpha: 0),
                        ],
                        stops: const [0, .2, .8, 1],
                      ),
                    ),
                  ),
                ),
                if (widget.sheen)
                  Positioned.fill(
                    child: SheenSweep(
                      force: widget.sheenForce,
                      delay: widget.sheenDelay,
                      opacity: p.isDark ? .09 : .38,
                    ),
                  ),
                if (widget.interactive && _light != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        duration: Duration(milliseconds: _lit ? 120 : 600),
                        opacity: _lit ? 1 : 0,
                        child: CustomPaint(
                          painter: _SpotlightPainter(
                            _light!,
                            p.isDark
                                ? const Color(0x33F08AA0)
                                : const Color(0x8CFFFFFF),
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(padding: widget.padding, child: widget.child),
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.interactive) {
      surface = MouseRegion(
        onHover: (e) => _move(e.localPosition),
        onExit: (_) => _leave(),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _down(e.localPosition),
          onPointerMove: (e) => _move(e.localPosition),
          onPointerUp: (_) => _leave(),
          onPointerCancel: (_) => _leave(),
          child: surface,
        ),
      );
    }
    return surface;
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter(this.center, this.color);

  final Offset center;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 140.0;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.center != center || old.color != color;
}

/// Fade + rise + slight scale entrance, staggered with [delay]
/// (the design's `.rise .d1–.d5` classes).
class RiseIn extends StatefulWidget {
  const RiseIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offsetY = 18,
    this.duration = const Duration(milliseconds: 360),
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
  late final CurvedAnimation _t =
      CurvedAnimation(parent: _c, curve: const Cubic(.2, .8, .2, 1));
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
      if (widget.delay == Duration.zero) {
        _c.forward();
      } else {
        _delay = Timer(widget.delay, () {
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
            offset: Offset(0, math.min(widget.offsetY, 8) * (1 - v)),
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

  void _set(bool v) {
    if ((v && !widget.enabled) || _down == v || !mounted) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      // Gentle press: never shrinks more than 2%, whatever a caller asks.
      child: AnimatedScale(
        scale: _down && widget.enabled ? math.max(widget.pressedScale, .98) : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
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

/// Static placeholders avoid scheduling frames while waiting for data.
class NexusListSkeleton extends StatelessWidget {
  const NexusListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      label: context.l10n.loading2,
      child: Column(children: List.generate(5, (_) => Container(
        height: 76,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: p.glassMid,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.glassBorder),
        ),
      ))),
    );
  }
}
