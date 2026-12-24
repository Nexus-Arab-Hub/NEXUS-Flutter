import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_backdrop.dart';
import 'nexus_controls.dart';
import 'nexus_glass.dart';
import 'nexus_palette.dart';
import 'nexus_tokens.dart';
import 'nexus_widgets.dart';
import '../../l10n/l10n.dart';
import '../../core/theme/app_typography.dart';
import '../../utils/text_direction.dart';

// =============================================================================
// Shared pieces for the workspace pages (tasks, submissions, announcements,
// members). Visual only: they take values and callbacks, never call an API.
// =============================================================================

/// Named chip tones from the design (`.c-maroon`, `.c-pink`, …).
enum NexusTone {
  maroon,
  pink,
  coral,
  amber,

  /// Academic gold, the brand's second colour: achievements only
  /// (graded work), so it keeps meaning something.
  gold,
  blue,
  mint,
  slate,
  neutral,
  danger,
  solid,
  hero,
}

/// Background / ink pair for a tone, light and dark (round 7 palette).
///
/// Status tones carry meaning: [NexusTone.danger] overdue, [NexusTone.amber]
/// due soon, [NexusTone.blue] open / information, [NexusTone.mint] done,
/// [NexusTone.gold] reviewed. The others are muted identity tones (people,
/// files). Every pair keeps its ink at 6.5:1 or better on its fill.
({Color bg, Color fg}) nexusToneColors(NexusTone tone, NexusPalette p) {
  final d = p.isDark;
  switch (tone) {
    case NexusTone.maroon:
      return (bg: p.soft, fg: p.softInk);
    case NexusTone.pink:
      return d
          ? (bg: const Color(0xFF3B1C21), fg: const Color(0xFFF3B9C3))
          : (bg: const Color(0xFFF7E4E7), fg: const Color(0xFF7A2333));
    case NexusTone.coral:
      return d
          ? (bg: const Color(0xFF3A2219), fg: const Color(0xFFF1BFA6))
          : (bg: const Color(0xFFF7E6DE), fg: const Color(0xFF7C3A1E));
    case NexusTone.amber:
      return (bg: p.warningSoft, fg: p.warningInk);
    case NexusTone.gold:
      return (bg: p.goldSoft, fg: p.goldInk);
    case NexusTone.blue:
      return (bg: p.infoSoft, fg: p.infoInk);
    case NexusTone.mint:
      return (bg: p.successSoft, fg: p.successInk);
    case NexusTone.slate:
      return d
          ? (bg: const Color(0xFF1A2633), fg: const Color(0xFFABC6E2))
          : (bg: const Color(0xFFE2EAF2), fg: const Color(0xFF2C4D6E));
    case NexusTone.neutral:
      return (bg: p.inputFill, fg: p.ink2);
    case NexusTone.danger:
      return (bg: p.dangerSoft, fg: p.dangerInk);
    case NexusTone.solid:
      return (bg: p.primary, fg: Colors.white);
    case NexusTone.hero:
      return (bg: const Color(0x29FFFFFF), fg: Colors.white);
  }
}

/// Solid tile colour for a tone and its ink: muted, so a tile never
/// outshouts the burgundy brand.
({Color bg, Color fg}) nexusToneSolid(NexusTone tone, NexusPalette p) {
  switch (tone) {
    case NexusTone.pink:
      return (bg: const Color(0xFFA5465A), fg: Colors.white);
    case NexusTone.coral:
      return (bg: const Color(0xFFA9553A), fg: Colors.white);
    case NexusTone.amber:
      return (bg: const Color(0xFFE0A93E), fg: const Color(0xFF2E1F00));
    case NexusTone.gold:
      return (bg: NexusPalette.goldMark, fg: const Color(0xFF2B1D00));
    case NexusTone.blue:
      return (bg: const Color(0xFF2C6CB0), fg: Colors.white);
    case NexusTone.mint:
      return (bg: const Color(0xFF2E7D57), fg: Colors.white);
    case NexusTone.slate:
      return (bg: const Color(0xFF4F6D8F), fg: Colors.white);
    case NexusTone.danger:
      return (bg: const Color(0xFFB3261E), fg: Colors.white);
    case NexusTone.maroon:
    case NexusTone.solid:
    case NexusTone.hero:
    case NexusTone.neutral:
      return (bg: p.primary, fg: Colors.white);
  }
}

/// Tones used to colour people / files stably from a key.
const List<NexusTone> nexusPersonTones = [
  NexusTone.maroon,
  NexusTone.coral,
  NexusTone.blue,
  NexusTone.amber,
  NexusTone.mint,
  NexusTone.pink,
];

NexusTone nexusToneFor(String key, [List<NexusTone> tones = nexusPersonTones]) {
  if (key.isEmpty) return tones.first;
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return tones[h % tones.length];
}

/// Tile tone + icon for a file name (pdf pink, images blue, sheets mint …).
({NexusTone tone, IconData icon}) nexusFileStyle(String name) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot < 0 ? '' : lower.substring(dot + 1);
  switch (ext) {
    case 'pdf':
      return (tone: NexusTone.pink, icon: Icons.picture_as_pdf_outlined);
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'gif':
    case 'webp':
    case 'heic':
      return (tone: NexusTone.blue, icon: Icons.image_outlined);
    case 'xls':
    case 'xlsx':
    case 'csv':
      return (tone: NexusTone.mint, icon: Icons.table_chart_outlined);
    case 'ppt':
    case 'pptx':
    case 'key':
      return (tone: NexusTone.coral, icon: Icons.slideshow_outlined);
    case 'doc':
    case 'docx':
    case 'txt':
    case 'md':
    case 'rtf':
      return (tone: NexusTone.slate, icon: Icons.description_outlined);
    case 'zip':
    case 'rar':
    case '7z':
      return (tone: NexusTone.amber, icon: Icons.folder_zip_outlined);
    case 'mp4':
    case 'mov':
    case 'mp3':
    case 'wav':
    case 'm4a':
      return (tone: NexusTone.maroon, icon: Icons.play_circle_outline);
    default:
      return (tone: NexusTone.amber, icon: Icons.insert_drive_file_outlined);
  }
}

/// Human file size ("1.2 MB"), empty when unknown.
String nexusFileSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// -----------------------------------------------------------------------------
// Chips, avatars, small labels
// -----------------------------------------------------------------------------

/// `.chip` with a named tone.
class NexusToneChip extends StatelessWidget {
  const NexusToneChip({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.small = false,
  });

  final String label;
  final NexusTone tone;
  final IconData? icon;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Container(
      height: small ? 22 : 28,
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 12),
      decoration: BoxDecoration(
        color: c.bg,
        // Pills (round 7): chips, buttons and the nav indicator share one
        // shape language.
        borderRadius: BorderRadius.circular(NexusRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: small ? 13 : 15, color: c.fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.asSans(
                TextStyle(
                  fontSize: small ? 12 : 13,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: c.fg,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.pts` — star + points on a soft maroon pill.
class NexusPointsChip extends StatelessWidget {
  const NexusPointsChip({super.key, required this.points, this.onHero = false});

  /// Shown as "10 points" / "١٠ درجات". The pill used to be a star icon
  /// with a bare number, which read as a rating.
  final int points;

  /// Amber pill used on top of the maroon hero.
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final bg = onHero ? const Color(0xFFF2A93B) : p.soft;
    final fg = onHero
        ? const Color(0xFF3D2603)
        : (p.isDark ? p.softInk : p.primary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(onHero ? 999 : 10),
      ),
      child: Text(
        context.l10n.pointsCount(points),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

/// `.av` — round initials avatar with a ground-coloured ring.
class NexusPersonAvatar extends StatelessWidget {
  const NexusPersonAvatar({
    super.key,
    required this.initials,
    required this.tone,
    this.size = 40,
    this.image,
  });

  final String initials;
  final NexusTone tone;
  final double size;

  /// Optional picture shown instead of the initials.
  final Widget? image;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.bg,
        shape: BoxShape.circle,
        border: Border.all(color: p.glassTop, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      // The alignment loosens the constraints, so an Image laid out on its
      // own took its natural shape: a non-square photo showed as a strip.
      // Expanded, BoxFit.cover crops it to fill the circle. The Container
      // clips to its outer edge, outside the border, which only trimmed the
      // corners of the inset square photo (a rounded square, not a circle);
      // ClipOval makes the photo itself round.
      child: image != null
          ? SizedBox.expand(child: ClipOval(child: image))
          : Text(
              initials,
              maxLines: 1,
              style: TextStyle(
                fontSize: size <= 30 ? 10 : 13,
                fontWeight: FontWeight.w700,
                color: c.fg,
              ),
            ),
    );
  }
}

/// `.stack` — overlapping small avatars.
class NexusAvatarStack extends StatelessWidget {
  const NexusAvatarStack({super.key, required this.people, this.size = 28});

  /// (initials, tone) pairs.
  final List<({String initials, NexusTone tone})> people;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();
    final step = size - 8;
    return SizedBox(
      width: step * (people.length - 1) + size,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < people.length; i++)
            // Stacks from the start edge, so faces overlap the right way in
            // Arabic too.
            PositionedDirectional(
              start: step * i,
              child: NexusPersonAvatar(
                initials: people[i].initials,
                tone: people[i].tone,
                size: size,
              ),
            ),
        ],
      ),
    );
  }
}

/// `.status` — tinted single-line state strip with an icon.
class NexusStatusStrip extends StatelessWidget {
  const NexusStatusStrip({
    super.key,
    required this.text,
    required this.tone,
    this.icon = Icons.schedule_rounded,
    this.center = false,
  });

  final String text;
  final NexusTone tone;
  final IconData icon;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(NexusRadius.md),
      ),
      child: Row(
        mainAxisAlignment: center
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: c.fg),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Larger banner (icon + title + caption) — e.g. "Graded / read-only".
class NexusInfoBanner extends StatelessWidget {
  const NexusInfoBanner({
    super.key,
    required this.title,
    required this.text,
    required this.tone,
    required this.icon,
  });

  final String title;
  final String text;
  final NexusTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: c.fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ContentText(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.fg,
                  ),
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.fg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `.over` section label, in sentence case (capitals mean nothing in
/// Arabic and read as dated in English).
class NexusOverLabel extends StatelessWidget {
  const NexusOverLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Text(
      text,
      style: NexusText.over(p).copyWith(color: color),
    );
  }
}

// -----------------------------------------------------------------------------
// Page chrome
// -----------------------------------------------------------------------------

/// Page shell: backdrop + safe area + a top row (back, title, trailing).
class NexusPage extends StatelessWidget {
  const NexusPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.onBack,
    this.trailing = const [],
    this.bottom,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> trailing;
  final Widget body;

  /// Pinned under the scrolling body (e.g. a comment composer).
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                child: RiseIn(
                  offsetY: 8,
                  child: NexusTopRow(
                    title: title,
                    subtitle: subtitle,
                    onBack: onBack ?? () => Navigator.maybePop(context),
                    trailing: trailing,
                  ),
                ),
              ),
              Expanded(child: body),
              ?bottom,
            ],
          ),
        ),
      ),
    );
  }
}

/// `.row` at the top of a page: back button, title + caption, actions.
class NexusTopRow extends StatelessWidget {
  const NexusTopRow({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
    this.trailing = const [],
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Row(
      children: [
        NexusBackButton(onPressed: onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ContentText(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NexusText.title(p),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NexusText.cap(p),
                ),
            ],
          ),
        ),
        for (final w in trailing) ...[const SizedBox(width: 10), w],
      ],
    );
  }
}

/// Big page heading ("Tasks") with subtitle and an optional action.
class NexusDisplayHeader extends StatelessWidget {
  const NexusDisplayHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
  });

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ContentText(
                title,
                style: AppTypography.asSerif(
                  TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.56,
                    height: 1.15,
                    color: p.ink,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: NexusText.small(p)),
              ],
            ],
          ),
        ),
        if (action != null) ...[const SizedBox(width: 12), action!],
      ],
    );
  }
}

/// Maroon `.ib-brand` icon button (create / send).
class NexusBrandIconButton extends StatelessWidget {
  const NexusBrandIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.loading = false,
    this.size = 46,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool loading;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final enabled = onPressed != null && !loading;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: enabled,
        label: tooltip,
        child: PressScale(
          enabled: enabled,
          pressedScale: .9,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: enabled || loading ? 1 : .5,
            child: GestureDetector(
              onTap: enabled ? onPressed : null,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * .35),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.primaryTop, p.primary, p.primaryBottom],
                    stops: const [0, .6, 1],
                  ),
                ),
                alignment: Alignment.center,
                child: loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(icon, size: 20, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small 38 px icon button: soft maroon (`.ib-soft`), danger or ghost.
class NexusSmallIconButton extends StatelessWidget {
  const NexusSmallIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.danger = false,
    this.ghost = false,
    this.loading = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool danger;
  final bool ghost;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = danger
        ? nexusToneColors(NexusTone.danger, p)
        : ghost
        ? (bg: Colors.transparent, fg: p.ink2)
        : (bg: p.soft, fg: p.isDark ? p.softInk : p.primary);
    final enabled = onPressed != null && !loading;
    return Tooltip(
      message: tooltip,
      child: PressScale(
        enabled: enabled,
        pressedScale: .88,
        // Glass like the iOS controls; danger and ghost stay as they were.
        child: _maybeGlass(
          glass: !danger && !ghost,
          tint: p.isDark
              ? p.accent.withValues(alpha: .10)
              : p.primary.withValues(alpha: .05),
          child: Material(
          color: danger || ghost ? c.bg : Colors.transparent,
          borderRadius: BorderRadius.circular(NexusRadius.full),
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              width: ghost ? 32 : 38,
              height: 38,
              child: Center(
                child: loading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.fg,
                        ),
                      )
                    : Icon(icon, size: 19, color: c.fg),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }

  static Widget _maybeGlass({
    required bool glass,
    required Color tint,
    required Widget child,
  }) =>
      glass ? LiquidGlass(radius: 13, tint: tint, child: child) : child;
}

/// Full-width glass button (`.btn-glass .btn-block`), e.g. "Load more".
class NexusGlassButton extends StatelessWidget {
  const NexusGlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final enabled = onPressed != null && !loading;
    return PressScale(
      enabled: enabled,
      child: GlassSurface(
        radius: 18,
        padding: EdgeInsets.zero,
        blurSigma: 12,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: 52,
              child: Center(
                child: loading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.primary,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 20, color: p.ink),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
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

/// White button on the maroon hero (`.btn-white`).
class NexusWhiteButton extends StatelessWidget {
  const NexusWhiteButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final enabled = onPressed != null && !loading;
    return PressScale(
      enabled: enabled,
      child: Material(
        color: Colors.white.withValues(alpha: enabled || loading ? 1 : .6),
        borderRadius: BorderRadius.circular(NexusRadius.full),
        child: InkWell(
          borderRadius: BorderRadius.circular(NexusRadius.full),
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            height: 52,
            child: Center(
              child: loading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.primary,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, size: 20, color: const Color(0xFF7A1426)),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF7A1426),
                          ),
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

/// Tiny tinted pill button (`.mini`): Download / Replace / Remove.
class NexusMiniButton extends StatelessWidget {
  const NexusMiniButton({
    super.key,
    required this.label,
    required this.icon,
    required this.tone,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final IconData icon;
  final NexusTone tone;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    final enabled = onPressed != null && !loading;
    return PressScale(
      enabled: enabled,
      child: Opacity(
        opacity: enabled || loading ? 1 : .55,
        child: Material(
          color: c.bg,
          borderRadius: BorderRadius.circular(NexusRadius.full),
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            onTap: enabled ? onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  loading
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: c.fg,
                          ),
                        )
                      : Icon(icon, size: 15, color: c.fg),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.fg,
                    ),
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

// -----------------------------------------------------------------------------
// Cards
// -----------------------------------------------------------------------------

/// Glass card with a 6 px coloured rail on the left (`.rail`).
class NexusRailCard extends StatelessWidget {
  const NexusRailCard({
    super.key,
    required this.rail,
    required this.child,
    this.highlighted = false,
  });

  final Color rail;
  final Widget child;

  /// Thin accent border (used for a task that was just changed).
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: 26,
      padding: EdgeInsets.zero,
      interactive: true,
      borderColor: highlighted ? rail.withValues(alpha: .7) : null,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: ColoredBox(color: rail),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 16),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Maroon glass hero (`.hero`).
class NexusHeroCard extends StatelessWidget {
  const NexusHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NexusRadius.xl),
        // Flat brand surface (no gradient or coloured glow); a deeper
        // burgundy in dark mode so it does not glare.
        color: p.hero,
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: child,
      ),
    );
  }
}

/// Text colour for captions on the hero (`.on-hero`).
const Color nexusOnHero = Color(0xFFF3C9D0);

/// Glass empty / info card with a tile, title and text.
class NexusEmptyCard extends StatelessWidget {
  const NexusEmptyCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.tone = NexusTone.maroon,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final NexusTone tone;

  /// The next step (round 7: every empty state offers one when the user
  /// may take it).
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    // A tonal tile, not a saturated one: the empty state stays calm.
    final c = nexusToneColors(tone, p);
    return GlassSurface(
      radius: NexusRadius.lg,
      padding: const EdgeInsets.all(28),
      // Full width so the content sits in the middle of the card
      // (a GlassSurface child is laid out loosely).
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            NexusIconTile(
              icon: icon,
              background: c.bg,
              foreground: c.fg,
              size: 56,
              radius: 18,
              iconSize: 26,
            ),
            const SizedBox(height: 14),
            ContentText(
              title,
              textAlign: TextAlign.center,
              style: NexusText.titleM(p),
            ),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: NexusText.bodyM(p)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Error card with Retry.
class NexusErrorCard extends StatelessWidget {
  const NexusErrorCard({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = 'Something went wrong',
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
      // Full width so the content sits in the middle of the card
      // (a GlassSurface child is laid out loosely).
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            NexusIconTile(
              icon: Icons.error_outline_rounded,
              background: p.dangerSoft,
              foreground: p.danger,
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
                color: p.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: NexusText.body(p).copyWith(fontSize: 13),
            ),
            const SizedBox(height: 18),
            NexusButton(
              label: context.l10n.retry,
              leadingIcon: Icons.refresh_rounded,
              compact: true,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered maroon spinner.
class NexusLoader extends StatelessWidget {
  const NexusLoader({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(strokeWidth: 2.6, color: p.primary),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Files
// -----------------------------------------------------------------------------

/// `.file` row: coloured tile, name, caption, trailing action.
class NexusFileTile extends StatelessWidget {
  const NexusFileTile({
    super.key,
    required this.name,
    this.caption = '',
    this.trailing,
    this.onTap,
    this.tone,
    this.icon,
  });

  final String name;
  final String caption;
  final Widget? trailing;
  final VoidCallback? onTap;
  final NexusTone? tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final style = nexusFileStyle(name);
    final c = nexusToneSolid(tone ?? style.tone, p);
    return GlassSurface(
      radius: 18,
      padding: EdgeInsets.zero,
      blurSigma: 12,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                NexusIconTile(
                  icon: icon ?? style.icon,
                  background: c.bg,
                  foreground: c.fg,
                  size: 40,
                  radius: 12,
                  iconSize: 19,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ContentText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.strong(p),
                      ),
                      if (caption.isNotEmpty)
                        Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.dash` upload box. [centered] stacks the content (task "My work").
class NexusUploadBox extends StatelessWidget {
  const NexusUploadBox({
    super.key,
    required this.title,
    required this.onTap,
    this.caption,
    this.loading = false,
    this.centered = false,
    this.compact = false,
    this.icon = Icons.file_upload_outlined,
  });

  final String title;
  final String? caption;
  final VoidCallback? onTap;
  final bool loading;
  final bool centered;
  final bool compact;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final ink = p.isDark ? p.softInk : p.primary;
    final tile = loading
        ? SizedBox(
            width: compact ? 34 : 42,
            height: compact ? 34 : 42,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: CircularProgressIndicator(strokeWidth: 2, color: ink),
            ),
          )
        : NexusIconTile(
            icon: icon,
            background: p.soft,
            foreground: ink,
            size: compact ? 34 : 42,
            radius: compact ? 11 : 14,
            iconSize: compact ? 17 : 20,
          );
    final texts = <Widget>[
      ContentText(
        title,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink),
      ),
      if (caption != null && caption!.isNotEmpty)
        Text(
          caption!,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: NexusText.cap(p),
        ),
    ];
    return PressScale(
      enabled: onTap != null && !loading,
      pressedScale: .97,
      child: CustomPaint(
        painter: _DashedBorderPainter(
          color: p.isDark ? const Color(0x73F08AA0) : const Color(0x737A1426),
          radius: 20,
        ),
        child: Material(
          color: p.isDark
              ? Colors.white.withValues(alpha: .04)
              : Colors.white.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            onTap: loading ? null : onTap,
            child: Padding(
              padding: EdgeInsets.all(centered ? 18 : (compact ? 12 : 14)),
              child: centered
                  ? Column(
                      children: [tile, const SizedBox(height: 8), ...texts],
                    )
                  : Row(
                      children: [
                        tile,
                        SizedBox(width: compact ? 10 : 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: texts,
                          ),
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

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(.75, .75, size.width - 1.5, size.height - 1.5),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final next = math.min(d + 6, metric.length);
        canvas.drawPath(metric.extractPath(d, next), paint);
        d = next + 4;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

// -----------------------------------------------------------------------------
// Form controls
// -----------------------------------------------------------------------------

/// `.field` — uppercase label, the control, optional helper / error line.
class NexusField extends StatelessWidget {
  const NexusField({
    super.key,
    required this.label,
    required this.child,
    this.helper,
    this.error,
  });

  final String label;
  final Widget child;
  final String? helper;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NexusOverLabel(label),
        const SizedBox(height: 8),
        child,
        if (error != null && error!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            error!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.danger,
            ),
          ),
        ] else if (helper != null && helper!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(helper!, style: NexusText.cap(p)),
        ],
      ],
    );
  }
}

/// `.input` single-line field (icon optional) with focus / error ring.
class NexusInput extends StatefulWidget {
  const NexusInput({
    super.key,
    required this.controller,
    this.hintText,
    this.icon,
    this.enabled = true,
    this.error = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
    this.autofocus = false,
    this.big = false,
    this.focusNode,
  });

  final TextEditingController controller;
  final String? hintText;
  final IconData? icon;
  final bool enabled;
  final bool error;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final bool autofocus;

  /// 22 px bold text (score entry).
  final bool big;
  final FocusNode? focusNode;

  @override
  State<NexusInput> createState() => _NexusInputState();
}

class _NexusInputState extends State<NexusInput> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant NexusInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _own)?.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final focused = _focus.hasFocus;
    final border = widget.error
        ? p.danger
        : focused
        ? p.focusBorder
        : p.inputBorder;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: focused ? p.inputFocusFill : p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(
          color: border,
          width: focused || widget.error ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          if (widget.icon != null) ...[
            Icon(
              widget.icon,
              size: 20,
              color: widget.error
                  ? p.danger
                  : focused
                  ? p.accent
                  : p.ink3,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: TypingDirection(
              controller: widget.controller,
              builder: (_, typingDirection) => TextField(
                textDirection: typingDirection,
              controller: widget.controller,
              focusNode: _focus,
              enabled: widget.enabled,
              autofocus: widget.autofocus,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              cursorColor: p.focusBorder,
              style: TextStyle(
                fontSize: widget.big ? 22 : 15,
                fontWeight: widget.big ? FontWeight.w700 : FontWeight.w500,
                color: p.ink,
              ),
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: TextStyle(
                  fontSize: widget.big ? 18 : 15,
                  fontWeight: FontWeight.w500,
                  color: p.ink3.withValues(alpha: .8),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            )),
          ),
          if (widget.suffix != null) widget.suffix!,
        ],
      ),
    );
  }
}

/// `.area` multi-line field with focus ring (supports [enabled]).
class NexusArea extends StatefulWidget {
  const NexusArea({
    super.key,
    required this.controller,
    this.hintText,
    this.minLines = 3,
    this.maxLines = 6,
    this.enabled = true,
    this.onChanged,
    this.maxLength,
  });

  final TextEditingController controller;
  final String? hintText;
  final int minLines;
  final int maxLines;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  /// Stops input at this many characters (no built-in counter is shown;
  /// callers display their own). Null means unlimited.
  final int? maxLength;

  @override
  State<NexusArea> createState() => _NexusAreaState();
}

class _NexusAreaState extends State<NexusArea> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
        enabled: widget.enabled,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        maxLength: widget.maxLength,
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
          counterText: widget.maxLength == null ? null : '',
        ),
      )),
    );
  }
}

/// Tappable `.input` look-alike (date / time pickers).
class NexusPickerField extends StatelessWidget {
  const NexusPickerField({
    super.key,
    required this.text,
    required this.onTap,
    this.icon = Icons.calendar_today_outlined,
    this.placeholder = false,
    this.error = false,
  });

  final String text;
  final VoidCallback? onTap;
  final IconData icon;
  final bool placeholder;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Material(
      color: p.inputFill,
      borderRadius: BorderRadius.circular(NexusRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(NexusRadius.md),
        onTap: onTap,
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NexusRadius.md),
            border: Border.all(
              color: error ? p.danger : p.inputBorder,
              width: error ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: error ? p.danger : p.ink3),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: placeholder ? p.ink3.withValues(alpha: .8) : p.ink,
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

/// Points stepper (− value +). The centre stays editable via [controller].
class NexusStepper extends StatelessWidget {
  const NexusStepper({
    super.key,
    required this.controller,
    required this.onChanged,
    this.step = 10,
    this.enabled = true,
  });

  final TextEditingController controller;

  /// Receives the new integer value (never negative).
  final ValueChanged<int> onChanged;
  final int step;
  final bool enabled;

  int get _value => int.tryParse(controller.text.trim()) ?? 0;

  void _set(int v) {
    final next = math.max(0, v);
    controller.text = '$next';
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(color: p.inputBorder),
      ),
      child: Row(
        children: [
          NexusSmallIconButton(
            icon: Icons.remove_rounded,
            tooltip: context.l10n.fewerPoints,
            onPressed: enabled ? () => _set(_value - step) : null,
          ),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              cursorColor: p.focusBorder,
              onChanged: (v) => onChanged(int.tryParse(v.trim()) ?? 0),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          NexusSmallIconButton(
            icon: Icons.add_rounded,
            tooltip: context.l10n.morePoints,
            onPressed: enabled ? () => _set(_value + step) : null,
          ),
        ],
      ),
    );
  }
}

/// Thin progress bar (`.bar`). [onHero] uses the translucent white track.
class NexusBar extends StatelessWidget {
  const NexusBar({super.key, required this.value, this.onHero = false});

  final double value;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final v = value.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(NexusRadius.full),
      child: SizedBox(
        height: 8,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: onHero
                  ? Colors.white.withValues(alpha: .2)
                  : (p.isDark
                        ? Colors.white.withValues(alpha: .1)
                        : const Color(0xFF1B1D22).withValues(alpha: .08)),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: v),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) => FractionallySizedBox(
                // Fills from the start edge (right in Arabic).
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(NexusRadius.full),
                    color: onHero ? Colors.white : p.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular progress ring used on the heroes (white on maroon).
class NexusProgressRing extends StatelessWidget {
  const NexusProgressRing({
    super.key,
    required this.value,
    required this.center,
    this.size = 84,
  });

  final double value;
  final Widget center;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: value.clamp(0.0, 1.0).toDouble()),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) =>
            CustomPaint(painter: _RingPainter(t), child: child),
        child: Center(child: center),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(
      r,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: .2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (t <= 0) return;
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * t,
      false,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.t != t;
}

// -----------------------------------------------------------------------------
// Sheets
// -----------------------------------------------------------------------------

/// Title row of a sheet: h1 title (+ subtitle / extra) and a glass close.
class NexusSheetHeader extends StatelessWidget {
  const NexusSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
    this.subtitle,
    this.badge,
    this.below,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onClose;

  /// Shown right after the title (e.g. the comment count chip).
  final Widget? badge;

  /// Shown under the title (e.g. "Admin/Moderator access only").
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: ContentText(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.asSerif(
                        TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.44,
                          height: 1.2,
                          color: p.ink,
                        ),
                      ),
                    ),
                  ),
                  if (badge != null) ...[const SizedBox(width: 8), badge!],
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                ContentText(subtitle!, style: NexusText.small(p)),
              ],
              if (below != null) ...[const SizedBox(height: 6), below!],
            ],
          ),
        ),
        const SizedBox(width: 12),
        GlassIconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: context.l10n.close,
          onPressed: onClose,
        ),
      ],
    );
  }
}

/// One row of an action sheet. Neutral unless the action has a meaning
/// of its own (N8: the default used to be an off-brand blue).
class NexusSheetAction<T> {
  const NexusSheetAction({
    required this.value,
    required this.icon,
    required this.label,
    this.caption,
    this.tone = NexusTone.neutral,
    this.danger = false,
  });

  final T value;
  final IconData icon;
  final String label;
  final String? caption;
  final NexusTone tone;
  final bool danger;
}

/// `.actrow` — glass action row with a tinted tile.
class NexusActRow extends StatelessWidget {
  const NexusActRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.caption,
    this.tone = NexusTone.neutral,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? caption;
  final NexusTone tone;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(danger ? NexusTone.danger : tone, p);
    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          NexusIconTile(icon: icon, background: c.bg, foreground: c.fg),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ContentText(
                  title,
                  style: NexusText.strong(p).copyWith(
                    color: danger ? (p.isDark ? p.dangerInk : p.danger) : p.ink,
                  ),
                ),
                if (caption != null && caption!.isNotEmpty)
                  Text(caption!, style: NexusText.cap(p)),
              ],
            ),
          ),
        ],
      ),
    );
    return PressScale(
      enabled: onTap != null,
      pressedScale: .96,
      child: onTap == null
          ? Opacity(opacity: .55, child: content)
          : danger
          ? Material(
              color: p.isDark
                  ? Colors.white.withValues(alpha: .06)
                  : Colors.white.withValues(alpha: .72),
              borderRadius: BorderRadius.circular(NexusRadius.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(NexusRadius.lg),
                onTap: onTap,
                child: content,
              ),
            )
          : GlassSurface(
              radius: 20,
              padding: EdgeInsets.zero,
              blurSigma: 12,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(NexusRadius.lg),
                  onTap: onTap,
                  child: content,
                ),
              ),
            ),
    );
  }
}

/// Glass action sheet (TaskActions board). Pops with the chosen value.
Future<T?> showNexusActionSheet<T>(
  BuildContext context, {
  required String title,
  required List<NexusSheetAction<T>> actions,
  String? subtitle,
  Widget? banner,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: NexusScope.of(context).isDark ? .5 : .22,
    ),
    builder: (sheetContext) => NexusSheetFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          NexusSheetHeader(
            title: title,
            subtitle: subtitle,
            onClose: () => Navigator.pop(sheetContext),
          ),
          if (banner != null) ...[const SizedBox(height: 14), banner],
          const SizedBox(height: 16),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            RiseIn(
              delay: Duration(milliseconds: 40 * i),
              offsetY: 10,
              child: NexusActRow(
                icon: actions[i].icon,
                title: actions[i].label,
                caption: actions[i].caption,
                tone: actions[i].tone,
                danger: actions[i].danger,
                onTap: () => Navigator.pop(sheetContext, actions[i].value),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Floating glass popup menu anchored to a widget (`.menu`).
/// Uses Material's PopupMenuButton for positioning; only the look changes.
class NexusMenuButton<T> extends StatelessWidget {
  const NexusMenuButton({
    super.key,
    required this.items,
    required this.onSelected,
    this.tooltip = 'More actions',
    this.enabled = true,
    this.icon = Icons.more_vert_rounded,
    this.iconColor,
    this.compact = false,
  });

  final Color? iconColor;

  /// A smaller icon for tight rows (a comment's header); the touch area
  /// stays 48 dp.
  final bool compact;
  final List<NexusMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String tooltip;
  final bool enabled;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return PopupMenuButton<T>(
      tooltip: tooltip,
      enabled: enabled,
      onSelected: onSelected,
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      color: p.glassTop,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: .25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        side: BorderSide(color: p.glassBorder),
      ),
      icon: Icon(icon, size: compact ? 18 : 20, color: iconColor ?? p.ink2),
      style: compact
          ? IconButton.styleFrom(
              // Small to the eye, but a full 48 dp to the finger.
              minimumSize: const Size(48, 48),
              fixedSize: const Size(48, 48),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      itemBuilder: (context) => [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.value,
            height: 44,
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 19,
                  color: item.danger
                      ? (p.isDark ? p.dangerInk : p.danger)
                      : p.ink2,
                ),
                const SizedBox(width: 10),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: item.danger
                        ? (p.isDark ? p.dangerInk : p.danger)
                        : p.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class NexusMenuItem<T> {
  const NexusMenuItem({
    required this.value,
    required this.icon,
    required this.label,
    this.danger = false,
    this.iconWidget,
  });

  final T value;
  final IconData icon;

  /// Drawn instead of [icon] by the message menu (an icon that turns with
  /// the language).
  final Widget? iconWidget;
  final String label;
  final bool danger;
}

// -----------------------------------------------------------------------------
// Comments
// -----------------------------------------------------------------------------

/// One comment: avatar + glass bubble (own comment in soft pink).
class NexusCommentBubble extends StatelessWidget {
  const NexusCommentBubble({
    super.key,
    required this.initials,
    required this.tone,
    required this.name,
    required this.time,
    required this.child,
    this.text,
    this.role,
    this.roleSolid = false,
    this.mine = false,
    this.onEdit,
    this.onDelete,
    this.avatar,
    this.highlighted = false,
  });

  final String initials;
  final NexusTone tone;
  final String name;
  final String time;

  /// The comment text, or an inline editor while editing.
  final Widget child;

  /// The comment as plain text. When set it is shown instead of [child].
  /// The time is always in the header, across from the name.
  final String? text;
  final String? role;
  final bool roleSolid;
  final bool mine;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final Widget? avatar;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final bubble = mine
        ? p.soft
        : (p.isDark
              ? Colors.white.withValues(alpha: .08)
              : Colors.white.withValues(alpha: .75));
    final hasActions = onEdit != null || onDelete != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        avatar ?? NexusPersonAvatar(initials: initials, tone: tone),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            // Long press opens the same choices as ⋮, as a sheet.
            onLongPress: hasActions ? () => _showActionSheet(context) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: bubble,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(NexusRadius.sm),
                  topRight: Radius.circular(NexusRadius.lg),
                  bottomLeft: Radius.circular(NexusRadius.lg),
                  bottomRight: Radius.circular(NexusRadius.lg),
                ),
                border: Border.all(
                  color: highlighted
                      ? p.focusBorder
                      : (p.isDark
                            ? Colors.white.withValues(alpha: .12)
                            : Colors.white.withValues(alpha: .9)),
                  width: highlighted ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name (and role) take the room; the time sits in the
                  // header's end corner on the name's baseline, then the ⋮
                  // menu for one's own comment.
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: ContentText(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NexusText.strong(p),
                                    ),
                                  ),
                                  if (role != null && role!.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    NexusToneChip(
                                      label: role!,
                                      tone: roleSolid
                                          ? NexusTone.solid
                                          : NexusTone.neutral,
                                      small: true,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              time,
                              key: const ValueKey('comment-time'),
                              maxLines: 1,
                              style: NexusText.cap(p),
                            ),
                          ],
                        ),
                      ),
                      if (hasActions) ...[
                        const SizedBox(width: 2),
                        // Pulled toward the corner: the icon lines up with
                        // the card's padding, the touch area spills past it.
                        Transform.translate(
                          offset: Offset(
                            Directionality.of(context) == TextDirection.rtl
                                ? -10
                                : 10,
                            0,
                          ),
                          child: SizedBox(
                            width: 36,
                            height: 22,
                            child: OverflowBox(
                              maxWidth: 48,
                              maxHeight: 48,
                              child: NexusMenuButton<VoidCallback>(
                                key: const ValueKey('comment-menu'),
                                compact: true,
                                tooltip: context.l10n.moreActions,
                                items: _menuItems(context),
                                onSelected: (action) => action(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (text case final text?)
                    ContentText(
                      text,
                      style: NexusText.body(p).copyWith(fontSize: 13),
                    )
                  else
                    DefaultTextStyle.merge(
                      style: NexusText.body(p).copyWith(fontSize: 13),
                      child: child,
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<NexusMenuItem<VoidCallback>> _menuItems(BuildContext context) => [
    if (onEdit case final edit?)
      NexusMenuItem(
        value: edit,
        icon: Icons.edit_outlined,
        label: context.l10n.edit,
      ),
    if (onDelete case final delete?)
      NexusMenuItem(
        value: delete,
        icon: Icons.delete_outline_rounded,
        label: context.l10n.delete,
        danger: true,
      ),
  ];

  Future<void> _showActionSheet(BuildContext context) async {
    unawaited(HapticFeedback.selectionClick());
    final action = await showNexusActionSheet<VoidCallback>(
      context,
      title: name,
      subtitle: text,
      actions: [
        if (onEdit case final edit?)
          NexusSheetAction(
            value: edit,
            icon: Icons.edit_outlined,
            label: context.l10n.edit,
            tone: NexusTone.neutral,
          ),
        if (onDelete case final delete?)
          NexusSheetAction(
            value: delete,
            icon: Icons.delete_outline_rounded,
            label: context.l10n.delete,
            tone: NexusTone.neutral,
            danger: true,
          ),
      ],
    );
    action?.call();
  }
}

/// Comment composer pill with a maroon send button.
class NexusComposer extends StatelessWidget {
  const NexusComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.hintText = 'Write a comment...',
    this.sending = false,
    this.enabled = true,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.floating = false,
  });

  final TextEditingController controller;
  final VoidCallback? onSend;

  /// When set, the keyboard shows "send" and Enter submits.
  final ValueChanged<String>? onSubmitted;
  final String hintText;
  final bool sending;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;

  /// Translucent floating style (announcement comments page).
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final field = Row(
      children: [
        Expanded(
          child: TypingDirection(
            controller: controller,
            builder: (_, typingDirection) => TextField(
              textDirection: typingDirection,
            controller: controller,
            focusNode: focusNode,
            enabled: enabled && !sending,
            minLines: 1,
            maxLines: 4,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            textInputAction: onSubmitted != null
                ? TextInputAction.send
                : TextInputAction.newline,
            cursorColor: p.focusBorder,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: p.ink,
            ),
            decoration: InputDecoration(
              hintText: hintText,
              hintStyle: TextStyle(
                fontSize: 15,
                color: p.ink3.withValues(alpha: .85),
              ),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          )),
        ),
        const SizedBox(width: 8),
        NexusBrandIconButton(
          icon: Icons.send_rounded,
          tooltip: context.l10n.sendComment,
          loading: sending,
          onPressed: enabled ? onSend : null,
        ),
      ],
    );
    if (floating) {
      return GlassSurface(
        radius: 26,
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        blurSigma: 24,
        child: field,
      );
    }
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: p.isDark
            ? Colors.white.withValues(alpha: .08)
            : Colors.white.withValues(alpha: .95),
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(
          color: p.isDark
              ? Colors.white.withValues(alpha: .14)
              : const Color(0xFFD6DEE6),
        ),
      ),
      child: field,
    );
  }
}

/// Selectable candidate row with a radio (`.pick`).
class NexusPickRow extends StatelessWidget {
  const NexusPickRow({
    super.key,
    required this.selected,
    required this.title,
    required this.onTap,
    this.caption,
    this.leading,
  });

  final bool selected;
  final String title;
  final String? caption;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return PressScale(
      enabled: onTap != null,
      pressedScale: .97,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        decoration: BoxDecoration(
          color: selected
              ? p.soft
              : (p.isDark
                    ? Colors.white.withValues(alpha: .06)
                    : Colors.white.withValues(alpha: .72)),
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          border: Border.all(
            color: selected
                ? p.focusBorder
                : (p.isDark
                      ? Colors.white.withValues(alpha: .12)
                      : Colors.white.withValues(alpha: .9)),
            width: selected ? 2 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? p.focusBorder : p.ink3,
                        width: selected ? 6 : 2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ContentText(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                        if (caption != null && caption!.isNotEmpty)
                          Text(
                            caption!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.cap(p),
                          ),
                      ],
                    ),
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

/// Floating snack bar styled like the design's toasts. [bottomOffset] lifts
/// it above something at the bottom of the page (a message box).
void showNexusSnack(
  BuildContext context,
  String message, {
  bool error = false,
  double bottomOffset = 0,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final p = NexusScope.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: duration,
        margin: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomOffset),
        elevation: 0,
        backgroundColor: error
            ? (p.isDark ? p.dangerSoft : p.danger)
            : (p.isDark ? const Color(0xFF2A2E36) : p.ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NexusRadius.lg)),
        content: Text(
          message,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
}

/// Bottom-sheet panel with a bounded height whose child may contain a
/// scrolling list (comments). Same look as [NexusSheetFrame].
class NexusSheetPanel extends StatelessWidget {
  const NexusSheetPanel({
    super.key,
    required this.child,
    this.heightFactor = .8,
  });

  final Widget child;
  final double heightFactor;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * heightFactor;
    return NexusThemeScope(
      builder: (context, p) => Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(NexusRadius.xl)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.glassTop, p.glassTop],
                  ),
                  // The card hairline, not a white edge.
                  border: Border(top: BorderSide(color: p.glassBorder)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Column(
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
                        Flexible(child: child),
                      ],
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

/// Confirm dialog for destructive actions (red tile, Cancel / Delete).
Future<bool?> showNexusDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
}) {
  return showNexusConfirmDialog(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel ?? context.l10n.delete,
    icon: Icons.delete_outline_rounded,
    danger: true,
  );
}

/// Whether a [NexusFab] over a list shows its label: it shrinks to its icon
/// once the user scrolls down, and widens when they scroll back up or reach
/// the top.
///
/// A turn counts only after [_turn] pixels: a finger that slips back a little
/// as it lifts used to widen the button in the middle of a fast scroll down.
class NexusFabScroll extends ValueNotifier<bool> {
  NexusFabScroll() : super(true);

  static const double _turn = 24;

  /// How far the list has gone in its present direction (down is positive).
  double _travelled = 0;

  /// For a [NotificationListener] around the list; lets the notification on.
  bool onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification) _travelled = 0;
    // Past either end the list only stretches and springs back.
    if (n is ScrollUpdateNotification && !n.metrics.outOfRange) {
      final step = n.scrollDelta ?? 0;
      _travelled = step.sign == -_travelled.sign ? step : _travelled + step;
      if (_travelled >= _turn) value = false;
      if (_travelled <= -_turn) value = true;
    }
    if (n is ScrollEndNotification &&
        n.metrics.pixels <= n.metrics.minScrollExtent + 8) {
      value = true;
    }
    return false;
  }
}

/// The one "create" button of a tab (Workspaces, Chats): a labelled,
/// solid maroon floating action at the bottom end (N7). The label says
/// what it does, so no one has to guess what a bare "+" adds.
class NexusFab extends StatelessWidget {
  const NexusFab({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.buttonKey,
    this.extended = true,
  });

  static const double height = 56;

  /// False shrinks it to a round icon (while the list scrolls down), so it
  /// covers less of the rows under it.
  final bool extended;

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Longer description for screen readers (defaults to [label]).
  final String? semanticLabel;

  /// Key on the tappable surface (tests and geometry).
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: PressScale(
        pressedScale: .96,
        child: Material(
          key: buttonKey,
          color: p.primary,
          elevation: p.isDark ? 0 : 3,
          shadowColor: const Color(0x663C141C),
          borderRadius: BorderRadius.circular(NexusRadius.full),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: extended
                      ? const EdgeInsetsDirectional.fromSTEB(16, 0, 20, 0)
                      : const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white, size: 24),
                      if (extended) ...[
                        const SizedBox(width: 10),
                        Text(
                          label,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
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
    );
  }
}
