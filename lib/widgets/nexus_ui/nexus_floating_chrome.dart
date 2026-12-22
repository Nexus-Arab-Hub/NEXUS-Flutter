import 'package:flutter/material.dart';

import 'nexus_palette.dart';

/// Dims scrolling content near a system edge while leaving controls crisp.
class NexusEdgeFade extends StatelessWidget {
  const NexusEdgeFade({super.key, required this.alignment});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: alignment,
            end: Alignment(-alignment.x, -alignment.y),
            colors: [
              p.ground.withValues(alpha: .96),
              p.ground.withValues(alpha: .72),
              p.ground.withValues(alpha: 0),
            ],
            stops: const [0, .43, 1],
          ),
        ),
      ),
    );
  }
}

class NexusFloatingSurface extends StatelessWidget {
  const NexusFloatingSurface({
    super.key,
    required this.child,
    this.radius = 24,
    this.borderColor,
    this.glass = false,
  });

  final Widget child;
  final double radius;
  final Color? borderColor;

  /// For icon buttons (back, search, info…): the same flat surface and
  /// hairline as [GlassIconButton], so every header control matches. (It
  /// used to be a glossy "liquid glass" that only the chat header and
  /// Profile had.)
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    if (glass) {
      return Material(
        color: p.glassTop,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: borderColor ?? p.glassBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
    return Material(
      // Solid: messages scrolling behind showed through and mixed with
      // the text in it.
      color: p.ground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: borderColor ?? p.glassBorder, width: .7),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Reports the laid-out chrome height so scroll padding can follow it.
class NexusChromeSize extends StatefulWidget {
  const NexusChromeSize({
    super.key,
    required this.onHeightChanged,
    required this.child,
  });

  final ValueChanged<double> onHeightChanged;
  final Widget child;

  @override
  State<NexusChromeSize> createState() => _NexusChromeSizeState();
}

class _NexusChromeSizeState extends State<NexusChromeSize> {
  double? _height;
  bool _scheduled = false;

  void _measure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final height = context.size?.height;
      if (height == null || height == _height) return;
      _height = height;
      widget.onHeightChanged(height);
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}
