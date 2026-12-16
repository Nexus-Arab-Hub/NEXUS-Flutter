import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';

// Small, dependency-free date/time formatting helpers.
// Kept separate so models and widgets can share the same logic.

const List<String> _kWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> _kMonthsAbbrev = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

String monthAbbrev(int month) => _kMonthsAbbrev[month - 1];

String _ordinalSuffix(int day) {
  if (day >= 11 && day <= 13) return 'th';
  switch (day % 10) {
    case 1:
      return 'st';
    case 2:
      return 'nd';
    case 3:
      return 'rd';
    default:
      return 'th';
  }
}

/// Produces text like "Today is Monday, Oct 23rd"
String formatGreetingDate(DateTime date) {
  final weekday = _kWeekdays[date.weekday - 1];
  final month = monthAbbrev(date.month);
  final month0 = month[0] + month.substring(1).toLowerCase();
  final day = date.day;
  return 'Today is $weekday, $month0 $day${_ordinalSuffix(day)}';
}

/// Produces text like "10:30 AM"
String formatTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

/// Produces text like "10:30 AM - 12:00 PM"
String formatTimeRange(DateTime start, DateTime end) =>
    '${formatTime(start)} - ${formatTime(end)}';

/// Produces text like "2h ago", "3d ago", "Just now"
String formatTimeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${(diff.inDays / 7).floor()}w ago';
}

/// Produces text like "23h remaining" or "4 days left"
String formatDeadlineRemaining(DateTime dueDate) {
  final diff = dueDate.difference(DateTime.now());
  if (diff.isNegative) return 'Overdue';
  if (diff.inHours < 24) return '${diff.inHours}h remaining';
  final days = diff.inDays;
  return days == 1 ? '1 day left' : '$days days left';
}

/// A deadline is "urgent" (matches the original red styling) when it's
/// due within the next 24 hours.
bool isDeadlineUrgent(DateTime dueDate) {
  final diff = dueDate.difference(DateTime.now());
  return !diff.isNegative && diff.inHours <= 24;
}

// ------------------------------------------------------------------
// Locale-aware formats (Arabic / English). One format per purpose, used
// on every screen: activity time is relative, deadlines are absolute with
// a time, and the Home date is short enough not to be cut off.
// ------------------------------------------------------------------

/// "Fri, Nov 28" / "الجمعة، ٢٨ نوفمبر". Replaces "Today is Friday, Nov 28th",
/// which was truncated on a 1080 px phone.
String formatShortDate(DateTime date, String locale) =>
    _format((l) => DateFormat.MMMEd(l), locale, date);

/// [make] for [locale], or for intl's built-in default locale when that
/// locale's date data isn't loaded (screens pumped without the app's
/// localization delegates, e.g. in widget tests). The app itself loads
/// English and Arabic data through GlobalMaterialLocalizations.
String _format(
  DateFormat Function(String? locale) make,
  String locale,
  DateTime date,
) {
  try {
    return make(locale).format(date);
  } catch (_) {
    return make(null).format(date);
  }
}

/// "11:58 PM" / "١١:٥٨ م".
String formatTimeOfDay(DateTime date, String locale) =>
    _format((l) => DateFormat.jm(l), locale, date.toLocal());

/// Deadlines always show date and time: "Sun, Nov 23 · 11:58 PM"; the
/// year is added when it isn't the current one.
String formatDeadlineDate(DateTime date, String locale, {DateTime? now}) {
  final local = date.toLocal();
  final thisYear = (now ?? DateTime.now()).year == local.year;
  final day = thisYear
      ? _format((l) => DateFormat.MMMEd(l), locale, local)
      : _format((l) => DateFormat.yMMMEd(l), locale, local);
  return '$day · ${formatTimeOfDay(local, locale)}';
}

/// Activity (posted, sent, graded): "Just now", "5 min ago", "3 hours ago",
/// "Yesterday", "4 days ago", then the date ("Nov 22", or "Nov 22, 2025").
String formatActivityTime(
  DateTime time,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final local = time.toLocal();
  final diff = at.difference(local);
  if (diff.inMinutes < 1) return l10n.timeJustNow;
  if (diff.inMinutes < 60) return l10n.timeMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return l10n.timeHoursAgo(diff.inHours);
  if (diff.inDays < 2) return l10n.timeYesterday;
  if (diff.inDays < 7) return l10n.timeDaysAgo(diff.inDays);
  return at.year == local.year
      ? _format((l) => DateFormat.MMMd(l), l10n.localeName, local)
      : _format((l) => DateFormat.yMMMd(l), l10n.localeName, local);
}

/// Time left until [dueDate]: "Overdue", "5 hours left", "3 days left".
String formatTimeLeft(DateTime dueDate, AppLocalizations l10n, {DateTime? now}) {
  final diff = dueDate.difference(now ?? DateTime.now());
  if (diff.isNegative) return l10n.stageOverdue;
  if (diff.inHours < 24) return l10n.timeHoursLeft(diff.inHours);
  return l10n.timeDaysLeft(diff.inDays);
}

/// "NOV" / "نوفمبر" for the deadline date tile.
String formatMonthShort(DateTime date, String locale) =>
    _format((l) => DateFormat.MMM(l), locale, date).toUpperCase();

/// How a deadline reads next to "now", in calendar days.
enum DueDay { earlier, yesterday, today, tomorrow, thisWeek, later }

DueDay dueDay(DateTime deadline, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final local = deadline.toLocal();
  final days = DateTime(local.year, local.month, local.day)
      .difference(DateTime(at.year, at.month, at.day))
      .inDays;
  if (days < -1) return DueDay.earlier;
  if (days == -1) return DueDay.yesterday;
  if (days == 0) return DueDay.today;
  if (days == 1) return DueDay.tomorrow;
  if (days < 7) return DueDay.thisWeek;
  return DueDay.later;
}

/// Deadlines as Google Classroom words them: "Today · 11:59 PM",
/// "Tomorrow · 9:00 AM", "Fri · 11:59 PM" within the week,
/// "Yesterday · 11:59 PM", else the full date ("Sun, Nov 23 · 11:58 PM").
String formatRelativeDeadline(
  DateTime deadline,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  final local = deadline.toLocal();
  final locale = l10n.localeName;
  final time = formatTimeOfDay(local, locale);
  return switch (dueDay(local, now: now)) {
    DueDay.today => l10n.todayAt(time),
    DueDay.tomorrow => l10n.tomorrowAt(time),
    DueDay.yesterday => l10n.yesterdayAt(time),
    DueDay.thisWeek =>
      '${_format((l) => DateFormat.E(l), locale, local)} · $time',
    _ => formatDeadlineDate(local, locale, now: now),
  };
}
