import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The emoji bar beside the one selected message. It covers nothing else:
/// the messages around it can still be tapped and scrolled.
class SelectionReactionBar extends StatefulWidget {
  const SelectionReactionBar({
    super.key,
    required this.measure,
    required this.top,
    required this.bottom,
    required this.alignRight,
    required this.child,
  });

  /// Where the bubble shows now, on the whole screen; null when it does not.
  final Rect? Function() measure;

  /// The heights of what lies over the messages: the header, the box below.
  final double top;
  final double bottom;
  final bool alignRight;
  final Widget child;

  @override
  State<SelectionReactionBar> createState() => _SelectionReactionBarState();
}

class _SelectionReactionBarState extends State<SelectionReactionBar> {
  Rect? _bubble;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  /// Looks again after every frame that is drawn; asks for none itself.
  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      final rect = widget.measure();
      final now = rect == null || box is! RenderBox || !box.hasSize
          ? null
          : rect.shift(-box.localToGlobal(Offset.zero));
      if (now != _bubble) setState(() => _bubble = now);
      _follow();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bubble = _bubble;
    return bubble == null
        ? const SizedBox.expand()
        : CustomSingleChildLayout(
            delegate: _BesideBubble(
              bubble: bubble,
              top: widget.top,
              bottom: widget.bottom,
              alignRight: widget.alignRight,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: widget.child),
          );
  }
}

class _BesideBubble extends SingleChildLayoutDelegate {
  const _BesideBubble({
    required this.bubble,
    required this.top,
    required this.bottom,
    required this.alignRight,
  });

  final Rect bubble;
  final double top;
  final double bottom;
  final bool alignRight;

  static const _edge = 8.0;
  static const _gap = 6.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth - 2 * _edge),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size bar) {
    final first = top + _edge;
    final last = math.max(first, size.height - bottom - _edge - bar.height);
    final above = bubble.top - _gap - bar.height;
    final below = bubble.bottom + _gap;
    // Above the message, or below it, or over its top when it fills the
    // screen.
    final y = above >= first
        ? above
        : below <= last
        ? below
        : first;
    final x = alignRight ? bubble.right - bar.width : bubble.left;
    return Offset(
      x.clamp(_edge, math.max(_edge, size.width - _edge - bar.width)),
      y,
    );
  }

  @override
  bool shouldRelayout(_BesideBubble old) =>
      old.bubble != bubble ||
      old.top != top ||
      old.bottom != bottom ||
      old.alignRight != alignRight;
}
