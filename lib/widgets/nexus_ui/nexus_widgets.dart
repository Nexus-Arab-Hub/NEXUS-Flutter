import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'nexus_backdrop.dart';
import 'nexus_controls.dart';
import 'nexus_glass.dart';
import 'nexus_motion.dart';
import 'nexus_kit.dart';
import 'nexus_palette.dart';
import 'nexus_theme_controller.dart';
import 'nexus_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/l10n.dart';
import '../../utils/text_direction.dart';

/// Avatar wrapped in a slowly spinning conic ring
/// (pink → amber → blue → maroon), as in the design's header.
class NexusAvatarRing extends StatelessWidget {
  const NexusAvatarRing({
    super.key,
    required this.child,
    required this.size,
    this.ringWidth = 3,
    this.duration = const Duration(seconds: 6),
    this.spin = true,
  });

  final Widget child;
  final double size;
  final double ringWidth;
  final Duration duration;

  /// False draws the ring still, with no layer of its own: for many rings
  /// on screen at once (list rows), where a spinning layer per row keeps
  /// the GPU busy every frame.
  final bool spin;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    // A quiet hairline ring (docs/ux-redesign, V5): the photo is the
    // content; the old spinning rainbow sweep drew the eye away from it.
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: p.glassBorder, width: 1),
        ),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: ClipOval(child: child),
        ),
      ),
    );
  }
}

/// The ring's conic gradient, turned by a painter that repaints from the
/// animation directly (no widget rebuild per frame). Stops at rest with
/// reduced motion; pauses with its tab (TickerMode) like other loops.
class _SpinningSweep extends StatefulWidget {
  const _SpinningSweep({required this.duration, required this.colors});

  final Duration duration;
  final List<Color> colors;

  @override
  State<_SpinningSweep> createState() => _SpinningSweepState();
}

class _SpinningSweepState extends State<_SpinningSweep>
    with SingleTickerProviderStateMixin {
  /// One turn (at most 3 s) when the ring appears, then it rests. A ring
  /// that spun forever made every frame re-render the whole screen: the
  /// Home header alone kept the GPU ~94% busy while nothing happened.
  late final AnimationController _turns = AnimationController(
    vsync: this,
    duration: widget.duration > const Duration(seconds: 3)
        ? const Duration(seconds: 3)
        : widget.duration,
  );
  late final Animation<double> _eased = CurvedAnimation(
    parent: _turns,
    curve: Curves.easeOutCubic,
  );
  bool _turned = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _turns
        ..stop()
        ..value = 0;
    } else if (!_turned && kNexusDecorativeMotion) {
      _turned = true;
      _turns.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _SweepPainter(_eased, widget.colors));
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter(this.turns, this.colors) : super(repaint: turns);

  final Animation<double> turns;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = SweepGradient(
        colors: colors,
        transform: GradientRotation(turns.value * 2 * math.pi),
      ).createShader(rect);
    canvas.drawOval(rect, paint);
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.turns != turns || old.colors != colors;
}

/// Glass icon button with an optional pinging badge dot (notifications).
class NexusBadgeIconButton extends StatelessWidget {
  const NexusBadgeIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.showBadge = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GlassIconButton(
          icon: Icon(icon, size: 22),
          tooltip: tooltip,
          onPressed: onPressed,
        ),
        if (showBadge)
          PositionedDirectional(
            top: 10,
            end: 11,
            child: IgnorePointer(
              child: SizedBox(
                width: 9,
                height: 9,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.isDark ? p.accent : p.primary,
                        border: Border.all(color: p.glassTop, width: 1.5),
                      ),
                      child: const SizedBox(width: 9, height: 9),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Upcoming deadlines ............ View all"
class NexusSectionHeader extends StatelessWidget {
  const NexusSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final hasAction = actionLabel != null && onAction != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Expanded(
            // Announced as a heading, so screen-reader users can jump
            // between sections (A2).
            child: Semantics(
              header: true,
              child: ContentText(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: p.ink,
                ),
              ),
            ),
          ),
          // No action without a handler: a label that does nothing is a
          // dead link (N1).
          if (hasAction)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: p.accent,
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.padded,
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Integer that counts up from 0 when it first appears (stats, counters).
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    required this.style,
    this.format,
    this.duration = const Duration(milliseconds: 1100),
  });

  final int value;
  final TextStyle style;
  final String Function(int value)? format;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      return Text(format?.call(value) ?? '$value', style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        final n = v.round();
        return Text(format?.call(n) ?? '$n', style: style);
      },
    );
  }
}

/// Coloured rounded tile holding an icon.
class NexusIconTile extends StatelessWidget {
  const NexusIconTile({
    super.key,
    required this.icon,
    required this.background,
    required this.foreground,
    this.size = 42,
    this.radius = 14,
    this.iconSize = 20,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(radius),
      ),
      // Flat tile: the old 1 px white "rim light" along the top edge read
      // as a stray line, most of all in dark mode.
      child: Center(
        child: Icon(icon, size: iconSize, color: foreground),
      ),
    );
  }
}

/// Glass row used for settings / actions (icon tile, title, subtitle,
/// trailing widget). Springs on press.
class NexusActionRow extends StatelessWidget {
  const NexusActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.danger = false,
    this.loading = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final tileBg = danger ? p.dangerSoft : p.soft;
    final tileFg = danger ? p.danger : p.softInk;
    // Inside a NexusListGroup the row is a flat list item: plain ripple.
    final grouped = NexusGroupedScope.isGrouped(context);
    return PressScale(
      enabled: onTap != null && !loading && !grouped,
      pressedScale: .97,
      child: GlassSurface(
        flatInGroup: true,
        radius: 20,
        padding: EdgeInsets.zero,
        tint: danger ? p.dangerSoft.withValues(alpha: .35) : null,
        interactive: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(grouped ? 0 : 20),
            onTap: loading ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  NexusIconTile(
                    icon: icon,
                    background: tileBg,
                    foreground: tileFg,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ContentText(
                          title,
                          style: NexusText.strong(
                            p,
                          ).copyWith(color: danger ? p.danger : p.ink),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: NexusText.cap(p)),
                        ],
                      ],
                    ),
                  ),
                  if (loading)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: danger ? p.danger : p.primary,
                      ),
                    )
                  else
                    trailing ??
                        Icon(
                          Icons.chevron_right_rounded,
                          color: p.ink3,
                          size: 22,
                        ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS-style switch in the brand colours with a springy knob.
class NexusSwitch extends StatelessWidget {
  const NexusSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      toggled: value,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Container(
          width: 52,
          height: 32,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            color: value
                ? p.primary
                : (p.isDark
                      ? Colors.white.withValues(alpha: .18)
                      : p.inputBorder),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            // On = toward the end edge (left in Arabic), as platform
            // switches do.
            alignment: value
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Color(0xFFF4F1F3)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .2),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dark-mode row wired to [NexusThemeController].
class NexusDarkModeRow extends StatelessWidget {
  const NexusDarkModeRow({super.key});

  static String labelOf(BuildContext context, NexusThemeMode mode) =>
      switch (mode) {
        NexusThemeMode.system => context.l10n.appearanceSystem,
        NexusThemeMode.light => context.l10n.appearanceLight,
        NexusThemeMode.dark => context.l10n.appearanceDark,
      };

  Future<void> _choose(BuildContext context) async {
    final l10n = context.l10n;
    final choice = await showNexusActionSheet<NexusThemeMode>(
      context,
      title: l10n.appearance,
      actions: [
        NexusSheetAction(
          value: NexusThemeMode.system,
          icon: Icons.phone_android_rounded,
          label: l10n.appearanceSystem,
          caption: l10n.appearanceSystemCaption,
          tone: NexusTone.neutral,
        ),
        NexusSheetAction(
          value: NexusThemeMode.light,
          icon: Icons.light_mode_outlined,
          label: l10n.appearanceLight,
          tone: NexusTone.neutral,
        ),
        NexusSheetAction(
          value: NexusThemeMode.dark,
          icon: Icons.dark_mode_outlined,
          label: l10n.appearanceDark,
          tone: NexusTone.neutral,
        ),
      ],
    );
    if (choice != null) await NexusThemeController.instance.setMode(choice);
  }

  /// Appearance: same as the phone (default), light or dark. One place to
  /// change it, like Language right below it.
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<NexusThemeMode>(
      valueListenable: NexusThemeController.instance.mode,
      builder: (context, mode, _) => NexusActionRow(
        icon: Icons.contrast_rounded,
        title: context.l10n.appearance,
        subtitle: labelOf(context, mode),
        onTap: () => _choose(context),
      ),
    );
  }
}

/// Glass confirm dialog that scales in over a blurred scrim.
/// Returns true when the user confirms.
Future<bool?> showNexusConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required IconData icon,
  String? cancelLabel,
  bool danger = false,
}) {
  final palette = NexusScope.of(context);
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black.withValues(alpha: palette.isDark ? .5 : .22),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (dialogContext, _, _) {
      return NexusScope(
        palette: palette,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Material(
                type: MaterialType.transparency,
                child: GlassSurface(
                  radius: 28,
                  padding: const EdgeInsets.all(22),
                  blurSigma: 24,
                  tint: palette.isDark
                      ? const Color(0xCC1C1018)
                      : Colors.white.withValues(alpha: .7),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NexusIconTile(
                        icon: icon,
                        background: danger ? palette.danger : palette.primary,
                        foreground: Colors.white,
                        size: 56,
                        radius: 18,
                        iconSize: 26,
                      ),
                      const SizedBox(height: 14),
                      ContentText(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: NexusText.body(palette).copyWith(fontSize: 13),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: NexusButton(
                              label: cancelLabel ?? context.l10n.cancel,
                              tone: NexusButtonTone.soft,
                              onPressed: () =>
                                  Navigator.pop(dialogContext, false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: NexusButton(
                              label: confirmLabel,
                              tone: danger
                                  ? NexusButtonTone.danger
                                  : NexusButtonTone.primary,
                              onPressed: () =>
                                  Navigator.pop(dialogContext, true),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: .9, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Glass segmented control; the maroon highlight slides between tabs.
class NexusSegmentedTabs extends StatelessWidget {
  const NexusSegmentedTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.counts,
    this.hideZeroCounts = false,
    this.indicatorPosition,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final List<int>? counts;

  /// Leaves out a "0" (no unread chats is not worth a number).
  final bool hideZeroCounts;

  bool _showsCount(int i) =>
      counts != null &&
      i < counts!.length &&
      !(hideZeroCounts && counts![i] == 0);

  /// The viewport's current page, including fractional swipe progress.
  final double? indicatorPosition;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final followsViewport = indicatorPosition != null;
    final labelDuration = followsViewport
        ? Duration.zero
        : const Duration(milliseconds: 250);
    // Round 7: a sunk pill track with a burgundy pill thumb that slides
    // (and follows a swipe). The selected label is white on burgundy, the
    // others a calm ink-2; selection also reads by position.
    final base = DefaultTextStyle.of(context).style;
    const selectedInk = Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth / labels.length;
            // Large system text: one shared text scale for every segment,
            // the largest at which all of them fit (never below normal
            // size), so "Archived" isn't smaller than "Active" beside it.
            final scaler = MediaQuery.textScalerOf(context);
            var fit = scaler.scale(1);
            if (fit > 1) {
              double width(String text, double size) {
                final painter = TextPainter(
                  text: TextSpan(
                    text: text,
                    style: TextStyle(
                      fontFamily: AppTypography.sansFamily,
                      fontSize: size,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  textDirection: Directionality.of(context),
                  maxLines: 1,
                )..layout();
                final result = painter.width;
                painter.dispose();
                return result;
              }

              for (var i = 0; i < labels.length; i++) {
                // Natural (scale 1) width of the label, gap and count pill.
                var natural = width(labels[i], 14) + 8;
                if (_showsCount(i)) {
                  natural += 6 + 12 + width('${counts![i]}', 12);
                }
                final room = w / natural;
                if (room < fit) fit = room;
              }
              if (fit < 1) fit = 1;
            }
            final indicator = DecoratedBox(
              key: const ValueKey('segmented-tabs-indicator'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(NexusRadius.full),
                color: p.primary,
              ),
            );
            return SizedBox(
              // The thumb is 44 inside the 4 px track; each tab's touch area
              // is the control's full 52 px height.
              height: 52,
              child: Stack(
                children: [
                  if (followsViewport)
                    PositionedDirectional(
                      start: w * indicatorPosition!.clamp(0, labels.length - 1),
                      top: 4,
                      bottom: 4,
                      width: w,
                      child: indicator,
                    )
                  else
                    AnimatedPositionedDirectional(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      start: w * selected,
                      top: 4,
                      bottom: 4,
                      width: w,
                      child: indicator,
                    ),
                  MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(fit),
                    ),
                    child: Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == selected,
                            label: labels[i],
                            value: counts != null && i < counts!.length
                                ? context.l10n.itemsCount(counts![i])
                                : null,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onChanged(i),
                              child: ExcludeSemantics(
                                child: Center(
                                  // Large system text: the label and its
                                  // count shrink together to fit the
                                  // segment, rather than "Arch…".
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedDefaultTextStyle(
                                          duration: labelDuration,
                                          // The app's font, not the
                                          // platform default.
                                          style: base.copyWith(
                                            fontFamily:
                                                AppTypography.sansFamily,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: i == selected
                                                ? selectedInk
                                                : p.ink2,
                                          ),
                                          child: Text(
                                            labels[i],
                                            maxLines: 1,
                                          ),
                                        ),
                                      if (_showsCount(i)) ...[
                                        const SizedBox(width: 6),
                                        AnimatedContainer(
                                          duration: labelDuration,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: i == selected
                                                ? const Color(0x33FFFFFF)
                                                : p.glassTop,
                                            borderRadius: BorderRadius.circular(
                                              NexusRadius.full,
                                            ),
                                          ),
                                          child: Text(
                                            '${counts![i]}',
                                            style: TextStyle(
                                              fontFamily:
                                                  AppTypography.sansFamily,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: i == selected
                                                  ? Colors.white
                                                  : p.ink2,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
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
}

/// Glass search bar that opens a search screen when tapped.
class NexusSearchBar extends StatelessWidget {
  const NexusSearchBar({
    super.key,
    required this.hint,
    required this.onTap,
    this.query = '',
    this.onClear,
  });

  final String hint;
  final VoidCallback? onTap;

  /// Active query (shown instead of the hint, with a clear button).
  final String query;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final hasQuery = query.isNotEmpty;
    return PressScale(
      enabled: onTap != null,
      pressedScale: .98,
      child: GlassSurface(
        radius: 18,
        padding: EdgeInsets.zero,
        blurSigma: 12,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            onTap: onTap,
            child: SizedBox(
              height: 50,
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  Icon(Icons.search_rounded, size: 20, color: p.ink3),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hasQuery ? query : hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: hasQuery
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: hasQuery ? p.ink : p.ink3,
                      ),
                    ),
                  ),
                  if (hasQuery && onClear != null)
                    IconButton(
                      tooltip: context.l10n.clearSearch,
                      onPressed: onClear,
                      icon: Icon(Icons.close_rounded, size: 18, color: p.ink3),
                    )
                  else
                    const SizedBox(width: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's bottom sheet: full width, a title with a close button when
/// [title] is given. [builder] gets the sheet's context so it can
/// `Navigator.pop` it. With [scrollable] off, the content scrolls itself
/// (put its list in a Flexible); [padding] goes around the content.
Future<T?> showNexusSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool scrollable = true,
  EdgeInsets padding = const EdgeInsets.fromLTRB(20, 0, 20, 24),
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: NexusScope.of(context).isDark ? .5 : .22,
    ),
    builder: (sheetContext) {
      final content = Padding(
        padding: padding,
        child: Builder(builder: builder),
      );
      return NexusSheetFrame(
        scrollable: scrollable,
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: NexusSheetHeader(
                  title: title,
                  onClose: () => Navigator.pop(sheetContext),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (scrollable) content else Flexible(child: content),
          ],
        ),
      );
    },
  );
}

/// Saturated accent colours used for subject tiles (pink, blue, coral,
/// amber, slate, mint, maroon) — picked stably from a key such as an id.
const List<Color> nexusAccents = [
  Color(0xFFE0466A),
  Color(0xFF5B8DEF),
  Color(0xFFFF7A59),
  Color(0xFFF2A93B),
  Color(0xFF4F6D8F),
  Color(0xFF2F9E6B),
  Color(0xFF7A1426),
];

Color nexusAccentFor(String key) {
  if (key.isEmpty) return nexusAccents.first;
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return nexusAccents[h % nexusAccents.length];
}

/// "Machine Learning" -> "ML", "Algorithms & C++" -> "AC".
String nexusInitials(String text) {
  final words = text
      .split(RegExp(r'[\s\-_/·.]+'))
      .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]))
      .toList();
  if (words.isEmpty) return text.isEmpty ? '?' : text[0].toUpperCase();
  if (words.length == 1) {
    final w = words.first;
    return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}

/// Soft chip colours derived from an accent (tinted background, dark ink),
/// adapted for dark mode.
({Color bg, Color fg}) nexusChipColors(Color accent, NexusPalette p) {
  if (p.isDark) {
    return (
      bg: accent.withValues(alpha: .2),
      fg: Color.lerp(accent, Colors.white, .6)!,
    );
  }
  return (
    bg: Color.lerp(accent, Colors.white, .84)!,
    fg: Color.lerp(accent, Colors.black, .45)!,
  );
}

/// Rounded pill with optional icon.
class NexusChip extends StatelessWidget {
  const NexusChip({
    super.key,
    required this.label,
    required this.accent,
    this.icon,
    this.solid = false,
  });

  final String label;
  final Color accent;
  final IconData? icon;

  /// Solid accent background with white text.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusChipColors(accent, p);
    final bg = solid ? accent : c.bg;
    final fg = solid ? Colors.white : c.fg;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NexusRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Square subject tile with initials on an accent gradient.
class NexusInitialsTile extends StatelessWidget {
  const NexusInitialsTile({
    super.key,
    required this.text,
    required this.accent,
    this.size = 60,
    this.radius = 20,
  });

  final String text;
  final Color accent;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(accent, Colors.white, .12)!, accent],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: .3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          fontSize: size * .3,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Glass close (×) button used in sheets.
class NexusCloseButton extends StatelessWidget {
  const NexusCloseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: const Icon(Icons.close_rounded),
      tooltip: context.l10n.close,
      onPressed: onPressed,
    );
  }
}

/// Multi-line glass text area with focus ring (design `.area`).
class NexusTextArea extends StatefulWidget {
  const NexusTextArea({
    super.key,
    required this.controller,
    this.hintText,
    this.minLines = 3,
    this.maxLines = 5,
    this.onChanged,
  });

  final TextEditingController controller;
  final String? hintText;
  final int minLines;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  State<NexusTextArea> createState() => _NexusTextAreaState();
}

class _NexusTextAreaState extends State<NexusTextArea> {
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: focused ? p.inputFocusFill : p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(
          color: focused ? p.focusBorder : p.inputBorder,
          width: focused ? 2 : 1,
        ),
      ),
      child: TypingDirection(
        controller: widget.controller,
        builder: (_, typingDirection) => TextField(
          textDirection: typingDirection,
        controller: widget.controller,
        focusNode: _focus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        onChanged: widget.onChanged,
        cursorColor: p.focusBorder,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          height: 1.4,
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
      )),
    );
  }
}

/// Shell for a bottom sheet in the design: glass panel with handle,
/// optional keyboard inset, scrollable content.
class NexusSheetFrame extends StatelessWidget {
  const NexusSheetFrame({
    super.key,
    required this.child,
    this.scrollable = true,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 24),
  });

  final Widget child;

  /// Off when [child] has its own list; it then gets a bounded height.
  final bool scrollable;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    Widget framed(NexusPalette p) {
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: p.ink3.withValues(alpha: .3),
                borderRadius: BorderRadius.circular(NexusRadius.xs),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (scrollable) child else Flexible(child: child),
        ],
      );
      return scrollable
          ? SingleChildScrollView(padding: padding, child: content)
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .8,
              ),
              child: Padding(padding: padding, child: content),
            );
    }

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return NexusThemeScope(
      builder: (context, p) => Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(NexusRadius.xl)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: p.isDark
                      ? [
                          p.glassTop.withValues(alpha: .95),
                          p.ground.withValues(alpha: .95),
                        ]
                      : [
                          Colors.white.withValues(alpha: .94),
                          Colors.white.withValues(alpha: .88),
                        ],
                ),
                // The card hairline, not a white edge.
                border: Border(top: BorderSide(color: p.glassBorder)),
              ),
              child: SafeArea(
                top: false,
                child: Material(
                  type: MaterialType.transparency,
                  child: framed(p),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
