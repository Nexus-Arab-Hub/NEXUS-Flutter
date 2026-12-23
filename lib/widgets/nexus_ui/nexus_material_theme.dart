import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import 'nexus_palette.dart';
import 'nexus_tokens.dart';

/// The Material theme, derived from [NexusPalette] so the parts of the app
/// built from stock Material widgets (dialogs, menus, snackbars, bottom
/// sheets, pickers, switches, progress, tooltips) look like the Nexus kit
/// instead of Material's default purple, in light and dark.
///
/// One set of measures for the whole product (docs/ux-redesign, round 7):
/// * radii from [NexusRadius]: 8 small, 12 fields, 20 cards and menus,
///   28 dialogs and sheets, pills for buttons and chips;
/// * spacing on a 4 px grid ([NexusSpace]);
/// * text on the [NexusText] scale, in IBM Plex Sans Arabic.
/// Spacing scale (4 px grid) shared by every screen.
abstract final class NexusSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;

  /// Between cards in any list (chats, members, tasks, announcements...).
  static const double listGap = md;

  /// Between blocks of a page (header, search, filters, list).
  static const double blockGap = lg;

  /// Page side margin.
  static const double page = 20;
}

abstract final class NexusMaterialTheme {
  static const double rSmall = NexusRadius.sm;
  static const double rField = NexusRadius.md;
  static const double rCard = NexusRadius.lg;
  static const double rDialog = NexusRadius.xl;
  static const double rSheet = NexusRadius.xl;

  static ThemeData of(NexusPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final surface = p.glassTop;
    // Snackbars and tooltips: a deep burgundy-black, light and dark.
    final snackFill = p.isDark
        ? const Color(0xFF3A2E30)
        : const Color(0xFF2B1E21);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.primary,
      onPrimary: Colors.white,
      primaryContainer: p.soft,
      onPrimaryContainer: p.softInk,
      secondary: p.accent,
      onSecondary: p.isDark ? p.ground : Colors.white,
      secondaryContainer: p.soft,
      onSecondaryContainer: p.softInk,
      // Gold: the subtle second accent (achievements only).
      tertiary: p.gold,
      onTertiary: p.isDark ? p.ground : Colors.white,
      tertiaryContainer: p.goldSoft,
      onTertiaryContainer: p.goldInk,
      error: p.danger,
      onError: p.isDark ? p.ground : Colors.white,
      errorContainer: p.dangerSoft,
      onErrorContainer: p.dangerInk,
      surface: surface,
      onSurface: p.ink,
      onSurfaceVariant: p.ink3,
      surfaceContainerLowest: surface,
      surfaceContainerLow: p.ground,
      surfaceContainer: surface,
      surfaceContainerHigh: p.inputFill,
      surfaceContainerHighest: p.inputFill,
      outline: p.inputBorder,
      outlineVariant: p.glassBorder,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: snackFill,
      onInverseSurface: Colors.white,
      inversePrimary: p.accent,
      // No pink/purple wash on raised surfaces.
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      fontFamily: AppTypography.sansFamily,
    );
    final text = AppTypography.textTheme(
      base.textTheme,
    ).apply(bodyColor: p.ink, displayColor: p.ink);

    RoundedRectangleBorder rounded(
      double r, [
      BorderSide side = BorderSide.none,
    ]) => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: side,
    );
    final hairline = BorderSide(color: p.glassBorder);
    const buttonText = TextStyle(
      fontFamily: AppTypography.sansFamily,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    // Pill buttons, 48 tall (the touch minimum); NexusButton draws 52.
    const buttonSize = Size(64, NexusSize.target);
    const buttonPad = EdgeInsets.symmetric(horizontal: 20);
    const pill = StadiumBorder();

    return base.copyWith(
      scaffoldBackgroundColor: p.ground,
      canvasColor: p.ground,
      textTheme: text,
      primaryTextTheme: text,
      splashFactory: InkSparkle.splashFactory,
      highlightColor: p.ink.withValues(alpha: .04),
      splashColor: p.primary.withValues(alpha: .08),
      hoverColor: p.ink.withValues(alpha: .04),
      focusColor: p.accent.withValues(alpha: .12),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,

      // Calm, quick page changes: a short fade-through on Android/desktop,
      // the native slide (with back swipe) on iOS/macOS.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: p.ground,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: p.ink,
        ),
      ),
      iconTheme: IconThemeData(color: p.ink2, size: NexusSize.icon),
      dividerTheme: DividerThemeData(
        color: p.glassBorder,
        thickness: 1,
        space: 1,
      ),

      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: rounded(rCard, hairline),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: p.isDark ? 0 : 6,
        shadowColor: const Color(0x293C141C),
        shape: rounded(rDialog),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        titleTextStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          height: 1.4,
          color: p.ink,
        ),
        contentTextStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 15,
          height: 1.5,
          color: p.ink2,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: false,
        modalBarrierColor: const Color(0x661E1416),
        dragHandleColor: p.inputBorder,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(rSheet)),
        ),
        clipBehavior: Clip.antiAlias,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: p.isDark ? 0 : 8,
        shadowColor: const Color(0x293C141C),
        shape: rounded(16, hairline),
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        textStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 15,
          color: p.ink,
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontFamily: AppTypography.sansFamily,
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: p.ink,
          ),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(8),
          shape: WidgetStatePropertyAll(rounded(16, hairline)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: 6),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(rounded(16, hairline)),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: snackFill,
        contentTextStyle: const TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
        actionTextColor: const Color(0xFFF4A9B6),
        shape: rounded(16),
        elevation: p.isDark ? 0 : 4,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: snackFill,
          borderRadius: BorderRadius.circular(rSmall),
        ),
        textStyle: const TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 13,
          color: Colors.white,
        ),
        waitDuration: const Duration(milliseconds: 400),
      ),

      // Text and colours only. Borders and fills stay with each field
      // (the kit's search boxes and inputs draw their own surface; a theme
      // border or fill would show inside them).
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: p.ink3),
        labelStyle: TextStyle(color: p.ink3),
        floatingLabelStyle: TextStyle(color: p.accent),
        helperStyle: TextStyle(color: p.ink3, fontSize: 13),
        errorStyle: TextStyle(color: p.danger, fontSize: 13),
        prefixIconColor: p.ink3,
        suffixIconColor: p.ink3,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.accent,
        selectionColor: p.accent.withValues(alpha: .22),
        selectionHandleColor: p.accent,
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: Colors.white,
          minimumSize: buttonSize,
          padding: buttonPad,
          textStyle: buttonText,
          shape: pill,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: buttonSize,
          padding: buttonPad,
          textStyle: buttonText,
          shape: pill,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.inputBorder),
          minimumSize: buttonSize,
          padding: buttonPad,
          textStyle: buttonText,
          shape: pill,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: const Size(NexusSize.target, NexusSize.target),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: buttonText,
          shape: pill,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: p.ink2),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: Colors.white,
        elevation: p.isDark ? 0 : 3,
        highlightElevation: p.isDark ? 0 : 4,
        shape: pill,
        extendedTextStyle: buttonText,
        extendedSizeConstraints: const BoxConstraints.tightFor(height: 56),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: NexusSize.navBar,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: p.soft,
        indicatorShape: pill,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: NexusSize.icon,
            color: s.contains(WidgetState.selected) ? p.softInk : p.ink2,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontFamily: AppTypography.sansFamily,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? p.softInk : p.ink2,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: pill,
          backgroundColor: surface,
          foregroundColor: p.ink2,
          selectedBackgroundColor: p.primary,
          selectedForegroundColor: Colors.white,
          side: hairline,
          minimumSize: const Size(48, 40),
          textStyle: const TextStyle(
            fontFamily: AppTypography.sansFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : p.ink3,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.inputFill,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.inputBorder,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? p.primary : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: p.ink3, width: 1.5),
        shape: rounded(6),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.ink3,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.accent.withValues(alpha: .14),
        circularTrackColor: Colors.transparent,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.accent.withValues(alpha: .18),
        thumbColor: p.accent,
        overlayColor: p.accent.withValues(alpha: .12),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: p.primary,
        secondarySelectedColor: p.primary,
        checkmarkColor: Colors.white,
        side: hairline,
        shape: pill,
        labelStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: p.ink2,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.ink2,
        textColor: p.ink,
        titleTextStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: p.ink,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          color: p.ink3,
        ),
        minTileHeight: NexusSize.row,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        shape: rounded(rField),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.isDark ? p.accent : p.primary,
        unselectedLabelColor: p.ink2,
        indicatorColor: p.isDark ? p.accent : p.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: p.glassBorder,
        labelStyle: const TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: AppTypography.sansFamily,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.primary,
        headerForegroundColor: Colors.white,
        shape: rounded(rDialog),
        todayBorder: BorderSide(color: p.accent),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: surface,
        shape: rounded(rDialog),
        dialBackgroundColor: p.inputFill,
        hourMinuteShape: rounded(rField),
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(NexusRadius.sm),
        thickness: const WidgetStatePropertyAll(6),
        thumbColor: WidgetStatePropertyAll(p.ink.withValues(alpha: .22)),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: p.isDark ? const Color(0xFFD93B3B) : p.danger,
        textColor: Colors.white,
      ),
    );
  }
}
