import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

extension L10nContext on BuildContext {
  /// The UI strings for this context's locale. Falls back to English where
  /// no localizations delegate is installed (widget tests that pump a bare
  /// screen), so a missing delegate never crashes a screen.
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      lookupAppLocalizations(const Locale('en'));
}

/// The language the user picked in Profile, or null to follow the phone.
class AppLocaleController {
  AppLocaleController._();

  static const _key = 'app_locale';

  /// null = the device language (Arabic or English, else English).
  static final ValueNotifier<Locale?> locale = ValueNotifier<Locale?>(null);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_key);
      locale.value = code == null ? null : Locale(code);
    } catch (e) {
      debugPrint('LOCALE: could not read the saved language: $e');
    }
  }

  static Future<void> set(Locale? value) async {
    locale.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, value.languageCode);
      }
    } catch (e) {
      debugPrint('LOCALE: could not save the language: $e');
    }
  }
}

/// Strings for code without a BuildContext (services building error
/// messages): the language the user picked, else the phone's, else English.
AppLocalizations currentL10n() {
  final picked = AppLocaleController.locale.value;
  final device = ui.PlatformDispatcher.instance.locale;
  for (final candidate in [picked, device]) {
    if (candidate == null) continue;
    final supported = AppLocalizations.supportedLocales
        .any((l) => l.languageCode == candidate.languageCode);
    if (supported) {
      return lookupAppLocalizations(Locale(candidate.languageCode));
    }
  }
  return lookupAppLocalizations(const Locale('en'));
}
