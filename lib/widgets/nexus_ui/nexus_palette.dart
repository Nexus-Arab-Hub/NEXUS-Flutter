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

  static const NexusPalette light = NexusPalette(
    isDark: false,
    ground: Color(0xFFEEF0F5),
    ink: Color(0xFF1B1D22),
    ink2: Color(0xFF374151),
    ink3: Color(0xFF4B5563),
    primary: Color(0xFF7A1426),
    primaryTop: Color(0xFFA3283D),
    primaryBottom: Color(0xFF5C0F1D),
    accent: Color(0xFF7A1426),
    glassTop: Color(0xA8FFFFFF), // white 66%
    glassMid: Color(0x4DFFFFFF), // white 30%
    glassBottom: Color(0x75FFFFFF), // white 46%
    glassBorder: Color(0x99FFFFFF), // white 60%
    rim: Color(0xF2FFFFFF), // white 95%
    innerGlow: Color(0x80FFFFFF),
    shadow: Color(0x147A1426), // maroon 8%
    inputFill: Color(0xB8FFFFFF), // white 72%
    inputFocusFill: Color(0xF0FFFFFF), // white 94%
    inputBorder: Color(0xFFD6DEE6),
    focusBorder: Color(0xFFA3283D),
    danger: Color(0xFFB3261E),
    dangerSoft: Color(0xD9FBE1E7),
    dangerInk: Color(0xFF4A0D18),
    success: Color(0xFF2F6B4F),
    successSoft: Color(0xFFE3F1EA),
    soft: Color(0xFFF6DCDF),
    softInk: Color(0xFF7A1426),
    slate: Color(0xFF4F6D8F),
    blobs: [
      Color(0x8C7A1426), // maroon 55%
      Color(0x80FF7A59), // coral 50%
      Color(0x735B8DEF), // blue 45%
      Color(0x73F2A93B), // amber 45%
    ],
  );

  static const NexusPalette night = NexusPalette(
    isDark: true,
    ground: Color(0xFF120A10),
    ink: Color(0xFFF4EEF1),
    ink2: Color(0xFFCFC6D0),
    ink3: Color(0xFFA89EAB),
    primary: Color(0xFFB8304A),
    primaryTop: Color(0xFFCF4561),
    primaryBottom: Color(0xFF962239),
    accent: Color(0xFFF08AA0),
    glassTop: Color(0x21FFFFFF), // white 13%
    glassMid: Color(0x0AFFFFFF), // white 4%
    glassBottom: Color(0x14FFFFFF), // white 8%
    glassBorder: Color(0x21FFFFFF),
    rim: Color(0x38FFFFFF), // white 22%
    innerGlow: Color(0x2EF08AA0),
    shadow: Color(0x61000000),
    inputFill: Color(0x0FFFFFFF), // white 6%
    inputFocusFill: Color(0x17FFFFFF), // white 9%
    inputBorder: Color(0x24FFFFFF), // white 14%
    focusBorder: Color(0xFFE0466A),
    danger: Color(0xFFFF8A80),
    dangerSoft: Color(0x2EE5484D),
    dangerInk: Color(0xFFFFB4AB),
    success: Color(0xFF9EE0C0),
    successSoft: Color(0x332F9E6B),
    soft: Color(0x2EE0466A),
    softInk: Color(0xFFF7B6C4),
    slate: Color(0xFF3B5BB5),
    blobs: [
      Color(0x73B8304A), // maroon 45%
      Color(0x47FF7A59), // coral 28%
      Color(0x526E5BEF), // violet 32%
      Color(0x38F2A93B), // amber 22%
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
  const NexusScope({
    super.key,
    required this.palette,
    required super.child,
  });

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
  bool updateShouldNotify(NexusScope oldWidget) =>
      oldWidget.palette != palette;
}

/// Text styles from the design (Plus Jakarta Sans proportions).
class NexusText {
  NexusText._();

  static TextStyle big(NexusPalette p, {double size = 34}) =>
      AppTypography.asSans(TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.01 * size,
        height: 1.12,
        color: p.ink,
      ));

  static TextStyle body(NexusPalette p) => AppTypography.asSans(TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.5,
        color: p.ink2,
      ));

  static TextStyle small(NexusPalette p) => AppTypography.asSans(TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: p.ink3,
      ));

  static TextStyle cap(NexusPalette p) => AppTypography.asSans(TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: p.ink3,
      ));

  /// Small over-label.
  static TextStyle over(NexusPalette p) => AppTypography.asMono(TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.88,
        color: p.ink3,
      ));

  static TextStyle title(NexusPalette p) => AppTypography.asSans(TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: p.ink,
      ));

  /// Times, counters, numbers (tabular figures).
  static TextStyle mono(NexusPalette p, {double size = 11, Color? color}) =>
      AppTypography.asMono(TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w500,
        color: color ?? p.ink3,
      ));

  static TextStyle strong(NexusPalette p) => AppTypography.asSans(TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: p.ink,
      ));
}
