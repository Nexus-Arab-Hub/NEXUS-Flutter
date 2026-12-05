import 'package:flutter/material.dart';

/// Two voices (docs/ux-redesign/02-design-system.md):
///
/// * Display text (page titles, the Home greeting) is set in Source Serif 4,
///   registered at runtime by `AppFonts.load()`: the "crest" voice.
/// * Everything else uses the platform's own sans (Roboto, SF, the system
///   Arabic face): installed, legible at small sizes, no first-run download.
///
/// Numbers keep tabular figures so times and counters line up.
abstract final class AppTypography {
  static const String serifFamily = 'Source Serif 4';

  /// null = the platform face.
  static const String? sansFamily = null;
  static const String? monoFamily = null;

  static TextStyle asSerif(TextStyle s) => s.copyWith(fontFamily: serifFamily);
  static TextStyle asSans(TextStyle s) => s;
  static TextStyle asMono(TextStyle s) => s.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Material text theme: serif for display / headline, the platform sans
  /// for titles, body and labels.
  static TextTheme textTheme(TextTheme base) {
    TextStyle? serif(TextStyle? s) => s == null ? null : asSerif(s);
    return base.copyWith(
      displayLarge: serif(base.displayLarge),
      displayMedium: serif(base.displayMedium),
      displaySmall: serif(base.displaySmall),
      headlineLarge: serif(base.headlineLarge),
      headlineMedium: serif(base.headlineMedium),
      headlineSmall: serif(base.headlineSmall),
    );
  }
}
