import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_glass.dart';
import 'nexus_palette.dart';
import 'nexus_tokens.dart';
import '../../core/theme/app_typography.dart';
import 'nexus_theme_controller.dart';
import '../../l10n/l10n.dart';
import '../../utils/text_direction.dart';

enum NexusButtonTone { primary, danger, soft }

/// Full-width 52 px pill button (44 px [compact], padded to a 48 px touch
/// area): solid burgundy primary, solid red danger or tonal soft;
/// cross-fades into a spinner while [loading].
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

  /// 44 px variant that hugs its label (e.g. "Resend code").
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final enabled = onPressed != null && !loading;
    final Color fill;
    final Color fg;
    switch (tone) {
      case NexusButtonTone.primary:
        fill = p.primary;
        fg = Colors.white;
      case NexusButtonTone.danger:
        fill = p.isDark ? const Color(0xFFD93B3B) : p.danger;
        fg = Colors.white;
      case NexusButtonTone.soft:
        fill = p.soft;
        fg = p.softInk;
    }
    final disabled = onPressed == null && !loading;
    final Color fillNow = disabled ? p.glassBorder : fill;
    final Color fgNow = disabled ? p.ink3 : fg;
    final radius = BorderRadius.circular(NexusRadius.full);
    final height = compact ? NexusSize.buttonCompact : NexusSize.button;

    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: loading
          ? SizedBox(
              key: const ValueKey('loading'),
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: fgNow),
            )
          : Row(
              key: const ValueKey('label'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: compact ? 18 : 20, color: fgNow),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTypography.sansFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: fgNow,
                    ),
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 8),
                  Icon(trailingIcon, size: compact ? 18 : 20, color: fgNow),
                ],
              ],
            ),
    );

    // Solid, flat fill (docs/ux-redesign): no gradient, glow or sheen. The
    // only motion is the press feedback and the label/spinner swap.
    final core = PressScale(
      enabled: enabled,
      pressedScale: .97,
      // Disabled reads as a muted fill, not a faded copy of the live one.
      child: AnimatedContainer(
        duration: NexusMotion.quick,
        child: Material(
          color: fillNow,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: enabled ? onPressed : null,
            splashColor: fg.withValues(alpha: .12),
            highlightColor: fg.withValues(alpha: .06),
            child: SizedBox(
              height: height,
              width: compact ? null : double.infinity,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 24),
                child: Center(widthFactor: 1, child: content),
              ),
            ),
          ),
        ),
      ),
    );
    // The compact look is 44 px; the band around it still takes the tap, so
    // the touch area (and the screen-reader focus box) is Android's 48 px
    // minimum.
    return Semantics(
      button: true,
      enabled: enabled,
      label: loading ? '$label, loading' : null,
      child: compact
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: enabled ? onPressed : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: core,
              ),
            )
          : core,
    );
  }
}

/// 48 px round outlined icon button (back, notifications, theme): one
/// shape for every header action, matching the round avatars and the
/// conversation header's pills, at Android's minimum touch size.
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
          pressedScale: .94,
          // One header-action style (round 7): a flat surface circle with a
          // hairline, no shadow or glass.
          child: SizedBox(
            width: NexusSize.target,
            height: NexusSize.target,
            child: Material(
              color: p.glassTop,
              shape: CircleBorder(side: BorderSide(color: p.glassBorder)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: Center(
                  child: IconTheme(
                    data: IconThemeData(
                      color: iconColor ?? p.ink,
                      size: NexusSize.icon,
                    ),
                    child: icon,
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
        tooltip: isDark
            ? context.l10n.switchToLightMode
            : context.l10n.switchToDarkMode,
        iconColor: p.isDark ? p.softInk : p.primary,
        onPressed: () {
          HapticFeedback.selectionClick();
          NexusThemeController.instance.toggle();
        },
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            key: ValueKey(isDark),
          ),
        ),
      ),
    );
  }
}

/// Field label above an input (sentence case: "University email").
class NexusFieldLabel extends StatelessWidget {
  const NexusFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: NexusText.over(NexusScope.of(context)));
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
          borderRadius: BorderRadius.circular(NexusRadius.md),
          child: Builder(
            builder: (context) => Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: focused ? p.inputFocusFill : p.inputFill,
                borderRadius: BorderRadius.circular(NexusRadius.md),
                border: Border.all(
                  color: borderColor,
                  width: focused || hasError ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 20, color: iconColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TypingDirection(
                      controller: widget.controller,
                      builder: (_, typingDirection) => TextField(
                        textDirection: typingDirection,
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
      alignment: AlignmentDirectional.topStart,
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
  const NexusStatusBanner({
    super.key,
    required this.message,
    required this.kind,
  });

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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isError ? p.dangerSoft : p.successSoft,
                  borderRadius: BorderRadius.circular(NexusRadius.md),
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

/// Page headline in the display serif, one localized phrase
/// ("Welcome back", "Check your email"). [second] is optional and joined
/// with a space; nothing shimmers or changes colour mid-phrase, so the
/// headline reads the same in Arabic and English.
class NexusHeadline extends StatelessWidget {
  const NexusHeadline({
    super.key,
    required this.first,
    this.second = '',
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
    final text = second.trim().isEmpty ? first : '$first $second';
    return Semantics(
      header: true,
      child: Text(text, style: NexusText.big(p, size: size)),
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

/// "How sign-in works": the auth screens' help (H10). Opens a short sheet
/// with the concrete steps, reachable where the flow starts. (It replaced
/// "Help & Support · Privacy Policy" links that went nowhere.)
class NexusAuthFooter extends StatelessWidget {
  const NexusAuthFooter({super.key});

  static Future<void> showHelp(BuildContext context) {
    final l10n = context.l10n;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final p = NexusScope.of(context);
        Widget step(int n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.soft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$n',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.softInk,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: NexusText.body(p))),
            ],
          ),
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(l10n.howSignInWorks, style: NexusText.title(p)),
                ),
                const SizedBox(height: 16),
                step(1, l10n.signInHelpStep1),
                step(2, l10n.signInHelpStep2),
                step(3, l10n.signInHelpStep3),
                Text(l10n.signInHelpNoEmail, style: NexusText.small(p)),
                const SizedBox(height: 20),
                NexusButton(
                  label: l10n.gotIt,
                  tone: NexusButtonTone.soft,
                  onPressed: () => Navigator.pop(sheetContext),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Center(
      child: TextButton.icon(
        onPressed: () => showHelp(context),
        style: TextButton.styleFrom(
          foregroundColor: p.ink2,
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(Icons.help_outline_rounded, size: 18, color: p.ink3),
        label: Text(
          context.l10n.howSignInWorks,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
