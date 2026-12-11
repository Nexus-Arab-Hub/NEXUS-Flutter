import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import 'nexus_theme_controller.dart';

/// Colour tokens of the Nexus "soft maroon glass" design.
///
/// [light] matches the reference design on #EEF0F5, [night] is the
/// "Midnight maroon" dark mode. [lerp] lets the UI cross-fade smoothly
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

  /// "Crest" light: solid white surfaces on a cool grey ground, maroon
  /// reserved for brand and primary actions (docs/ux-redesign).
  static const NexusPalette light = NexusPalette(
    isDark: false,
    // A step darker than white cards so they read as separate surfaces.
    ground: Color(0xFFECEEF2),
    ink: Color(0xFF14161B),
    ink2: Color(0xFF3C424D),
    ink3: Color(0xFF5B6270),
    primary: Color(0xFF7A1426),
    // Solid fills: the old "tinted glass" gradient stops collapse to one
    // colour so every gradient that still reads them renders flat.
    primaryTop: Color(0xFF7A1426),
    primaryBottom: Color(0xFF7A1426),
    accent: Color(0xFF7A1426),
    glassTop: Color(0xFFFFFFFF),
    glassMid: Color(0xFFFFFFFF),
    glassBottom: Color(0xFFFFFFFF),
    glassBorder: Color(0xFFCBD0D7),
    rim: Color(0x00FFFFFF),
    innerGlow: Color(0x00FFFFFF),
    shadow: Color(0x1A14161B),
    inputFill: Color(0xFFF7F8FA),
    inputFocusFill: Color(0xFFFFFFFF),
    // 3:1 against the field, so a field's edge is visible (WCAG 1.4.11).
    inputBorder: Color(0xFF8A919C),
    focusBorder: Color(0xFF7A1426),
    danger: Color(0xFFB3261E),
    dangerSoft: Color(0xFFFBE6E4),
    dangerInk: Color(0xFF5C0F0B),
    success: Color(0xFF1E6B4A),
    successSoft: Color(0xFFE2F1E9),
    soft: Color(0xFFF5E4E7),
    softInk: Color(0xFF6A1121),
    slate: Color(0xFF3E5C80),
    blobs: [
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
    ],
  );

  /// "Crest" dark: neutral charcoal (no maroon cast on the ground), a
  /// lighter maroon for fills and a rose accent for text links.
  static const NexusPalette night = NexusPalette(
    isDark: true,
    ground: Color(0xFF0F1013),
    ink: Color(0xFFF1F2F4),
    ink2: Color(0xFFC5C9D1),
    ink3: Color(0xFF9AA0AB),
    primary: Color(0xFFB0304A),
    primaryTop: Color(0xFFB0304A),
    primaryBottom: Color(0xFFB0304A),
    accent: Color(0xFFF08AA0),
    glassTop: Color(0xFF181A1F),
    glassMid: Color(0xFF181A1F),
    glassBottom: Color(0xFF181A1F),
    glassBorder: Color(0xFF333842),
    rim: Color(0x00FFFFFF),
    innerGlow: Color(0x00FFFFFF),
    shadow: Color(0x66000000),
    inputFill: Color(0xFF1E2126),
    inputFocusFill: Color(0xFF23262C),
    inputBorder: Color(0xFF2C3038),
    focusBorder: Color(0xFFF08AA0),
    danger: Color(0xFFFF8A80),
    dangerSoft: Color(0xFF3A1D1C),
    dangerInk: Color(0xFFFFB4AB),
    success: Color(0xFF9EE0C0),
    successSoft: Color(0xFF173528),
    soft: Color(0xFF3A1C24),
    softInk: Color(0xFFF7B6C4),
    slate: Color(0xFF5B7DB5),
    blobs: [
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
      Color(0x00000000),
    ],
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

/// Type scale (docs/ux-redesign/02-design-system.md): serif for display,
/// the platform sans for everything else.
class NexusText {
  NexusText._();

  static TextStyle big(NexusPalette p, {double size = 34}) =>
      AppTypography.asSerif(
        TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.01 * size,
          height: 1.12,
          color: p.ink,
        ),
      );

  static TextStyle body(NexusPalette p) => AppTypography.asSans(
    TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: p.ink2,
    ),
  );

  static TextStyle small(NexusPalette p) => AppTypography.asSans(
    TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.ink3),
  );

  static TextStyle cap(NexusPalette p) => AppTypography.asSans(
    TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.ink3),
  );

  /// Small over-label (sentence case; no tracking).
  static TextStyle over(NexusPalette p) => AppTypography.asSans(
    TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.ink3),
  );

  static TextStyle title(NexusPalette p) => AppTypography.asSans(
    TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.1,
      color: p.ink,
    ),
  );

  /// Times, counters, numbers (tabular figures).
  static TextStyle mono(NexusPalette p, {double size = 12, Color? color}) =>
      AppTypography.asMono(
        TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w500,
          color: color ?? p.ink3,
        ),
      );

  static TextStyle strong(NexusPalette p) => AppTypography.asSans(
    TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
  );
}
