import 'package:flutter/material.dart';

/// The short entrance of a message just sent, or just received at the end of
/// the chat: it grows into its place (so the messages above move up smoothly
/// instead of jumping) while it fades in and rises a little.
///
/// [play] counts only when the row is first built; scrolling away and back
/// never plays it again. With "remove animations" on, nothing moves.
class MessageEntrance extends StatefulWidget {
  const MessageEntrance({
    super.key,
    required this.play,
    this.duration = sent,
    required this.child,
  });

  static const sent = Duration(milliseconds: 220);
  static const received = Duration(milliseconds: 180);

  final Duration duration;

  final bool play;
  final Widget child;

  @override
  State<MessageEntrance> createState() => _MessageEntranceState();
}

class _MessageEntranceState extends State<MessageEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.play || MediaQuery.disableAnimationsOf(context)) return;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(controller.value);
        return Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 16 * (1 - t)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
