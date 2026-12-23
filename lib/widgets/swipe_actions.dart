import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'nexus_ui/nexus_ui.dart';

/// One button behind a [SwipeActions] row.
class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;

  /// A word under the icon.
  final String label;

  /// What a screen reader offers as an action of the row.
  final String semanticLabel;
  final VoidCallback onTap;

  /// Filled with the brand colour.
  final bool primary;
}

/// A list row that slides toward the START of the reading direction (left in
/// English, right in Arabic) and shows [actions] in the room it leaves.
///
/// Only that direction is taken: the other one belongs to the pages behind
/// the list (Chats is the last tab, so a swipe that way goes back to
/// Workspaces). Vertical scrolling, taps and long presses are untouched.
class SwipeActions extends StatefulWidget {
  const SwipeActions({
    super.key,
    required this.id,
    required this.openId,
    required this.actions,
    required this.child,
  });

  final String id;

  /// The row that is open, shared by the list: opening one closes the other,
  /// and setting it to null closes whichever is open.
  final ValueNotifier<String?> openId;
  final List<SwipeAction> actions;
  final Widget child;

  static const double actionWidth = 76;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions>
    with SingleTickerProviderStateMixin {
  /// 0 closed, 1 fully open.
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  double get _width => widget.actions.length * SwipeActions.actionWidth;
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  void initState() {
    super.initState();
    widget.openId.addListener(_onOpenChanged);
  }

  @override
  void didUpdateWidget(SwipeActions old) {
    super.didUpdateWidget(old);
    if (old.openId == widget.openId) return;
    old.openId.removeListener(_onOpenChanged);
    widget.openId.addListener(_onOpenChanged);
  }

  @override
  void dispose() {
    widget.openId.removeListener(_onOpenChanged);
    _slide.dispose();
    super.dispose();
  }

  void _onOpenChanged() {
    if (widget.openId.value != widget.id && _slide.value > 0) _settle(false);
  }

  void _settle(bool open) {
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = target;
    } else {
      _slide.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  void _onStart(DragStartDetails _) {
    _slide.stop();
    widget.openId.value = widget.id; // closes another open row
  }

  void _onUpdate(DragUpdateDetails details) {
    final towardStart = _rtl ? details.delta.dx : -details.delta.dx;
    final before = _slide.value;
    _slide.value += towardStart / _width;
    if (before < .5 && _slide.value >= .5) HapticFeedback.selectionClick();
  }

  void _onEnd(DragEndDetails details) {
    final speed = (_rtl ? 1 : -1) * (details.primaryVelocity ?? 0);
    final open = speed.abs() > 300 ? speed > 0 : _slide.value >= .5;
    _settle(open);
    if (!open) _close();
  }

  void _close() {
    if (widget.openId.value == widget.id) widget.openId.value = null;
    if (_slide.value > 0) _settle(false);
  }

  void _run(SwipeAction action) {
    _close();
    action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = _rtl;
    return Semantics(
      customSemanticsActions: {
        for (final action in widget.actions)
          CustomSemanticsAction(label: action.semanticLabel): action.onTap,
      },
      child: RawGestureDetector(
        gestures: {
          _TowardStartRecognizer:
              GestureRecognizerFactoryWithHandlers<_TowardStartRecognizer>(
                _TowardStartRecognizer.new,
                (recognizer) => recognizer
                  ..rtl = rtl
                  ..isOpen = (() => _slide.value > 0)
                  ..onStart = _onStart
                  ..onUpdate = _onUpdate
                  ..onEnd = _onEnd
                  ..onCancel = null,
              ),
        },
        child: AnimatedBuilder(
          animation: _slide,
          child: widget.child,
          builder: (context, child) {
            final shown = _slide.value * _width;
            // The same tree open or closed: the row keeps its state.
            return ClipRect(
              child: Stack(
                children: [
                  if (shown > 0)
                    PositionedDirectional(
                      end: 0,
                      top: 0,
                      bottom: 0,
                      width: shown,
                      child: Row(
                        children: [
                          for (final action in widget.actions)
                            Expanded(child: _button(context, action)),
                        ],
                      ),
                    ),
                  Transform.translate(
                    key: const ValueKey('swipe-row'),
                    offset: Offset(rtl ? shown : -shown, 0),
                    child: GestureDetector(
                      // An open row: a tap on it only closes it.
                      onTap: shown > 0 ? _close : null,
                      child: AbsorbPointer(absorbing: shown > 0, child: child),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _button(BuildContext context, SwipeAction action) {
    final p = NexusScope.of(context);
    final color = action.primary ? Colors.white : p.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
      child: Material(
        color: action.primary ? p.primary : p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _run(action),
          // Laid out at its full width while the row is still sliding.
          child: OverflowBox(
            minWidth: SwipeActions.actionWidth - 4,
            maxWidth: SwipeActions.actionWidth - 4,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(action.icon, size: 22, color: color),
                    const SizedBox(height: 3),
                    Text(
                      action.label,
                      style: NexusText.small(
                        p,
                      ).copyWith(color: color, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sideways drag that starts only toward the start side; once the row is
/// open, either way.
class _TowardStartRecognizer extends HorizontalDragGestureRecognizer {
  bool rtl = false;
  bool Function() isOpen = () => false;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final towardStart = rtl ? globalDistanceMoved > 0 : globalDistanceMoved < 0;
    return (towardStart || isOpen()) &&
        super.hasSufficientGlobalDistanceToAccept(
          pointerDeviceKind,
          deviceTouchSlop,
        );
  }
}
