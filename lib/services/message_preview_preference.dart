import 'package:shared_preferences/shared_preferences.dart';

/// "Show message previews" in closed-app chat pushes, as last confirmed by
/// the server for one account on this installation.
///
/// Account-scoped: two people signing in on the same phone each keep their
/// own choice. Nothing saved means "never chosen here": the registration
/// then omits the field and the server keeps (or defaults) its value.
class MessagePreviewPreference {
  MessagePreviewPreference._();

  static const String _prefix = 'push_message_previews_v1.';

  /// Shown when nothing was confirmed yet (new and upgraded installs).
  static const bool defaultValue = true;

  static String _key(String accountId) => '$_prefix$accountId';

  /// The confirmed choice for [accountId], or null if none was made here.
  static Future<bool?> savedFor(String accountId) async {
    if (accountId.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key(accountId));
  }

  /// Saves [value] for [accountId]; call only after the server confirmed it.
  static Future<void> save(String accountId, bool value) async {
    if (accountId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(accountId), value);
  }
}
