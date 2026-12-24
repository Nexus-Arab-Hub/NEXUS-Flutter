import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'nexus_ui/nexus_ui.dart';

/// [child] with a panel under it that takes the keyboard's place: as tall as
/// the keyboard was, so going from one to the other moves nothing above.
///
/// [open] is the panel. Opening it closes the keyboard of [focusNode]; giving
/// that field the focus closes the panel.
class KeyboardPanelArea extends StatefulWidget {
  const KeyboardPanelArea({
    super.key,
    required this.open,
    required this.focusNode,
    required this.panel,
    required this.child,
  });

  final ValueNotifier<bool> open;
  final FocusNode focusNode;
  final WidgetBuilder panel;
  final Widget child;

  @override
  State<KeyboardPanelArea> createState() => _KeyboardPanelAreaState();
}

class _KeyboardPanelAreaState extends State<KeyboardPanelArea>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// The keyboard's height the last time the panel took its place.
  static double _keyboardHeight = 300;

  late final AnimationController _shown = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.open.addListener(_openChanged);
    widget.focusNode.addListener(_focusChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.open.removeListener(_openChanged);
    widget.focusNode.removeListener(_focusChanged);
    _shown.dispose();
    super.dispose();
  }

  /// The part of the screen under the keyboard. From the window: a Scaffold
  /// above has already taken it out of MediaQuery.
  double get _keyboard {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  @override
  void didChangeMetrics() {
    if (mounted && _shown.value > 0) setState(() {});
  }

  void _focusChanged() {
    if (widget.focusNode.hasFocus) widget.open.value = false;
  }

  void _openChanged() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.open.value) {
      final keyboard = _keyboard;
      if (keyboard > 150) _keyboardHeight = keyboard;
      if (still || keyboard > 0) {
        _shown.value = 1; // it is uncovered as the keyboard goes down
      } else {
        _shown.animateTo(
          1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
      widget.focusNode.unfocus();
    } else if (widget.focusNode.hasFocus) {
      // Holds its place while the keyboard comes up over it. With no
      // keyboard on the screen (a tablet with a real one) it then goes.
      _shown.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: const Interval(.7, 1, curve: Curves.easeOut),
      );
    } else if (still) {
      _shown.value = 0;
    } else {
      _shown.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return AnimatedBuilder(
      animation: _shown,
      child: widget.child,
      builder: (context, child) {
        // Never more than 60% of a low screen.
        final full = math.min(
          _keyboardHeight,
          MediaQueryData.fromView(View.of(context)).size.height * .6,
        );
        final height = math.max(0.0, full * _shown.value - _keyboard);
        return Column(
          children: [
            Expanded(
              child: MediaQuery(
                // The panel stands on the navigation bar, not the child.
                data: media.copyWith(
                  padding: media.padding.copyWith(
                    bottom: math.max(0, media.padding.bottom - height),
                  ),
                ),
                child: child!,
              ),
            ),
            SizedBox(
              height: height,
              width: double.infinity,
              child: _shown.value == 0
                  ? null
                  : ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minHeight: full,
                        maxHeight: full,
                        child: ExcludeSemantics(
                          excluding: !widget.open.value,
                          child: Material(
                            color: NexusScope.of(context).ground,
                            child: Builder(builder: widget.panel),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
