import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_glass.dart';
import 'nexus_palette.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/l10n.dart';
import 'nexus_tokens.dart';

enum OtpVisualState { normal, verifying, error, success }

/// Six code boxes driven by the screen's own controllers and focus nodes,
/// so the screen's input logic (auto-advance, `_otp` = joined text) stays
/// where it was.
///
/// Boxes have no borders: positions read from a soft fill, the box in focus
/// gets a light tint, a soft halo and a small accent bar. Each digit pops
/// in as it lands and dips out when deleted; the row shakes when
/// [shakeTrigger] changes, dims while [OtpVisualState.verifying] and turns
/// green on [OtpVisualState.success]. All motion is short and one-shot (no
/// loops) and is skipped when the system asks for reduced motion.
///
/// A whole code pasted or autofilled into any box is spread over the boxes;
/// typing over a filled box replaces its digit. [onCompleted] is called
/// once each time the boxes become a complete code.
class NexusOtpField extends StatefulWidget {
  const NexusOtpField({
    super.key,
    required this.controllers,
    required this.focusNodes,
    required this.onChanged,
    this.onCompleted,
    this.autofillHint,
    this.enabled = true,
    this.readOnly = false,
    this.state = OtpVisualState.normal,
    this.shakeTrigger = 0,
  });

  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final void Function(String value, int index) onChanged;
  final String? autofillHint;

  /// The boxes now hold a complete code (typed, pasted or autofilled).
  final ValueChanged<String>? onCompleted;

  final bool enabled;

  /// Input is ignored but the keyboard stays up (e.g. while verifying), so
  /// it doesn't flicker closed and open again.
  final bool readOnly;

  final OtpVisualState state;
  final int shakeTrigger;

  @override
  State<NexusOtpField> createState() => _NexusOtpFieldState();
}

class _NexusOtpFieldState extends State<NexusOtpField> {
  /// Each box's last single-digit value: tells typing over a filled box
  /// ("5" → "57") apart from pasting into an empty one.
  late final List<String> _previous = [
    for (final c in widget.controllers) _single(c.text),
  ];

  /// The complete code last reported, so [NexusOtpField.onCompleted] fires
  /// once per code (not on every rebuild or focus change).
  String? _reportedComplete;

  static final RegExp _nonDigits = RegExp(r'\D');

  static String _single(String text) {
    final digits = text.replaceAll(_nonDigits, '');
    return digits.length == 1 ? digits : '';
  }

  late final List<VoidCallback> _controllerListeners = [
    for (var i = 0; i < widget.controllers.length; i++)
      () => _onControllerChanged(i),
  ];

  @override
  void initState() {
    super.initState();
    for (final n in widget.focusNodes) {
      n.addListener(_refresh);
    }
    for (var i = 0; i < widget.controllers.length; i++) {
      widget.controllers[i].addListener(_controllerListeners[i]);
    }
  }

  @override
  void dispose() {
    for (final n in widget.focusNodes) {
      n.removeListener(_refresh);
    }
    for (var i = 0; i < widget.controllers.length; i++) {
      widget.controllers[i].removeListener(_controllerListeners[i]);
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _onControllerChanged(int i) {
    final text = widget.controllers[i].text;
    // Settled states only: a transient two-character value is resolved by
    // _handleChanged right after.
    if (text.length <= 1) _previous[i] = text;
    if (text.isEmpty) _reportedComplete = null; // code no longer complete
    _refresh();
  }

  void _set(int i, String digit) {
    _previous[i] = digit;
    widget.controllers[i].value = TextEditingValue(
      text: digit,
      selection: TextSelection.collapsed(offset: digit.length),
    );
  }

  void _handleChanged(int i, String raw) {
    final count = widget.controllers.length;
    final digits = raw.replaceAll(_nonDigits, '');
    final before = _previous[i];

    if (digits.length <= 1) {
      _previous[i] = digits;
      widget.onChanged(digits, i);
    } else if (digits.length == 2 && before.length == 1) {
      // Typed over a filled box: keep the newly typed digit.
      final typed = digits[0] == before ? digits[1] : digits[0];
      _set(i, typed);
      widget.onChanged(typed, i);
    } else {
      // Paste / autofill. A whole code fills every box from the first;
      // a shorter run fills from this box on.
      final start = digits.length >= count ? 0 : i;
      var last = i;
      for (var k = 0; k < digits.length && start + k < count; k++) {
        _set(start + k, digits[k]);
        last = start + k;
      }
      widget.onChanged(widget.controllers[last].text, last);
    }
    _checkComplete();
  }

  void _checkComplete() {
    final texts = [for (final c in widget.controllers) c.text];
    final complete = texts.every((t) => t.length == 1);
    if (!complete) {
      _reportedComplete = null;
      return;
    }
    final code = texts.join();
    if (code == _reportedComplete) return;
    _reportedComplete = code;
    widget.onCompleted?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final count = widget.controllers.length;
    return ShakeOnChange(
      trigger: widget.shakeTrigger,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: widget.state == OtpVisualState.verifying ? .72 : 1,
        // A code is a number: read left to right in Arabic too, so the boxes
        // match the code in the email.
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _OtpBox(
                  index: i,
                  count: count,
                  controller: widget.controllers[i],
                  focusNode: widget.focusNodes[i],
                  autofillHint:
                      widget.autofillHint ?? AutofillHints.oneTimeCode,
                  enabled: widget.enabled,
                  readOnly: widget.readOnly,
                  focused: widget.focusNodes[i].hasFocus,
                  filled: widget.controllers[i].text.isNotEmpty,
                  state: widget.state,
                  palette: p,
                  onChanged: (v) => _handleChanged(i, v),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OtpBox extends StatefulWidget {
  const _OtpBox({
    required this.index,
    required this.count,
    required this.controller,
    required this.focusNode,
    required this.autofillHint,
    required this.enabled,
    required this.readOnly,
    required this.focused,
    required this.filled,
    required this.state,
    required this.palette,
    required this.onChanged,
  });

  final int index;
  final int count;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String autofillHint;
  final bool enabled;
  final bool readOnly;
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

  // Quick bump each time a digit lands (and a staggered one on success).
  late final AnimationController _bump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  // Small dip when a digit is deleted.
  late final AnimationController _clear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  Timer? _bumpDelay;

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion) _enter.value = 1;
  }

  @override
  void didUpdateWidget(_OtpBox old) {
    super.didUpdateWidget(old);
    if (_reduceMotion) return;
    if (widget.filled && !old.filled) _bump.forward(from: 0);
    if (!widget.filled && old.filled) _clear.forward(from: 0);
    if (widget.state == OtpVisualState.success &&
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
    _clear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final success = widget.state == OtpVisualState.success;
    final error = widget.state == OtpVisualState.error;
    final focused = widget.focused && !widget.readOnly;
    final filled = widget.filled;

    // The fill tells the state apart; the thin border below shows where an
    // empty box is (its fill alone is the colour of the card).
    final Color fill;
    if (success) {
      fill = p.successSoft;
    } else if (error) {
      fill = p.dangerSoft;
    } else if (focused) {
      fill = Color.alphaBlend(
        p.focusBorder.withValues(alpha: p.isDark ? .16 : .08),
        p.inputFocusFill,
      );
    } else if (filled) {
      fill = p.inputFocusFill;
    } else {
      fill = p.inputFill.withValues(alpha: p.isDark ? .05 : .6);
    }

    final accent = success
        ? p.success
        : error
        ? p.danger
        : p.focusBorder;

    final enter = CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic);

    return Semantics(
      label: context.l10n.verificationDigitLabel(
        widget.index + 1,
        widget.count,
      ),
      textField: true,
      child: AnimatedBuilder(
        animation: Listenable.merge([_enter, _bump, _clear]),
        builder: (context, child) {
          final e = enter.value;
          final bump = math.sin(_bump.value * math.pi) * .08;
          final dip = math.sin(_clear.value * math.pi) * .06;
          return Opacity(
            opacity: _enter.value.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: (.7 + .3 * e) * (1 + bump - dip),
              child: child,
            ),
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: 58,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            border: Border.all(
              color: focused || success || error ? accent : p.inputBorder,
            ),
            boxShadow: [
              if (focused && !success && !error)
                BoxShadow(
                  color: p.focusBorder.withValues(alpha: .14),
                  spreadRadius: 3,
                  blurRadius: 10,
                ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                enabled: widget.enabled,
                readOnly: widget.readOnly,
                showCursor: !widget.readOnly,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                // No maxLength: a pasted or autofilled code must arrive
                // whole to be spread over the boxes (NexusOtpField).
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                autofillHints: widget.index == 0 ? [widget.autofillHint] : null,
                cursorColor: p.focusBorder,
                cursorWidth: 2,
                cursorHeight: 24,
                style: AppTypography.asMono(
                  TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: success
                        ? p.success
                        : error
                        ? p.danger
                        : p.ink,
                  ),
                ),
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: widget.onChanged,
              ),
              // Focus marker: a short accent bar instead of a border.
              Positioned(
                bottom: 9,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: focused || success || error ? 18 : 0,
                  height: 3,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(NexusRadius.xs),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
