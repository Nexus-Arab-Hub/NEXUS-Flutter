import 'package:flutter/widgets.dart';

import 'nexus_palette.dart';

/// Corner radii (docs/ux-redesign, round 7): five steps, a container is
/// always rounder than what sits inside it.
abstract final class NexusRadius {
  /// Thin bars, handles, progress tracks.
  static const double xs = 4;

  /// Badges, file tiles, tooltips.
  static const double sm = 8;

  /// Inputs, date stamps, small tiles.
  static const double md = 12;

  /// Cards and grouped lists.
  static const double lg = 20;

  /// Hero card, sheets, dialogs.
  static const double xl = 28;

  /// Buttons, chips, the navigation pill, avatars.
  static const double full = 999;
}

/// Sizes every screen shares.
abstract final class NexusSize {
  /// Minimum touch target (Android 48 dp; also > WCAG 2.5.8's 24).
  static const double target = 48;

  /// Large and compact button heights (compact is padded to [target]).
  static const double button = 52;
  static const double buttonCompact = 44;

  /// Field height.
  static const double field = 52;

  /// List rows: one line / two lines.
  static const double row = 56;
  static const double rowTwoLine = 68;

  /// Bottom navigation bar (without the safe area).
  static const double navBar = 80;

  /// Icons.
  static const double icon = 24;

  /// Widest a single column of content gets on large screens.
  static const double contentMax = 640;
}

/// Elevation (round 7): cards are flat with a hairline; only floating
/// things get a shadow. In dark mode a lighter surface replaces the shadow.
abstract final class NexusElevation {
  /// E2: FAB, menus, snackbar.
  static List<BoxShadow> float(NexusPalette p) => p.isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x1A3C141C),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ];

  /// E3: sheets and dialogs.
  static List<BoxShadow> overlay(NexusPalette p) => p.isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x293C141C),
            blurRadius: 32,
            offset: Offset(0, 12),
          ),
        ];
}

/// Motion (round 7): only motion the user causes, short and eased.
abstract final class NexusMotion {
  static const Duration press = Duration(milliseconds: 120);
  static const Duration quick = Duration(milliseconds: 200);
  static const Duration page = Duration(milliseconds: 250);
  static const Curve ease = Curves.easeOutCubic;
}
