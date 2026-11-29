import 'package:flutter/material.dart';

/// The whole app is set in Source Serif 4 (registered by
/// `AppFonts.load()`): headings, body, buttons and numbers. Numbers keep
/// tabular figures so times and counters line up. Arabic falls back to the
/// platform's face.
abstract final class AppTypography {
  static const String serifFamily = 'Source Serif 4';
  static const String sansFamily = 'Source Serif 4';
  static const String monoFamily = 'Source Serif 4';

  static TextStyle asSerif(TextStyle s) => s.copyWith(fontFamily: serifFamily);
  static TextStyle asSans(TextStyle s) => s.copyWith(fontFamily: sansFamily);
  static TextStyle asMono(TextStyle s) => s.copyWith(
        fontFamily: monoFamily,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Material text theme: serif for display / headline / large titles,
  /// Inter for everything else.
  static TextTheme textTheme(TextTheme base) {
    TextStyle? serif(TextStyle? s) => s == null ? null : asSerif(s);
    final sans = base.apply(fontFamily: sansFamily);
    return sans.copyWith(
      displayLarge: serif(base.displayLarge),
      displayMedium: serif(base.displayMedium),
      displaySmall: serif(base.displaySmall),
      headlineLarge: serif(base.headlineLarge),
      headlineMedium: serif(base.headlineMedium),
      headlineSmall: serif(base.headlineSmall),
      titleLarge: serif(base.titleLarge),
    );
  }
}
