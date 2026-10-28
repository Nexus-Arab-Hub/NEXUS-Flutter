import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light / dark choice for the redesigned screens, remembered on device.
///
/// `value == true` means dark mode. Screens listen to it through
/// [NexusBackdrop] so a switch animates every colour at once.
class NexusThemeController extends ValueNotifier<bool> {
  NexusThemeController._() : super(false) {
    _restore();
  }

  static final NexusThemeController instance = NexusThemeController._();

  static const String _prefsKey = 'nexus_dark_mode';

  bool _changedByUser = false;

  bool get isDark => value;

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefsKey);
      if (saved != null && !_changedByUser) value = saved;
    } catch (e) {
      // Preferences unavailable (e.g. widget tests): keep light mode.
      debugPrint('NexusThemeController: could not restore theme: $e');
    }
  }

  Future<void> toggle() async {
    _changedByUser = true;
    value = !value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (e) {
      debugPrint('NexusThemeController: could not save theme: $e');
    }
  }
}
