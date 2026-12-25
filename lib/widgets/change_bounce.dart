import 'package:flutter/material.dart';

/// A short scale animation played when [value] changes while it is on the
/// screen: never when it is first built, so rows scrolling into view stay
/// still. With "remove animations" on, nothing moves.
///
/// [builder] applies the scale; nothing else is built again while it plays.
class ChangeBounce<T> extends StatefulWidget {
  const ChangeBounce({
    super.key,
    required this.value,
    required this.scale,
    required this.duration,
    required this.builder,
    this.when,
  });

  final T value;
  final Animatable<double> scale;
  final Duration duration;

  /// Which changes play it; all of them when null.
  final bool Function(T before, T now)? when;
  final Widget Function(BuildContext context, Animation<double> scale) builder;

  @override
  State<ChangeBounce<T>> createState() => _ChangeBounceState<T>();
}

class _ChangeBounceState<T> extends State<ChangeBounce<T>>
    with SingleTickerProviderStateMixin {
  // Only made for what does change: most rows never need one.
  AnimationController? _controller;
  Animation<double> _scale = kAlwaysCompleteAnimation;

  @override
  void didUpdateWidget(ChangeBounce<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value ||
        !(widget.when?.call(oldWidget.value, widget.value) ?? true) ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    var controller = _controller;
    if (controller == null) {
      controller = _controller = AnimationController(
        vsync: this,
        duration: widget.duration,
      );
      _scale = controller.drive(widget.scale);
    }
    controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _scale);
}
