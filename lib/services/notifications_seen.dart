import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/home_models.dart';

/// When the user last looked at the notifications page, so the bell can
/// show a dot for announcements posted since. The backend has no
/// notifications or read-state API; this is kept on the device.
class NotificationsSeen {
  NotificationsSeen._();

  static const String _key = 'notifications_seen_at_ms';

  /// The last time seen; null until [load] ran. Home listens to it, so the
  /// dot clears as soon as the notifications page is opened.
  static final ValueNotifier<DateTime?> seenAt = ValueNotifier(null);

  /// Reads the stored time. The first run stores "now": a new install
  /// shouldn't greet the user with a dot for every old announcement.
  static Future<DateTime> load({DateTime Function()? clock}) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getInt(_key);
    final at = stored != null
        ? DateTime.fromMillisecondsSinceEpoch(stored, isUtc: true)
        : (clock ?? DateTime.now)().toUtc();
    if (stored == null) await prefs.setInt(_key, at.millisecondsSinceEpoch);
    if (seenAt.value == null || seenAt.value!.isBefore(at)) seenAt.value = at;
    return seenAt.value!;
  }

  /// The notifications page was shown with everything up to [at].
  static Future<void> markSeen(DateTime at) async {
    final utc = at.toUtc();
    if (seenAt.value != null && !utc.isAfter(seenAt.value!)) return;
    seenAt.value = utc;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, utc.millisecondsSinceEpoch);
  }

  /// Whether any dated announcement is newer than [seen].
  static bool hasNew(Iterable<Announcement> announcements, DateTime? seen) {
    if (seen == null) return false;
    return announcements.any((a) => a.postedAtKnown && a.postedAt.isAfter(seen));
  }
}
