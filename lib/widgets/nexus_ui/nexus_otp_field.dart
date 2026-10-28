import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_glass.dart';
import 'nexus_palette.dart';

enum OtpVisualState { normal, error, success }

/// Six glass code boxes driven by the screen's own controllers and focus
/// nodes, so the existing input logic (one digit per box, auto-advance,
/// `_otp` = joined text) stays exactly as it was.
///
/// Visuals from the design: the box in focus gets a maroon ring and a
/// halo, each digit pops in as it is typed, the row shakes when
/// [shakeTrigger] changes, and every box turns green on [OtpVisualState.success].
class NexusOtpField extends StatefulWidget {
  const NexusOtpField({
    super.key,
    required this.controllers,
    required this.focusNodes,
    required this.onChanged,
    this.enabled = true,
    this.state = OtpVisualState.normal,
    this.shakeTrigger = 0,
  });

  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final void Function(String value, int index) onChanged;
  final bool enabled;
  final OtpVisualState state;
  final int shakeTrigger;

  @override
  State<NexusOtpField> createState() => _NexusOtpFieldState();
}

class _NexusOtpFieldState extends State<NexusOtpField> {
  @override
  void initState() {
    super.initState();
    for (final n in widget.focusNodes) {
      n.addListener(_refresh);
    }
    for (final c in widget.controllers) {
      c.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    for (final n in widget.focusNodes) {
      n.removeListener(_refresh);
    }
    for (final c in widget.controllers) {
      c.removeListener(_refresh);
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final count = widget.controllers.length;
    return ShakeOnChange(
      trigger: widget.shakeTrigger,
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _OtpBox(
                index: i,
                controller: widget.controllers[i],
                focusNode: widget.focusNodes[i],
                enabled: widget.enabled,
                focused: widget.focusNodes[i].hasFocus,
                filled: widget.controllers[i].text.isNotEmpty,
                state: widget.state,
                palette: p,
                onChanged: (v) => widget.onChanged(v, i),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OtpBox extends StatefulWidget {
  const _OtpBox({
    required this.index,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.focused,
    required this.filled,
    required this.state,
    required this.palette,
    required this.onChanged,
  });

  final int index;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool focused;
  final bool filled;
  final OtpVisualState state;
  final NexusPalette palette;
  final ValueChanged<String> onChanged;

  @override
  State<_OtpBox> createState() => _OtpBoxState();
}

class _OtpBoxState extends State<_OtpBox> with TickerProviderStateMixin {
  // Staggered pop-in when the screen opens.
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 420 + widget.index * 60),
  );

  // Quick bump each time a digit lands in the box.
  late final AnimationController _bump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  Timer? _bumpDelay;

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void didUpdateWidget(_OtpBox old) {
    super.didUpdateWidget(old);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduce && widget.filled && !old.filled) _bump.forward(from: 0);
    if (!reduce && widget.state == OtpVisualState.success &&
        old.state != OtpVisualState.success) {
      _bumpDelay?.cancel();
      _bumpDelay = Timer(Duration(milliseconds: widget.index * 50), () {
        if (mounted) _bump.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _bumpDelay?.cancel();
    _enter.dispose();
    _bump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final success = widget.state == OtpVisualState.success;
    final error = widget.state == OtpVisualState.error;
    final focused = widget.focused;
    final filled = widget.filled;

    final Color border;
    final double borderWidth;
    if (success) {
      border = p.success;
      borderWidth = 2;
    } else if (error && !filled) {
      border = p.danger;
      borderWidth = 2;
    } else if (focused) {
      border = p.focusBorder;
      borderWidth = 2;
    } else {
      border = p.inputBorder;
      borderWidth = 1;
    }

    final fill = success
        ? p.successSoft
        : filled || focused
            ? p.inputFocusFill
            : p.inputFill.withValues(alpha: p.isDark ? .05 : .6);

    final enter = CurvedAnimation(parent: _enter, curve: Curves.easeOutBack);

    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _bump]),
      builder: (context, child) {
        final e = enter.value;
        final bump = math.sin(_bump.value * math.pi) * .08;
        return Opacity(
          opacity: _enter.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: (.7 + .3 * e) * (1 + bump), child: child),
        );
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 58,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: borderWidth),
          boxShadow: [
            if (focused && !success)
              BoxShadow(
                color: p.focusBorder.withValues(alpha: .14),
                spreadRadius: 4,
              ),
          ],
        ),
        alignment: Alignment.center,
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          enabled: widget.enabled,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 1,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofillHints:
              widget.index == 0 ? const [AutofillHints.oneTimeCode] : null,
          cursorColor: p.focusBorder,
          cursorWidth: 2,
          cursorHeight: 24,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: success ? p.success : p.ink,
          ),
          decoration: const InputDecoration(
            counterText: '',
            border: InputBorder.none,
            isCollapsed: true,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: widget.onChanged,
        ),
      ),
    );
  }
}
