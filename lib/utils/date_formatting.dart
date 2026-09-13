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
