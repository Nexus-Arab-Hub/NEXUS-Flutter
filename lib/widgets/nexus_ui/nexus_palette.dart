import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import 'nexus_theme_controller.dart';

/// Colour tokens of the Nexus "Crest 2.0" design (docs/ux-redesign).
///
/// [light] is white cards on a warm rose-tinted ground, [night] the
/// burgundy-tinted charcoal dark mode. [lerp] lets the UI cross-fade smoothly
/// between the two when the user switches theme.
@immutable
class NexusPalette {
  const NexusPalette({
    required this.isDark,
    required this.ground,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.primary,
    required this.primaryTop,
    required this.primaryBottom,
    required this.accent,
    required this.glassTop,
    required this.glassMid,
    required this.glassBottom,
    required this.glassBorder,
    required this.rim,
    required this.innerGlow,
    required this.shadow,
    required this.inputFill,
    required this.inputFocusFill,
    required this.inputBorder,
    required this.focusBorder,
    required this.danger,
    required this.dangerSoft,
    required this.dangerInk,
    required this.success,
    required this.successSoft,
    required this.soft,
    required this.softInk,
    required this.slate,
    required this.blobs,
    required this.warningSoft,
    required this.warningInk,
    required this.infoSoft,
    required this.infoInk,
    required this.successInk,
    required this.gold,
    required this.goldSoft,
    required this.goldInk,
    required this.hero,
    required this.heroInk2,
  });

  final bool isDark;

  /// Page background.
  final Color ground;

  /// Text: headings, body, captions.
  final Color ink;
  final Color ink2;
  final Color ink3;

  /// Maroon brand colour and the two stops of its "tinted glass" gradient.
  final Color primary;
  final Color primaryTop;
  final Color primaryBottom;

  /// Second line of the headlines ("back.", "email.") and links.
  final Color accent;

  /// Liquid glass fill (150° gradient), border, top rim light, inner glow.
  final Color glassTop;
  final Color glassMid;
  final Color glassBottom;
  final Color glassBorder;
  final Color rim;
  final Color innerGlow;
  final Color shadow;

  /// Inputs and OTP boxes.
  final Color inputFill;
  final Color inputFocusFill;
  final Color inputBorder;
  final Color focusBorder;

  /// Feedback colours.
  final Color danger;
  final Color dangerSoft;
  final Color dangerInk;
  final Color success;
  final Color successSoft;

  /// Soft maroon (secondary buttons, chips).
  final Color soft;
  final Color softInk;

  /// Restore-account tile.
  final Color slate;

  /// Ambient background blobs (colour already includes its opacity).
  final List<Color> blobs;

  /// Due soon (amber) and informational / open (blue) containers + ink.
  final Color warningSoft;
  final Color warningInk;
  final Color infoSoft;
  final Color infoInk;

  /// Ink on [successSoft].
  final Color successInk;

  /// Academic gold, the subtle second accent: achievements only ("Reviewed").
  /// [gold] is text/icon colour, [goldSoft]/[goldInk] the chip pair. The
  /// decorative mark colour is [NexusPalette.goldMark].
  final Color gold;
  final Color goldSoft;
  final Color goldInk;

  /// The burgundy hero card ("Up next") and secondary text on it.
  final Color hero;
  final Color heroInk2;

  /// Gold for tiny decorative marks (a star), never for text.
  static const Color goldMark = Color(0xFFC8962E);

  /// "Crest 2.0" light (docs/ux-redesign, round 7): warm rose-tinted
  /// neutrals, white cards, burgundy #7A1426 as the one strong colour.
  /// Every text pair is checked against WCAG 2.2 AA in
  /// test/design_tokens_test.dart.
  static const NexusPalette light = NexusPalette(
    isDark: false,
    ground: Color(0xFFF8F3F3),
    ink: Color(0xFF1E1416),
    ink2: Color(0xFF4D3F42),
    ink3: Color(0xFF6B5B5E),
    primary: Color(0xFF7A1426),
    // Solid fills: the old "tinted glass" gradient stops collapse to one
    // colour so every gradient that still reads them renders flat.
    primaryTop: Color(0xFF7A1426),
    primaryBottom: Color(0xFF7A1426),
    accent: Color(0xFF7A1426),
    glassTop: Color(0xFFFFFFFF),
    glassMid: Color(0xFFFFFFFF),
    glassBottom: Color(0xFFFFFFFF),
    // Hairline: cards, dividers.
    glassBorder: Color(0xFFE3D6D8),
    rim: Color(0x00FFFFFF),
    innerGlow: Color(0x00FFFFFF),
    shadow: Color(0x1A3C141C),
    // Sunk wells: inputs, list headers.
    inputFill: Color(0xFFF2EBEC),
    inputFocusFill: Color(0xFFFFFFFF),
    // 4:1 against white, so a control's edge is visible (WCAG 1.4.11).
    inputBorder: Color(0xFF8C7A7D),
    focusBorder: Color(0xFF7A1426),
    danger: Color(0xFFB3261E),
    dangerSoft: Color(0xFFFCE5E3),
    dangerInk: Color(0xFF7A1A14),
    success: Color(0xFF1F6B47),
    successSoft: Color(0xFFDDF1E6),
    soft: Color(0xFFF9E1E5),
    softInk: Color(0xFF5E0E1C),
    slate: Color(0xFF2C4D6E),
    blobs: [
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
    ],
    warningSoft: Color(0xFFFFF0D1),
    warningInk: Color(0xFF6B4700),
    infoSoft: Color(0xFFE1ECF8),
    infoInk: Color(0xFF174A7A),
    successInk: Color(0xFF145238),
    gold: Color(0xFF8A5F0E),
    goldSoft: Color(0xFFFBEED3),
    goldInk: Color(0xFF5A3E06),
    hero: Color(0xFF7A1426),
    heroInk2: Color(0xFFF3C9D0),
  );

  /// "Crest 2.0" dark: charcoal with a faint burgundy cast, a lifted
  /// burgundy for fills (white text 6.9:1), a rose accent for links and
  /// selected text. Depth comes from lighter surfaces, not shadows.
  static const NexusPalette night = NexusPalette(
    isDark: true,
    ground: Color(0xFF150F10),
    ink: Color(0xFFF5EEEF),
    ink2: Color(0xFFD6C8CA),
    ink3: Color(0xFFA99A9C),
    primary: Color(0xFFA8283F),
    primaryTop: Color(0xFFA8283F),
    primaryBottom: Color(0xFFA8283F),
    accent: Color(0xFFF4A9B6),
    glassTop: Color(0xFF1F1719),
    glassMid: Color(0xFF1F1719),
    glassBottom: Color(0xFF1F1719),
    glassBorder: Color(0xFF3A2E30),
    rim: Color(0x00FFFFFF),
    innerGlow: Color(0x00FFFFFF),
    shadow: Color(0x66000000),
    inputFill: Color(0xFF2A2022),
    inputFocusFill: Color(0xFF2E2426),
    inputBorder: Color(0xFF857376),
    focusBorder: Color(0xFFF4A9B6),
    danger: Color(0xFFFF9C93),
    dangerSoft: Color(0xFF4A1A16),
    dangerInk: Color(0xFFFFDAD5),
    success: Color(0xFFA6E3C3),
    successSoft: Color(0xFF13301F),
    soft: Color(0xFF4D1622),
    softInk: Color(0xFFFFD9DF),
    slate: Color(0xFFABC6E2),
    blobs: [
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
    ],
    warningSoft: Color(0xFF3D2C08),
    warningInk: Color(0xFFFFD98A),
    infoSoft: Color(0xFF142A42),
    infoInk: Color(0xFFB5D3F5),
    successInk: Color(0xFFA6E3C3),
    gold: Color(0xFFE6C176),
    goldSoft: Color(0xFF3E2F11),
    goldInk: Color(0xFFF6DFA9),
    hero: Color(0xFF5E1020),
    heroInk2: Color(0xFFF3C9D0),
  );

  static NexusPalette lerp(NexusPalette a, NexusPalette b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    return NexusPalette(
      isDark: t >= .5 ? b.isDark : a.isDark,
      ground: c(a.ground, b.ground),
      ink: c(a.ink, b.ink),
      ink2: c(a.ink2, b.ink2),
      ink3: c(a.ink3, b.ink3),
      primary: c(a.primary, b.primary),
      primaryTop: c(a.primaryTop, b.primaryTop),
      primaryBottom: c(a.primaryBottom, b.primaryBottom),
      accent: c(a.accent, b.accent),
      glassTop: c(a.glassTop, b.glassTop),
      glassMid: c(a.glassMid, b.glassMid),
      glassBottom: c(a.glassBottom, b.glassBottom),
      glassBorder: c(a.glassBorder, b.glassBorder),
      rim: c(a.rim, b.rim),
      innerGlow: c(a.innerGlow, b.innerGlow),
      shadow: c(a.shadow, b.shadow),
      inputFill: c(a.inputFill, b.inputFill),
      inputFocusFill: c(a.inputFocusFill, b.inputFocusFill),
      inputBorder: c(a.inputBorder, b.inputBorder),
      focusBorder: c(a.focusBorder, b.focusBorder),
      danger: c(a.danger, b.danger),
      dangerSoft: c(a.dangerSoft, b.dangerSoft),
      dangerInk: c(a.dangerInk, b.dangerInk),
      success: c(a.success, b.success),
      successSoft: c(a.successSoft, b.successSoft),
      soft: c(a.soft, b.soft),
      softInk: c(a.softInk, b.softInk),
      slate: c(a.slate, b.slate),
      blobs: List<Color>.generate(
        a.blobs.length,
        (i) => c(a.blobs[i], b.blobs[i % b.blobs.length]),
      ),
      warningSoft: c(a.warningSoft, b.warningSoft),
      warningInk: c(a.warningInk, b.warningInk),
      infoSoft: c(a.infoSoft, b.infoSoft),
      infoInk: c(a.infoInk, b.infoInk),
      successInk: c(a.successInk, b.successInk),
      gold: c(a.gold, b.gold),
      goldSoft: c(a.goldSoft, b.goldSoft),
      goldInk: c(a.goldInk, b.goldInk),
      hero: c(a.hero, b.hero),
      heroInk2: c(a.heroInk2, b.heroInk2),
    );
  }
}

/// Makes the current (possibly mid-transition) palette available below it.
class NexusScope extends InheritedWidget {
  const NexusScope({super.key, required this.palette, required super.child});

  final NexusPalette palette;

  static NexusPalette of(BuildContext context) {
    // Outside a scope (e.g. a dialog opened from a sheet's own context)
    // fall back to the user's saved light / dark choice.
    return context.dependOnInheritedWidgetOfExactType<NexusScope>()?.palette ??
        (NexusThemeController.instance.value
            ? NexusPalette.night
            : NexusPalette.light);
  }

  @override
  bool updateShouldNotify(NexusScope oldWidget) => oldWidget.palette != palette;
}

/// Type scale (docs/ux-redesign, round 7): one family for Arabic and Latin
/// ([AppTypography.sansFamily]), ten named roles. Sizes never go below 12.
///
/// The named roles ([display] … [labelS]) are the scale. The older names
/// ([big], [title], [strong], [body], [small], [cap], [over], [mono]) map
/// onto it so screens that use them pick up the new type as they are.
class NexusText {
  NexusText._();

  static TextStyle _s(
    double size,
    FontWeight weight,
    double height,
    Color color, {
    double tracking = 0,
  }) => AppTypography.asSans(
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: tracking,
      leadingDistribution: TextLeadingDistribution.even,
      color: color,
    ),
  );

  /// 32 / 700: onboarding, empty heroes.
  static TextStyle display(NexusPalette p) =>
      _s(32, FontWeight.w700, 1.25, p.ink, tracking: -0.3);

  /// 26 / 700: page titles.
  static TextStyle headline(NexusPalette p) =>
      _s(26, FontWeight.w700, 1.3, p.ink, tracking: -0.25);

  /// 20 / 600: hero and task titles.
  static TextStyle titleL(NexusPalette p) =>
      _s(20, FontWeight.w600, 1.4, p.ink, tracking: -0.1);

  /// 17 / 600: card and row titles.
  static TextStyle titleM(NexusPalette p) =>
      _s(17, FontWeight.w600, 1.4, p.ink);

  /// 15 / 600: section headers.
  static TextStyle titleS(NexusPalette p) =>
      _s(15, FontWeight.w600, 1.45, p.ink);

  /// 16 / 400: descriptions, messages.
  static TextStyle bodyL(NexusPalette p) =>
      _s(16, FontWeight.w400, 1.55, p.ink);

  /// 14 / 400: secondary lines.
  static TextStyle bodyM(NexusPalette p) =>
      _s(14, FontWeight.w400, 1.5, p.ink2);

  /// 15 / 600: buttons.
  static TextStyle labelL(NexusPalette p) =>
      _s(15, FontWeight.w600, 1.35, p.ink);

  /// 13 / 500: chips, meta.
  static TextStyle labelM(NexusPalette p) =>
      _s(13, FontWeight.w500, 1.4, p.ink3);

  /// 12 / 500: nav labels, times.
  static TextStyle labelS(NexusPalette p) =>
      _s(12, FontWeight.w500, 1.35, p.ink3);

  // Older names, mapped onto the scale.

  static TextStyle big(NexusPalette p, {double size = 26}) =>
      _s(size, FontWeight.w700, 1.3, p.ink, tracking: -0.01 * size);

  static TextStyle body(NexusPalette p) => bodyM(p);

  static TextStyle small(NexusPalette p) => labelM(p);

  static TextStyle cap(NexusPalette p) =>
      _s(12, FontWeight.w600, 1.35, p.ink3);

  /// Small over-label (sentence case; no tracking).
  static TextStyle over(NexusPalette p) =>
      _s(13, FontWeight.w600, 1.4, p.ink3);

  static TextStyle title(NexusPalette p) => titleM(p);

  /// Times, counters, numbers (tabular figures).
  static TextStyle mono(NexusPalette p, {double size = 12, Color? color}) =>
      AppTypography.asMono(
        AppTypography.asSans(
          TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w500,
            color: color ?? p.ink3,
          ),
        ),
      );

  static TextStyle strong(NexusPalette p) =>
      _s(15, FontWeight.w600, 1.45, p.ink);
}

/// Ink for text and icons on fixed light surfaces (white pills over media,
/// light chips) in both themes: the light palette's warm inks, replacing
/// the cool blue-greys used before (A1).
const Color nexusInkOnLight = Color(0xFF1E1416);
const Color nexusInk2OnLight = Color(0xFF4D3F42);
const Color nexusInk3OnLight = Color(0xFF6B5B5E);
const Color nexusTrackOnLight = Color(0xFFE3D6D8);
