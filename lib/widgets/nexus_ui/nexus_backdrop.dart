
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_palette.dart';
import 'nexus_theme_controller.dart';

/// Page shell of the redesign: animated colour blobs on the ground colour,
/// the light/dark palette (updated atomically) and the status-bar style.
class NexusBackdrop extends StatelessWidget {
  const NexusBackdrop({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) {
        final palette = isDark ? NexusPalette.night : NexusPalette.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: palette.isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: NexusScope(
            palette: palette,
            // One solid background colour (the ambient colour blobs are off).
            child: ColoredBox(color: palette.ground, child: child),
          ),
        );
      },
    );
  }
}

/// Provides the current light/dark palette without painting a
/// background — for chrome such as the bottom navigation bar.
class NexusThemeScope extends StatelessWidget {
  const NexusThemeScope({super.key, required this.builder});

  final Widget Function(BuildContext context, NexusPalette palette) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: NexusThemeController.instance,
      builder: (context, isDark, _) {
        final palette = isDark ? NexusPalette.night : NexusPalette.light;
        return NexusScope(
          palette: palette,
          child: Builder(builder: (context) => builder(context, palette)),
        );
      },
    );
  }
}
