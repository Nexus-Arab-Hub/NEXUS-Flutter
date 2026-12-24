import 'package:flutter/material.dart';

import 'nexus_auth_layout.dart';
import 'nexus_controls.dart';
import 'nexus_glass.dart';
import 'nexus_otp_field.dart';
import 'nexus_palette.dart';
import '../../l10n/l10n.dart';
import 'nexus_tokens.dart';

/// Presentation shared by the three code screens (verify email, confirm
/// restore, confirm deletion). It owns no logic: each screen passes its own
/// controllers, focus nodes, timer state and callbacks.
class NexusOtpPage extends StatelessWidget {
  const NexusOtpPage({
    super.key,
    required this.titleFirst,
    required this.titleSecond,
    required this.destination,
    required this.controllers,
    required this.focusNodes,
    required this.onOtpChanged,
    required this.isLoading,
    required this.onBack,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    required this.remainingSeconds,
    required this.formattedTime,
    required this.onResend,
    this.danger = false,
    this.warning,
    this.validationError,
    this.apiError,
    this.otpState = OtpVisualState.normal,
    this.shakeTrigger = 0,
    this.showFooter = true,
    this.onOtpCompleted,
    this.autofillHint,
    this.onPasteCode,
    this.isResending = false,
    this.infoMessage,
  });

  /// Called when the boxes hold a complete code (auto-submit); screens
  /// that must not act without an explicit tap leave it null.
  final ValueChanged<String>? onOtpCompleted;

  /// A new code is being requested: the resend button shows progress and
  /// can't be pressed again.
  final bool isResending;

  /// A positive status line (e.g. "A new code was sent").
  final String? infoMessage;

  final String titleFirst;
  final String titleSecond;
  final String destination;

  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final void Function(String value, int index) onOtpChanged;
  final String? autofillHint;
  final VoidCallback? onPasteCode;

  final bool isLoading;
  final VoidCallback onBack;

  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback onAction;

  final int remainingSeconds;
  final String formattedTime;
  final VoidCallback onResend;

  /// Red headline accent + red action button (account deletion).
  final bool danger;

  /// Optional warning banner under the headline.
  final String? warning;

  final String? validationError;
  final String? apiError;
  final OtpVisualState otpState;
  final int shakeTrigger;
  final bool showFooter;

  @override
  Widget build(BuildContext context) {
    return NexusAuthLayout(
      topPadding: 16,
      showFooter: showFooter,
      children: [
        RiseIn(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: NexusBackButton(onPressed: isLoading ? null : onBack),
          ),
        ),
        RiseIn(
          delay: const Duration(milliseconds: 100),
          child: Builder(
            builder: (context) {
              final p = NexusScope.of(context);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NexusHeadline(
                    first: titleFirst,
                    second: titleSecond,
                    secondColor: danger ? p.danger : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    context.l10n.enterThe6DigitVerificationCode,
                    style: NexusText.body(p),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: NexusDestinationChip(
                      text: destination,
                      icon: destination.contains('@')
                          ? Icons.mail_outline_rounded
                          : Icons.phone_iphone_rounded,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (warning != null)
          RiseIn(
            delay: const Duration(milliseconds: 150),
            child: _WarningBanner(text: warning!),
          ),
        RiseIn(
          delay: const Duration(milliseconds: 150),
          child: GlassSurface(
            sheen: true,
            sheenDelay: const Duration(milliseconds: 1200),
            interactive: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (onPasteCode == null)
                  NexusFieldLabel(context.l10n.verificationCode)
                else
                  Row(
                    children: [
                      Expanded(
                        child: NexusFieldLabel(context.l10n.verificationCode),
                      ),
                      const SizedBox(width: 8),
                      NexusButton(
                        label: context.l10n.pasteCode,
                        leadingIcon: Icons.content_paste_rounded,
                        tone: NexusButtonTone.danger,
                        compact: true,
                        onPressed: onPasteCode,
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                NexusOtpField(
                  controllers: controllers,
                  focusNodes: focusNodes,
                  onChanged: onOtpChanged,
                  onCompleted: onOtpCompleted,
                  autofillHint: autofillHint,
                  // Read-only rather than disabled while verifying: input
                  // is ignored but the keyboard doesn't close and reopen.
                  readOnly: isLoading,
                  state: otpState,
                  shakeTrigger: shakeTrigger,
                ),
                NexusFeedbackText(text: validationError),
                const SizedBox(height: 4),
                NexusStatusBanner(
                  message: infoMessage,
                  kind: NexusStatusKind.success,
                ),
                NexusStatusBanner(
                  message: apiError,
                  kind: NexusStatusKind.error,
                ),
                const SizedBox(height: 12),
                NexusButton(
                  label: actionLabel,
                  leadingIcon: actionIcon,
                  tone: danger
                      ? NexusButtonTone.danger
                      : NexusButtonTone.primary,
                  loading: isLoading,
                  onPressed: isLoading ? null : onAction,
                ),
              ],
            ),
          ),
        ),
        RiseIn(
          delay: const Duration(milliseconds: 200),
          child: _ResendRow(
            remainingSeconds: remainingSeconds,
            formattedTime: formattedTime,
            resending: isResending,
            onResend: isLoading || isResending ? null : onResend,
          ),
        ),
      ],
    );
  }
}

class _ResendRow extends StatelessWidget {
  const _ResendRow({
    required this.remainingSeconds,
    required this.formattedTime,
    required this.onResend,
    this.resending = false,
  });

  final int remainingSeconds;
  final String formattedTime;
  final VoidCallback? onResend;
  final bool resending;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final waiting = remainingSeconds > 0;
    return Column(
      children: [
        Text(context.l10n.didNotReceiveCode, style: NexusText.small(p)),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(
              scale: Tween<double>(begin: .9, end: 1).animate(a),
              child: child,
            ),
          ),
          child: waiting
              ? Row(
                  key: const ValueKey('waiting'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule_rounded, size: 16, color: p.ink3),
                    const SizedBox(width: 8),
                    Text(
                      context.l10n.resendCodeIn(formattedTime),
                      style: NexusText.small(
                        p,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                )
              : NexusButton(
                  key: const ValueKey('resend'),
                  label: context.l10n.resendCode,
                  leadingIcon: Icons.refresh_rounded,
                  tone: NexusButtonTone.soft,
                  compact: true,
                  loading: resending,
                  onPressed: onResend,
                ),
        ),
      ],
    );
  }
}

class _WarningBanner extends StatefulWidget {
  const _WarningBanner({required this.text});

  final String text;

  @override
  State<_WarningBanner> createState() => _WarningBannerState();
}

class _WarningBannerState extends State<_WarningBanner>
    with SingleTickerProviderStateMixin {
  // The warning icon wiggles gently (2.4 s loop in the design).
  late final AnimationController _wiggle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _wiggle.stop();
    } else if (!_wiggle.isAnimating) {
      _wiggle.repeat();
    }
  }

  @override
  void dispose() {
    _wiggle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.dangerSoft,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(color: p.danger.withValues(alpha: .3)),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _wiggle,
            builder: (context, child) {
              final t = _wiggle.value;
              // 0 → -8° → +8° → 0 over the loop.
              final angle = t < .25
                  ? -t / .25
                  : t < .75
                  ? -1 + (t - .25) / .25
                  : 1 - (t - .75) / .25;
              return Transform.rotate(angle: angle * 0.14, child: child);
            },
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: p.danger,
                borderRadius: BorderRadius.circular(NexusRadius.md),
              ),
              child: const Icon(
                Icons.warning_amber_rounded,
                size: 17,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.dangerInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
