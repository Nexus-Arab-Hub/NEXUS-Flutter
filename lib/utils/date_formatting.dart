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
    return latinDigits(make(locale).format(date));
  } catch (_) {
    return latinDigits(make(null).format(date));
  }
}

/// One digit style across the app: Arabic dates come out of intl with
/// Arabic-Indic digits (١٦), while counts, plurals and the chat clock use
/// 0-9. Mixing both in one row ("٧:٥٩ م" next to "23") reads as a bug, so
/// every formatted date is normalised to 0-9.
String latinDigits(String text) {
  const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final out = StringBuffer();
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    var i = arabicIndic.indexOf(ch);
    if (i < 0) i = persian.indexOf(ch);
    out.write(i < 0 ? ch : '$i');
  }
  return out.toString();
}

/// Calendar days from [from] to [to], both local. Counted in UTC, so a clock
/// change does not make a day 23 or 25 hours long.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// The chat list's time column: today's time ("4:12 PM" / "4:12 م"),
/// "Yesterday", the weekday within a week ("Fri" / "الجمعة"), then the
/// date ("Dec 1", with the year when it isn't this one). Localized; the
/// old model getter was English-only.
String formatChatListTime(
  DateTime time,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final local = time.toLocal();
  final days = calendarDaysBetween(local, at);
  final locale = l10n.localeName;
  if (days <= 0) return formatTimeOfDay(local, locale);
  if (days == 1) return l10n.timeYesterday;
  if (days < 7) return formatWeekdayShort(local, locale);
  return at.year == local.year
      ? _format((l) => DateFormat.MMMd(l), locale, local)
      : _format((l) => DateFormat.yMd(l), locale, local);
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

/// Short weekday ("Fri" / "الجمعة") for the date stamp.
String formatWeekdayShort(DateTime date, String locale) =>
    _format((l) => DateFormat.E(l), locale, date);

/// Short month in sentence case ("Jan" / "يناير") for the date stamp.
String formatMonthAbbrev(DateTime date, String locale) =>
    _format((l) => DateFormat.MMM(l), locale, date);

/// Full date for screen readers ("Friday, December 18, 2026").
String formatFullDate(DateTime date, String locale) =>
    _format((l) => DateFormat.yMMMMEEEEd(l), locale, date);

/// How a deadline reads next to "now", in calendar days.
enum DueDay { earlier, yesterday, today, tomorrow, thisWeek, later }

DueDay dueDay(DateTime deadline, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final local = deadline.toLocal();
  final days = calendarDaysBetween(at, local);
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

/// The day separator inside a chat: "Today", "Yesterday", the full weekday
/// within a week ("Monday" / "الاثنين"), then the date ("Dec 1", with the
/// year when it isn't this one).
String formatChatDay(DateTime date, AppLocalizations l10n, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final local = date.toLocal();
  final days = calendarDaysBetween(local, at);
  final locale = l10n.localeName;
  if (days == 0) return l10n.today;
  if (days == 1) return l10n.timeYesterday;
  if (days > 1 && days < 7) {
    return _format((l) => DateFormat.EEEE(l), locale, local);
  }
  return local.year == at.year
      ? _format((l) => DateFormat.MMMd(l), locale, local)
      : _format((l) => DateFormat.yMMMd(l), locale, local);
}

/// "December 2026" / "ديسمبر 2026": section title of a chat's shared media.
String formatMonthYear(DateTime date, String locale) =>
    _format((l) => DateFormat.yMMMM(l), locale, date);

/// Section of a chat's shared media: "Recent" for the last 7 days, even
/// when the month has just changed, then "This month", then the month.
String mediaDateSection(DateTime date, AppLocalizations l10n, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final local = date.toLocal();
  if (calendarDaysBetween(local, at) <= 7) return l10n.recent;
  if (local.year == at.year && local.month == at.month) return l10n.thisMonth;
  return formatMonthYear(local, l10n.localeName);
}

/// A shared file's date: "Today · 4:12 PM", "Yesterday", "Dec 1, 2026".
String formatMediaDate(DateTime date, AppLocalizations l10n, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final day = formatChatDay(date, l10n, now: at);
  if (day == l10n.today) {
    return l10n.todayAt(formatTimeOfDay(date.toLocal(), l10n.localeName));
  }
  if (day == l10n.timeYesterday) return day;
  return _format((l) => DateFormat.yMMMd(l), l10n.localeName, date.toLocal());
}
