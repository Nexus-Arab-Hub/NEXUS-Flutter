import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'chat_theme.dart';
import 'nexus_ui/nexus_ui.dart';

/// Opens the menu of a message beside it: the emoji bar and what can be done
/// with it, by name. Gives back what was chosen, or null when it was closed.
///
/// [measure] tells where the bubble is now, in the coordinates of the
/// navigator (it moves when the keyboard closes or a message arrives), or
/// null once the message is gone, which closes the menu.
Future<T?> showMessageMenu<T>(
  BuildContext context, {
  required Rect? Function() measure,
  required bool alignRight,
  required String label,
  required List<NexusMenuItem<T>> items,
  Widget Function(ValueChanged<T> choose)? reactions,
}) {
  final palette = NexusScope.of(context);
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return Navigator.of(context).push<T>(
    RawDialogRoute<T>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: null, // painted by the menu, around the message
      transitionDuration: Duration(milliseconds: still ? 0 : 160),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (_, _, _) => NexusScope(
        palette: palette,
        child: _MessageMenu<T>(
          measure: measure,
          alignRight: alignRight,
          label: label,
          items: items,
          reactions: reactions,
        ),
      ),
    ),
  );
}

class _MessageMenu<T> extends StatefulWidget {
  const _MessageMenu({
    required this.measure,
    required this.alignRight,
    required this.label,
    required this.items,
    required this.reactions,
  });

  final Rect? Function() measure;
  final bool alignRight;
  final String label;
  final List<NexusMenuItem<T>> items;
  final Widget Function(ValueChanged<T> choose)? reactions;

  @override
  State<_MessageMenu<T>> createState() => _MessageMenuState<T>();
}

class _MessageMenuState<T> extends State<_MessageMenu<T>> {
  late Rect _bubble = widget.measure() ?? Rect.zero;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  /// Looks again after every frame that is drawn; asks for none itself.
  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing) return;
      final now = widget.measure();
      if (now == null) {
        _remove();
        return;
      }
      if (now != _bubble) setState(() => _bubble = now);
      _follow();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another screen opened over it: it must not be waiting on the way back.
    if (!_closing && !(ModalRoute.isCurrentOf(context) ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _remove());
    }
  }

  void _remove() {
    if (!mounted || _closing) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _closing = true;
    Navigator.of(context).removeRoute(route);
  }

  void _choose(T value) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final media = MediaQuery.of(context);
    final reactions = widget.reactions;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: widget.label,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: CustomPaint(
              painter: _AroundPainter(
                _bubble,
                Colors.black.withValues(alpha: p.isDark ? .5 : .28),
              ),
            ),
          ),
          CustomMultiChildLayout(
            delegate: _MenuLayout(
              bubble: _bubble,
              alignRight: widget.alignRight,
              safe: EdgeInsets.only(
                top: media.viewPadding.top,
                bottom: math.max(
                  media.viewPadding.bottom,
                  media.viewInsets.bottom,
                ),
              ),
            ),
            children: [
              if (reactions != null)
                LayoutId(
                  id: _Part.reactions,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: reactions(_choose),
                  ),
                ),
              LayoutId(id: _Part.actions, child: _actions(p)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actions(NexusPalette p) => Material(
    key: const ValueKey('message-menu'),
    color: ChatColors.received(p),
    elevation: 8,
    shadowColor: Colors.black.withValues(alpha: .25),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(NexusRadius.lg),
      side: BorderSide(color: p.glassBorder),
    ),
    child: IntrinsicWidth(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final item in widget.items) _row(p, item)],
        ),
      ),
    ),
  );

  Widget _row(NexusPalette p, NexusMenuItem<T> item) {
    final danger = p.isDark ? p.dangerInk : p.danger;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => _choose(item.value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                item.iconWidget ??
                    Icon(
                      item.icon,
                      size: 21,
                      color: item.danger ? danger : p.ink2,
                    ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: item.danger ? danger : p.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Part { reactions, actions }

/// The emoji bar stays next to the bubble and the actions follow it, on
/// whichever sides have room. Only when neither has does the menu cover part
/// of the bubble; both always stay whole on the screen.
class _MenuLayout extends MultiChildLayoutDelegate {
  _MenuLayout({
    required this.bubble,
    required this.alignRight,
    required this.safe,
  });

  final Rect bubble;
  final bool alignRight;
  final EdgeInsets safe;

  static const _edge = 8.0;
  static const _gap = 6.0;

  @override
  void performLayout(Size size) {
    final top = safe.top + _edge;
    final bottom = math.max(top, size.height - safe.bottom - _edge);
    final width = math.max(0.0, size.width - 2 * _edge);

    final hasBar = hasChild(_Part.reactions);
    final bar = hasBar
        ? layoutChild(
            _Part.reactions,
            BoxConstraints(maxWidth: width, maxHeight: bottom - top),
          )
        : Size.zero;
    final barSpace = hasBar ? bar.height + _gap : 0.0;
    final menu = layoutChild(
      _Part.actions,
      BoxConstraints(
        minWidth: math.min(200, width),
        maxWidth: math.min(300, width),
        maxHeight: math.max(0, bottom - top - barSpace),
      ),
    );

    final above = bubble.top - _gap;
    final below = bubble.bottom + _gap;
    final double barTop;
    final double menuTop;
    if (above - bar.height >= top && below + menu.height <= bottom) {
      barTop = above - bar.height;
      menuTop = below;
    } else if (below + barSpace + menu.height <= bottom) {
      barTop = below;
      menuTop = below + barSpace;
    } else if (above - barSpace - menu.height >= top) {
      barTop = above - bar.height;
      menuTop = above - barSpace - menu.height;
    } else {
      menuTop = bottom - menu.height;
      barTop = math.max(
        top,
        math.min(above - bar.height, menuTop - barSpace),
      );
    }

    double left(double childWidth) =>
        (alignRight ? bubble.right - childWidth : bubble.left).clamp(
          _edge,
          math.max(_edge, size.width - _edge - childWidth),
        );
    if (hasBar) {
      positionChild(_Part.reactions, Offset(left(bar.width), barTop));
    }
    positionChild(_Part.actions, Offset(left(menu.width), menuTop));
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      old.bubble != bubble || old.alignRight != alignRight || old.safe != safe;
}

/// Darkens everything but the message.
class _AroundPainter extends CustomPainter {
  _AroundPainter(this.bubble, this.color);

  final Rect bubble;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(
          RRect.fromRectAndRadius(
            bubble.inflate(2),
            const Radius.circular(NexusRadius.lg),
          ),
        ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_AroundPainter old) =>
      old.bubble != bubble || old.color != color;
}
