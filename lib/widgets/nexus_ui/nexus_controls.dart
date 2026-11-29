import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_glass.dart';
import 'nexus_motion.dart';
import 'nexus_palette.dart';
import 'nexus_theme_controller.dart';
import '../../l10n/l10n.dart';

enum NexusButtonTone { primary, danger, soft }

/// Full-width 52 px button: maroon "tinted glass" with light inside it,
/// springy press, and a cross-fade into a spinner while [loading].
class NexusButton extends StatelessWidget {
  const NexusButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.loading = false,
    this.tone = NexusButtonTone.primary,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool loading;
  final NexusButtonTone tone;

  /// 40 px pill-ish variant (e.g. "Resend code").
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final enabled = onPressed != null && !loading;
    final List<Color> fill;
    final Color fg;
    final Color glow;
    switch (tone) {
      case NexusButtonTone.primary:
        fill = [p.primaryTop, p.primary, p.primaryBottom];
        fg = Colors.white;
        glow = p.primary.withValues(alpha: .32);
      case NexusButtonTone.danger:
        fill = [
          Color.lerp(p.danger, Colors.white, .12)!,
          p.isDark ? const Color(0xFFE5484D) : p.danger,
          Color.lerp(p.danger, Colors.black, .18)!,
        ];
        fg = Colors.white;
        glow = p.danger.withValues(alpha: .3);
      case NexusButtonTone.soft:
        fill = [p.soft, p.soft, p.soft];
        fg = p.softInk;
        glow = Colors.transparent;
    }
    final radius = BorderRadius.circular(compact ? 14 : 18);
    final height = compact ? 40.0 : 52.0;

    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween<double>(begin: .85, end: 1).animate(a),
          child: child,
        ),
      ),
      child: loading
          ? SizedBox(
              key: const ValueKey('loading'),
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: fg),
            )
          : Row(
              key: const ValueKey('label'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: compact ? 16 : 19, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 13 : 15,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 8),
                  Icon(trailingIcon, size: compact ? 16 : 19, color: fg),
                ],
              ],
            ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: loading ? '$label, loading' : null,
      child: PressScale(
        enabled: enabled,
        pressedScale: .96,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: onPressed == null && !loading ? .6 : 1,
          child: LoopAnimation(
            // Never animates: the glow rests at the middle of what used to
            // be a 2.8 s "breathing" loop (t = 0 gives b = .5 below). The
            // loop redrew the button, and the blurred backdrop behind it,
            // ~45 times a second on every screen with a primary button,
            // with nothing else happening (measured: Tasks 46 fps idle).
            active: false,
            duration: const Duration(milliseconds: 2800),
            // breathing glow under the button
            builder: (context, t, child) {
              final b = enabled && tone != NexusButtonTone.soft
                  ? (math.sin(t * 2 * math.pi) + 1) / 2
                  : 0.0;
              return Container(
                height: height,
                width: compact ? null : double.infinity,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: fill,
                    stops: const [0, .6, 1],
                  ),
                  boxShadow: [
                    if (tone != NexusButtonTone.soft)
                      BoxShadow(
                        color: glow.withValues(
                          alpha: (glow.a * (0.75 + 0.55 * b)).clamp(0.0, 1.0),
                        ),
                        blurRadius: 20 + 12 * b,
                        offset: Offset(0, 9 + 3 * b),
                      ),
                  ],
                ),
                child: child,
              );
            },
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: enabled ? onPressed : null,
                splashColor: Colors.white.withValues(alpha: .12),
                highlightColor: Colors.transparent,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // light caught inside the glass (top edge)
                    if (tone != NexusButtonTone.soft)
                      Positioned(
                        left: 14,
                        right: 14,
                        top: 0,
                        height: 1.5,
                        child: ColoredBox(
                          color: Colors.white.withValues(alpha: .42),
                        ),
                      ),
                    // light sweeping across the glass every few seconds
                    if (enabled && tone != NexusButtonTone.soft)
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: radius,
                          child: const SheenSweep(
                            duration: Duration(milliseconds: 10000),
                            delay: Duration(milliseconds: 1500),
                            opacity: .28,
                            sweepPortion: .15,
                          ),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 14 : 20,
                      ),
                      child: content,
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

/// 46 px glass icon button (back button, theme switch).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.iconColor,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        child: PressScale(
          enabled: onPressed != null,
          pressedScale: .9,
          child: SizedBox(
            width: 46,
            height: 46,
            child: GlassSurface(
              radius: 16,
              padding: EdgeInsets.zero,
              blurSigma: 10,
              shadow: false,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onPressed,
                  child: Center(
                    child: IconTheme(
                      data: IconThemeData(color: iconColor ?? p.ink, size: 20),
                      child: icon,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Back button used at the top of the secondary auth screens.
class NexusBackButton extends StatelessWidget {
  const NexusBackButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: const Icon(Icons.chevron_left_rounded, size: 26),
      tooltip: context.l10n.back,
      onPressed: onPressed,
    );
  }
}

/// Moon / sun switch. The icons swap with a spin, and the whole palette
/// cross-fades (see NexusBackdrop).
class NexusThemeToggle extends StatelessWidget {
  const NexusThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) => GlassIconButton(
        tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
        iconColor: p.isDark ? const Color(0xFFF7B6C4) : p.primary,
        onPressed: () {
          HapticFeedback.selectionClick();
          NexusThemeController.instance.toggle();
        },
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 520),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, a) => RotationTransition(
            turns: Tween<double>(begin: -.35, end: 0).animate(a),
            child: ScaleTransition(
              scale: a,
              child: FadeTransition(opacity: a, child: child),
            ),
          ),
          child: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            key: ValueKey(isDark),
          ),
        ),
      ),
    );
  }
}

/// Over-line label ("UNIVERSITY EMAIL").
class NexusFieldLabel extends StatelessWidget {
  const NexusFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text.toUpperCase(), style: NexusText.over(NexusScope.of(context)));
  }
}

/// 54 px input with leading icon. Focus grows a 2 px maroon border and
/// brightens the fill; [errorText] turns it red and shows the message.
class NexusTextField extends StatefulWidget {
  const NexusTextField({
    super.key,
    required this.controller,
    required this.icon,
    this.hintText,
    this.errorText,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final IconData icon;
  final String? hintText;
  final String? errorText;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<NexusTextField> createState() => _NexusTextFieldState();
}

class _NexusTextFieldState extends State<NexusTextField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final focused = _focus.hasFocus;
    final hasError = widget.errorText != null;
    final borderColor = hasError
        ? p.danger
        : focused
            ? p.focusBorder
            : p.inputBorder;
    final iconColor = hasError
        ? p.danger
        : focused
            ? p.accent
            : p.ink3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: focused ? p.inputFocusFill : p.inputFill,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: borderColor,
                  width: focused || hasError ? 2 : 1,
                ),
                boxShadow: focused && !hasError
                    ? [
                        BoxShadow(
                          color: p.focusBorder.withValues(alpha: .14),
                          blurRadius: 0,
                          spreadRadius: 4,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 20, color: iconColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      enabled: widget.enabled,
                      keyboardType: widget.keyboardType,
                      textInputAction: widget.textInputAction,
                      autofillHints: widget.autofillHints,
                      autocorrect: false,
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmitted,
                      cursorColor: p.focusBorder,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: p.ink,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: p.ink3.withValues(alpha: .8),
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        NexusFeedbackText(text: widget.errorText),
      ],
    );
  }
}

/// Animated red helper line under a field (appears / disappears smoothly).
class NexusFeedbackText extends StatelessWidget {
  const NexusFeedbackText({super.key, required this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: text == null
            ? const SizedBox(width: double.infinity, key: ValueKey('none'))
            : Padding(
                key: ValueKey(text),
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  text!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.danger,
                  ),
                ),
              ),
      ),
    );
  }
}

enum NexusStatusKind { error, success }

/// Rounded status banner that pops in (API errors, success messages).
class NexusStatusBanner extends StatelessWidget {
  const NexusStatusBanner({super.key, required this.message, required this.kind});

  final String? message;
  final NexusStatusKind kind;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final isError = kind == NexusStatusKind.error;
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween<double>(begin: .92, end: 1).animate(a),
            child: child,
          ),
        ),
        child: message == null
            ? const SizedBox(width: double.infinity, key: ValueKey('none'))
            : Container(
                key: ValueKey(message),
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isError ? p.dangerSoft : p.successSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 17,
                      color: isError ? p.danger : p.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        message!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isError ? p.danger : p.success,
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

/// Two-line headline, second line in the accent colour
/// ("Welcome / back.", "Verify your / email.").
class NexusHeadline extends StatelessWidget {
  const NexusHeadline({
    super.key,
    required this.first,
    required this.second,
    this.size = 34,
    this.secondColor,
  });

  final String first;
  final String second;
  final double size;
  final Color? secondColor;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final style = NexusText.big(p, size: size);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(first, style: style),
        ShimmerText(second, style: style, color: secondColor ?? p.accent),
      ],
    );
  }
}

/// Small glass chip with the address the code was sent to.
class NexusDestinationChip extends StatelessWidget {
  const NexusDestinationChip({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      radius: 12,
      blurSigma: 10,
      shadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? Icons.mail_outline_rounded, size: 16, color: p.accent),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: NexusText.strong(p),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Help & Support · Privacy Policy" footer with the shield mark.
class NexusAuthFooter extends StatelessWidget {
  const NexusAuthFooter({super.key, this.onHelp, this.onPrivacy});

  final VoidCallback? onHelp;
  final VoidCallback? onPrivacy;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final style = NexusText.cap(p);
    Widget link(String text, VoidCallback? onTap) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap ?? () {},
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Text(text, style: style),
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.verified_user_outlined, size: 14, color: p.ink3),
        const SizedBox(width: 4),
        link('Help & Support', onHelp),
        Text('·', style: style),
        link('Privacy Policy', onPrivacy),
      ],
    );
  }
}
