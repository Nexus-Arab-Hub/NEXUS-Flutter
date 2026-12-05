import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import 'nexus_palette.dart';

/// The Material theme, derived from [NexusPalette] so the parts of the app
/// built from stock Material widgets (dialogs, menus, snackbars, bottom
/// sheets, pickers, switches, progress, tooltips) look like the Nexus kit
/// instead of Material's default purple, in light and dark.
///
/// One set of measures for the whole product:
/// * radii: 8 small controls, 12 fields and buttons, 16 cards and menus,
///   20 dialogs, 24 sheet tops;
/// * spacing on a 4 px grid, 16 px between blocks;
/// * text from [NexusText] sizes (12 / 13 / 14 / 15 / 17 / 22).
/// Spacing scale (4 px grid) shared by every screen.
abstract final class NexusSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// Between cards in any list (chats, members, tasks, announcements...).
  static const double listGap = md;

  /// Between blocks of a page (header, search, filters, list).
  static const double blockGap = lg;

  /// Page side margin.
  static const double page = 20;
}

abstract final class NexusMaterialTheme {
  static const double rSmall = 8;
  static const double rField = 12;
  static const double rCard = 16;
  static const double rDialog = 20;
  static const double rSheet = 24;

  static ThemeData of(NexusPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final surface = p.glassTop;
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
      tertiary: p.slate,
      onTertiary: Colors.white,
      error: p.danger,
      onError: p.isDark ? p.ground : Colors.white,
      errorContainer: p.dangerSoft,
      onErrorContainer: p.dangerInk,
      surface: surface,
      onSurface: p.ink,
      onSurfaceVariant: p.ink3,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surface,
      surfaceContainerHighest: p.inputFill,
      outline: p.inputBorder,
      outlineVariant: p.glassBorder,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: p.ink,
      onInverseSurface: p.ground,
      inversePrimary: p.accent,
      // No pink/purple wash on raised surfaces.
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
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
    const buttonText = TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600);
    const buttonSize = Size(64, 44);
    const buttonPad = EdgeInsets.symmetric(horizontal: 18);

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
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.ink,
        ),
      ),
      iconTheme: IconThemeData(color: p.ink2, size: 22),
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
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: p.isDark ? .5 : .14),
        shape: rounded(rDialog),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: p.ink,
        ),
        contentTextStyle: TextStyle(
          fontSize: 14.5,
          height: 1.45,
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
        dragHandleColor: p.inputBorder,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(rSheet)),
        ),
        clipBehavior: Clip.antiAlias,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: p.isDark ? .5 : .14),
        shape: rounded(14, hairline),
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        textStyle: TextStyle(fontSize: 14.5, color: p.ink),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: p.ink),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(8),
          shape: WidgetStatePropertyAll(rounded(14, hairline)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: 6),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(rounded(14, hairline)),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? const Color(0xFF2A2D33) : p.ink,
        contentTextStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: p.isDark ? p.ink : Colors.white,
        ),
        actionTextColor: p.isDark ? p.accent : const Color(0xFFF7B6C4),
        shape: rounded(rField),
        elevation: 4,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF2A2D33) : p.ink,
          borderRadius: BorderRadius.circular(rSmall),
        ),
        textStyle: TextStyle(
          fontSize: 12.5,
          color: p.isDark ? p.ink : Colors.white,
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
        helperStyle: TextStyle(color: p.ink3, fontSize: 12.5),
        errorStyle: TextStyle(color: p.danger, fontSize: 12.5),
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
          shape: rounded(rField),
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
          shape: rounded(rField),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.inputBorder),
          minimumSize: buttonSize,
          padding: buttonPad,
          textStyle: buttonText,
          shape: rounded(rField),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: buttonText,
          shape: rounded(rField),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: p.ink2),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: rounded(rCard),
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
        shape: rounded(5),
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
        selectedColor: p.ink,
        side: hairline,
        shape: rounded(rSmall),
        labelStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: p.ink2,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.ink2,
        textColor: p.ink,
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: p.ink,
        ),
        subtitleTextStyle: TextStyle(fontSize: 13, color: p.ink3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        shape: rounded(rField),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.ink,
        unselectedLabelColor: p.ink3,
        indicatorColor: p.primary,
        dividerColor: p.glassBorder,
        labelStyle: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 14.5,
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
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
        thumbColor: WidgetStatePropertyAll(p.ink.withValues(alpha: .22)),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: p.primary,
        textColor: Colors.white,
      ),
    );
  }
}
