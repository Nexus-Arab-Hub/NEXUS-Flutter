import 'package:flutter/material.dart';

/// One voice for both scripts (docs/ux-redesign, round 7): IBM Plex Sans
/// Arabic, a family drawn with matching Arabic and Latin letters, so
/// Arabic and English screens look like the same product.
///
/// The files ship with the app (`assets/fonts`, declared in pubspec.yaml),
/// so the font is there from the first frame, offline too.
///
/// Numbers keep tabular figures so times and counters line up.
abstract final class AppTypography {
  static const String sansFamily = 'IBM Plex Sans Arabic';

  /// Kept for older call sites: display text no longer uses a serif (the
  /// serif had no Arabic letters, so Arabic titles fell back to another
  /// face). It now resolves to [sansFamily].
  static const String serifFamily = sansFamily;
  static const String? monoFamily = null;

  /// Chat message text, the same while it is typed and once it is sent.
  /// The family is named here because the bubble draws a raw [RichText],
  /// which does not inherit the theme's font.
  static TextStyle message(Color color) => TextStyle(
    fontFamily: sansFamily,
    color: color,
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w400,
  );

  /// Code in a message: the device's own fixed-width font, whatever it is
  /// called there. Arabic letters in it keep the app's font.
  static TextStyle asCode(TextStyle s) => s.copyWith(
    fontFamily: 'monospace',
    fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New', sansFamily],
    fontSize: (s.fontSize ?? 15) * .9,
  );

  static TextStyle asSans(TextStyle s) => s.copyWith(fontFamily: sansFamily);
  static TextStyle asSerif(TextStyle s) => asSans(s);
  static TextStyle asMono(TextStyle s) =>
      s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Material text theme on the Nexus scale (NexusText): 32 / 26 display
  /// and headline, 20 / 17 / 15 titles, 16 / 14 body, 15 / 13 / 12 labels.
  static TextTheme textTheme(TextTheme base) {
    TextStyle s(
      TextStyle? b,
      double size,
      FontWeight w,
      double h, [
      double tracking = 0,
    ]) => asSans(
      (b ?? const TextStyle()).copyWith(
        fontSize: size,
        fontWeight: w,
        height: h,
        letterSpacing: tracking,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
    return base.copyWith(
      displayLarge: s(base.displayLarge, 40, FontWeight.w700, 1.2, -0.4),
      displayMedium: s(base.displayMedium, 36, FontWeight.w700, 1.2, -0.35),
      displaySmall: s(base.displaySmall, 32, FontWeight.w700, 1.25, -0.3),
      headlineLarge: s(base.headlineLarge, 28, FontWeight.w700, 1.3, -0.25),
      headlineMedium: s(base.headlineMedium, 26, FontWeight.w700, 1.3, -0.25),
      headlineSmall: s(base.headlineSmall, 22, FontWeight.w700, 1.35, -0.2),
      titleLarge: s(base.titleLarge, 20, FontWeight.w600, 1.4, -0.1),
      titleMedium: s(base.titleMedium, 17, FontWeight.w600, 1.4),
      titleSmall: s(base.titleSmall, 15, FontWeight.w600, 1.45),
      bodyLarge: s(base.bodyLarge, 16, FontWeight.w400, 1.55),
      bodyMedium: s(base.bodyMedium, 14, FontWeight.w400, 1.5),
      bodySmall: s(base.bodySmall, 13, FontWeight.w400, 1.45),
      labelLarge: s(base.labelLarge, 15, FontWeight.w600, 1.35),
      labelMedium: s(base.labelMedium, 13, FontWeight.w500, 1.4),
      labelSmall: s(base.labelSmall, 12, FontWeight.w500, 1.35),
    );
  }
}
