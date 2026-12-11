import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

/// WhatsApp-style swipe-to-reply wrapper.
///
/// Dragging the child horizontally toward the END of the reading direction
/// (right in LTR, left in RTL) slides it along with the finger and reveals a
/// reply icon. Releasing past [threshold] calls [onReply] exactly once;
/// releasing earlier — or cancelling — just springs the child back.
///
/// Gesture conflicts:
/// * Only a HORIZONTAL drag recognizer is used, so a vertical list scroll
///   wins the gesture arena for vertical movement and can never reply.
/// * The recognizer is the parent of the bubble's content, so a deeper
///   horizontal drag (e.g. the voice-message seek bar) wins over the swipe
///   when the touch starts on it.
/// * Taps, long press and widgets inside the child are untouched.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.onInfo,
    this.enabled = true,
    this.threshold = 56,
    this.maxOffset = 76,
    this.semanticLabel = 'Reply',
    this.infoSemanticLabel = 'Info',
  });

  final Widget child;

  /// Called once per completed swipe. Null (or [enabled] false) disables
  /// the gesture entirely, leaving the child untouched.
  final VoidCallback? onReply;

  /// Swiping the other way (toward the start side, as on WhatsApp for your
  /// own messages) opens message info. Null: that direction does nothing.
  final VoidCallback? onInfo;
  final bool enabled;

  /// Drag distance (logical px) a swipe must reach to count as a reply.
  final double threshold;

  /// The child never slides further than this, however far the finger goes.
  final double maxOffset;

  /// Accessibility action name for users who can't swipe.
  final String semanticLabel;
  final String infoSemanticLabel;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reset = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  /// Current slide distance toward the end side: positive = reply,
  /// negative = info (only when [SwipeToReply.onInfo] is set).
  double _offset = 0;
  double _offsetAtReset = 0;
  bool _hapticFired = false;

  /// Flutter reports a pointer that the system cancelled AFTER the drag was
  /// accepted (e.g. an OS gesture or route pop took over) through onEnd,
  /// indistinguishable from a normal release. A raw listener sees the
  /// PointerCancelEvent first, so such a gesture is never treated as a reply.
  bool _pointerCancelled = false;

  bool get _active =>
      widget.enabled && (widget.onReply != null || widget.onInfo != null);

  @override
  void initState() {
    super.initState();
    _reset.addListener(() {
      setState(() {
        _offset =
            _offsetAtReset * (1 - Curves.easeOutCubic.transform(_reset.value));
      });
    });
  }

  @override
  void dispose() {
    _reset.dispose();
    super.dispose();
  }

  /// +1 in LTR, -1 in RTL: converts screen dx to "toward the end side".
  double _direction(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _onDragStart(DragStartDetails details) {
    _reset.stop();
    _hapticFired = _offset.abs() >= widget.threshold;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final next = (_offset + _direction(context) * details.delta.dx).clamp(
      widget.onInfo == null ? 0.0 : -widget.maxOffset,
      widget.onReply == null ? 0.0 : widget.maxOffset,
    );
    if (next == _offset) return;

    if (!_hapticFired && next.abs() >= widget.threshold) {
      _hapticFired = true;
      HapticFeedback.mediumImpact();
    } else if (_hapticFired && next.abs() < widget.threshold) {
      _hapticFired = false;
    }

    setState(() => _offset = next);
  }

  void _onDragEnd(DragEndDetails details) {
    final reply = _offset >= widget.threshold && !_pointerCancelled;
    final info = _offset <= -widget.threshold && !_pointerCancelled;
    _springBack();
    if (reply) widget.onReply?.call();
    if (info) widget.onInfo?.call();
  }

  void _onDragCancel() => _springBack();

  void _springBack() {
    _hapticFired = false;
    _offsetAtReset = _offset;
    if (_offset == 0) return;
    _reset.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return widget.child;

    final direction = _direction(context);
    final progress = (_offset.abs() / widget.threshold).clamp(0.0, 1.0);
    final reached = progress >= 1;

    return Semantics(
      customSemanticsActions: {
        if (widget.onReply != null)
          CustomSemanticsAction(label: widget.semanticLabel): widget.onReply!,
        if (widget.onInfo != null)
          CustomSemanticsAction(label: widget.infoSemanticLabel):
              widget.onInfo!,
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pointerCancelled = false,
        onPointerCancel: (_) => _pointerCancelled = true,
        child: GestureDetector(
          // Don't swallow taps/long-presses meant for the child.
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          onHorizontalDragCancel: _onDragCancel,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (_offset > 0)
                Positioned.directional(
                  textDirection: Directionality.of(context),
                  start: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Opacity(
                      opacity: progress,
                      child: Transform.rotate(
                        angle: (1 - progress) * -0.6,
                        child: Transform.scale(
                          scale: 0.5 + 0.5 * progress + (reached ? 0.12 : 0),
                          child: AnimatedContainer(
                            key: const ValueKey('swipe-reply-icon'),
                            duration: const Duration(milliseconds: 180),
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: reached
                                  ? const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0xFFA3283D),
                                        Color(0xFF7A1426),
                                      ],
                                    )
                                  : null,
                              color: reached
                                  ? null
                                  : Colors.white.withValues(alpha: .75),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: .85),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      (reached
                                              ? const Color(0xFF7A1426)
                                              : Colors.black)
                                          .withValues(
                                            alpha: reached ? .35 : .08,
                                          ),
                                  blurRadius: reached ? 16 : 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.reply_rounded,
                              size: 18,
                              color: reached
                                  ? Colors.white
                                  : const Color(0xFF7A1426),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_offset < 0)
                Positioned.directional(
                  textDirection: Directionality.of(context),
                  end: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Opacity(
                      opacity: progress,
                      child: Transform.scale(
                        scale: 0.5 + 0.5 * progress + (reached ? 0.12 : 0),
                        child: AnimatedContainer(
                          key: const ValueKey('swipe-info-icon'),
                          duration: const Duration(milliseconds: 180),
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: reached
                                ? const Color(0xFF7A1426)
                                : Colors.white.withValues(alpha: .75),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .85),
                            ),
                          ),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: reached
                                ? Colors.white
                                : const Color(0xFF7A1426),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(direction * _offset, 0),
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
