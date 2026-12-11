import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the app picks light or dark.
enum NexusThemeMode { system, light, dark }

/// Light / dark appearance, remembered on device.
///
/// `value == true` means dark is showing now. By default it follows the
/// phone's own setting ([NexusThemeMode.system]) and changes with it; the
/// user can pin light or dark in Profile. Screens listen through
/// [NexusBackdrop] so a switch updates every colour at once.
class NexusThemeController extends ValueNotifier<bool> {
  NexusThemeController._() : super(_platformIsDark()) {
    _listenToPlatform();
    restored = _restore();
  }

  static final NexusThemeController instance = NexusThemeController._();

  /// Legacy key: a bool written when the only choice was light / dark.
  static const String _legacyKey = 'nexus_dark_mode';
  static const String _modeKey = 'nexus_theme_mode';

  NexusThemeMode _mode = NexusThemeMode.system;
  bool _changedByUser = false;

  /// Completes once the saved choice is showing.
  late final Future<void> restored;

  static const MethodChannel _channel = MethodChannel('nexus/theme');

  /// Tells Android the choice, so the launch screen it draws before Flutter
  /// starts uses the same colours (Android 12+, remembered by the system).
  Future<void> _tellSystem(NexusThemeMode m) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setMode', m.name);
    } catch (_) {
      // Only the launch screen's colour is at stake.
    }
  }

  /// The current choice (system, light or dark).
  final ValueNotifier<NexusThemeMode> mode = ValueNotifier<NexusThemeMode>(
    NexusThemeMode.system,
  );

  bool get isDark => value;

  static bool _platformIsDark() {
    try {
      return PlatformDispatcher.instance.platformBrightness == Brightness.dark;
    } catch (_) {
      return false;
    }
  }

  void _listenToPlatform() {
    try {
      final dispatcher = PlatformDispatcher.instance;
      final previous = dispatcher.onPlatformBrightnessChanged;
      dispatcher.onPlatformBrightnessChanged = () {
        previous?.call();
        if (_mode == NexusThemeMode.system) value = _platformIsDark();
      };
    } catch (_) {}
  }

  void _apply(NexusThemeMode m) {
    _mode = m;
    mode.value = m;
    unawaited(_tellSystem(m));
    value = switch (m) {
      NexusThemeMode.system => _platformIsDark(),
      NexusThemeMode.light => false,
      NexusThemeMode.dark => true,
    };
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_changedByUser) return;
      final saved = prefs.getString(_modeKey);
      if (saved != null) {
        _apply(
          NexusThemeMode.values.firstWhere(
            (m) => m.name == saved,
            orElse: () => NexusThemeMode.system,
          ),
        );
        return;
      }
      // An explicit light / dark pick from before "system" existed.
      final legacy = prefs.getBool(_legacyKey);
      if (legacy != null) {
        _apply(legacy ? NexusThemeMode.dark : NexusThemeMode.light);
      }
    } catch (e) {
      // Preferences unavailable (e.g. widget tests): keep following the
      // platform.
      debugPrint('NexusThemeController: could not restore theme: $e');
    }
  }

  /// Picks system, light or dark, and remembers it.
  Future<void> setMode(NexusThemeMode m) async {
    _changedByUser = true;
    _apply(m);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modeKey, m.name);
      await prefs.remove(_legacyKey);
    } catch (e) {
      debugPrint('NexusThemeController: could not save theme: $e');
    }
  }

  /// Flips what is showing now and pins it (the quick switch on Login).
  Future<void> toggle() =>
      setMode(value ? NexusThemeMode.light : NexusThemeMode.dark);
}
