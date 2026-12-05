import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'nexus_palette.dart';

/// Eye comfort: purely decorative motion (floating logos, spinning icons,
/// shimmering headlines, pulse rings, badge pings, light sweeps) rests
/// still. Functional motion (recording dot, loading skeleton, transitions)
/// is unaffected. Flip to true to bring the decorative loops back.
const bool kNexusDecorativeMotion = false;

bool _systemReduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Endless loop driver: rebuilds [builder] with t in 0..1 every [duration].
/// Stops (t stays at [restValue]) when the system asks for reduced motion.
class LoopAnimation extends StatefulWidget {
  const LoopAnimation({
    super.key,
    required this.duration,
    required this.builder,
    this.child,
    this.delay = Duration.zero,
    this.restValue = 0,
    this.active = true,
  });

  /// False: the loop is stopped at [restValue] (nothing to animate), so the
  /// widget stops asking for frames. The subtree is kept as it is.
  final bool active;

  final Duration duration;
  final Duration delay;
  final double restValue;
  final Widget? child;
  final Widget Function(BuildContext context, double t, Widget? child) builder;

  @override
  State<LoopAnimation> createState() => _LoopAnimationState();
}

class _LoopAnimationState extends State<LoopAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  bool _scheduled = false;
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LoopAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    if (!widget.active || _systemReduceMotion(context)) {
      _delay?.cancel();
      _scheduled = false;
      _c.stop();
      _c.value = widget.restValue;
    } else if (!_c.isAnimating && !_scheduled) {
      _scheduled = true;
      if (widget.delay == Duration.zero) {
        _scheduled = false;
        _c.repeat();
      } else {
        _delay = Timer(widget.delay, () {
          _scheduled = false;
          if (mounted && widget.active && !_systemReduceMotion(context)) {
            _c.repeat();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => widget.builder(context, _c.value, child),
    );
  }
}

/// Gentle up-and-down float (logo, hero tiles).
class Floating extends StatelessWidget {
  const Floating({
    super.key,
    required this.child,
    this.amplitude = 6,
    this.duration = const Duration(milliseconds: 3600),
    this.tilt = 0.03,
  });

  final Widget child;
  final double amplitude;
  final Duration duration;

  /// Small rotation (radians) that follows the float.
  final double tilt;

  @override
  Widget build(BuildContext context) {
    return LoopAnimation(
      duration: duration,
      active: kNexusDecorativeMotion,
      restValue: .25,
      child: child,
      builder: (context, t, child) {
        final s = math.sin(t * 2 * math.pi);
        return Transform.translate(
          offset: Offset(0, -amplitude * s),
          child: Transform.rotate(
            angle: tilt * math.cos(t * 2 * math.pi),
            child: child,
          ),
        );
      },
    );
  }
}

/// Expanding, fading rings behind a tile (radar / "alive" pulse).
class PulseRings extends StatelessWidget {
  const PulseRings({
    super.key,
    required this.child,
    required this.color,
    this.radius = 28,
    this.duration = const Duration(milliseconds: 2400),
    this.rings = 2,
  });

  final Widget child;
  final Color color;
  final double radius;
  final Duration duration;
  final int rings;

  @override
  Widget build(BuildContext context) {
    if (!kNexusDecorativeMotion) return child;
    return LoopAnimation(
      duration: duration,
      restValue: 1,
      builder: (context, t, child) {
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            for (var i = 0; i < rings; i++)
              Builder(
                builder: (context) {
                  final v = (t + i / rings) % 1;
                  return Positioned.fill(
                    child: IgnorePointer(
                      child: Transform.scale(
                        scale: 1 + v * .55,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            border: Border.all(
                              color: color.withValues(alpha: (1 - v) * .45),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            child!,
          ],
        );
      },
      child: child,
    );
  }
}

/// Periodic spin of an icon (e.g. the restore clock turns back every few
/// seconds), resting the rest of the time.
class PeriodicSpin extends StatelessWidget {
  const PeriodicSpin({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 2600),
    this.clockwise = false,
    this.spinPortion = .75,
    this.pop = .12,
  });

  final Widget child;
  final Duration duration;
  final bool clockwise;

  /// Part of each loop spent turning (the rest is a short pause).
  final double spinPortion;

  /// How much the icon grows mid-turn.
  final double pop;

  @override
  Widget build(BuildContext context) {
    return LoopAnimation(
      duration: duration,
      active: kNexusDecorativeMotion,
      child: child,
      builder: (context, t, child) {
        final p = (t / spinPortion).clamp(0.0, 1.0);
        final eased = Curves.easeInOutCubic.transform(p);
        final grow = 1 + pop * math.sin(p * math.pi);
        return Transform.rotate(
          angle: (clockwise ? 1 : -1) * eased * 2 * math.pi,
          child: Transform.scale(scale: grow, child: child),
        );
      },
    );
  }
}

/// Constant-speed rotation, no easing and no pauses (a steady "rewind").
class SteadySpin extends StatelessWidget {
  const SteadySpin({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 3000),
    this.clockwise = false,
  });

  final Widget child;

  /// Time for one full turn.
  final Duration duration;
  final bool clockwise;

  @override
  Widget build(BuildContext context) {
    return LoopAnimation(
      duration: duration,
      active: kNexusDecorativeMotion,
      child: child,
      builder: (context, t, child) => Transform.rotate(
        angle: (clockwise ? 1 : -1) * t * 2 * math.pi,
        child: child,
      ),
    );
  }
}

/// Light sweep that crosses its child every few seconds (the design's
/// `.sheen`). Put it on top of a surface inside the surface's clip.
class SheenSweep extends StatefulWidget {
  const SheenSweep({
    super.key,
    this.duration = const Duration(milliseconds: 12000),
    this.delay = Duration.zero,
    this.opacity = .35,
    this.sweepPortion = .22,
    this.force = false,
    this.repeat = false,
  });

  /// The moving shine is reserved for the bottom bar; everywhere else it is
  /// switched off unless [force] is set.
  static bool enabledEverywhere = false;

  final Duration duration;
  final Duration delay;
  final double opacity;

  /// Show the shine even when [enabledEverywhere] is false.
  final bool force;

  /// Part of the loop during which the light travels (rest = pause).
  final double sweepPortion;

  /// Sweep again every [duration]. Off by default: with Impeller every
  /// frame of a sweep re-renders the whole screen (blurs included), so a
  /// looping shine kept the GPU busy for good. Now it sweeps once, after
  /// [delay], each time the widget appears.
  final bool repeat;

  @override
  State<SheenSweep> createState() => _SheenSweepState();
}

/// Same timing as before (after [SheenSweep.delay], a sweep at the start of
/// every [SheenSweep.duration] cycle), but the animation only runs while
/// the light travels; the pause in between is a timer, so the bar no
/// longer asks for a frame every vsync while nothing on it changes.
class _SheenSweepState extends State<SheenSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: _sweepDuration,
  )..addStatusListener(_onStatus);
  Timer? _next;
  bool _started = false;

  Duration get _sweepDuration => widget.duration * widget.sweepPortion;
  Duration get _pause => widget.duration - _sweepDuration;

  bool get _active => widget.force || SheenSweep.enabledEverywhere;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = _systemReduceMotion(context);
    if (reduce) {
      _next?.cancel();
      _started = false;
      _sweep.stop();
      _sweep.value = 1; // rest: no light
    } else if (_active && !_started) {
      _started = true;
      _schedule(widget.delay);
    }
  }

  void _schedule(Duration wait) {
    _next?.cancel();
    _next = Timer(wait, () {
      if (!mounted || _systemReduceMotion(context)) return;
      _sweep.forward(from: 0);
    });
  }

  void _onStatus(AnimationStatus status) {
    // Eye comfort: the glass shine plays once when it appears, never on a
    // loop (even when a caller asks for [SheenSweep.repeat]).
    if (status == AnimationStatus.completed &&
        _started &&
        widget.repeat &&
        kNexusDecorativeMotion) {
      _schedule(_pause);
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return const SizedBox.shrink();
    final opacity = widget.opacity;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _sweep,
        builder: (context, _) {
          final p = _sweep.isAnimating ? _sweep.value : 1.0;
          if (p >= 1) return const SizedBox.expand();
          final c = -0.3 + 1.6 * Curves.easeInOut.transform(p);
          final w = Colors.white;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(-1, -0.4),
                end: const Alignment(1, 0.4),
                colors: [
                  w.withValues(alpha: 0),
                  w.withValues(alpha: opacity),
                  w.withValues(alpha: 0),
                ],
                stops: [
                  (c - .16).clamp(0.0, 1.0),
                  c.clamp(0.0, 1.0),
                  (c + .16).clamp(0.0, 1.0),
                ],
              ),
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

/// Text whose colour shimmers: a lighter band glides through it.
class ShimmerText extends StatelessWidget {
  const ShimmerText(
    this.text, {
    super.key,
    required this.style,
    required this.color,
    this.duration = const Duration(milliseconds: 3800),
  });

  final String text;
  final TextStyle style;
  final Color color;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final highlight = p.isDark
        ? const Color(0xFFFFD3DC)
        : Color.lerp(color, const Color(0xFFE0466A), .75)!;
    if (!kNexusDecorativeMotion) {
      return Text(text, style: style.copyWith(color: color));
    }
    return LoopAnimation(
      duration: duration,
      restValue: 1,
      builder: (context, t, _) {
        final p0 = (t / .55).clamp(0.0, 1.0);
        final c = -0.4 + 1.8 * Curves.easeInOut.transform(p0);
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (rect) => LinearGradient(
            colors: [color, highlight, color],
            stops: [
              (c - .25).clamp(0.0, 1.0),
              c.clamp(0.0, 1.0),
              (c + .25).clamp(0.0, 1.0),
            ],
          ).createShader(rect),
          child: Text(text, style: style.copyWith(color: color)),
        );
      },
    );
  }
}
