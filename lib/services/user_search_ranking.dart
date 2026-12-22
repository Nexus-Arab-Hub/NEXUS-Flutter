import '../models/chat_models.dart';
import '../models/text_match.dart';

/// Orders user-search results by how well they match [query].
///
/// POST /api/v1/users/search matches the query anywhere in the username,
/// display name or email and returns users alphabetically by username, so a
/// close match can sit below many weak ones. This only reorders what the
/// backend returned — nothing is dropped, so matches made on the (hidden)
/// email still appear, last. Duplicate user ids keep their first occurrence.
///
/// Tiers, best first; ties keep the backend's order:
///  0. display name or username equals the query
///  1. display name or username starts with the query
///  2. a word of the display name, or a username part after `_` `.` `-`,
///     starts with the query
///  3. the query appears anywhere in the display name or username
///  4. no visible match (the backend matched the email)
///
/// Comparisons ignore case, Arabic spelling variants (see [foldArabic]), surrounding/repeated whitespace and a leading
/// `@` on the query or username.
List<ChatUserSummary> rankUserMatches(
  String query,
  Iterable<ChatUserSummary> users,
) {
  final q = _normalize(query);

  final seen = <String>{};
  final unique = <ChatUserSummary>[
    for (final user in users)
      if (user.id.isNotEmpty && seen.add(user.id)) user,
  ];
  if (q.isEmpty) return unique;

  final tiers = <int>[
    for (final user in unique) _tier(q, user.displayName, user.username),
  ];
  final order = List<int>.generate(unique.length, (i) => i)
    ..sort((a, b) {
      final byTier = tiers[a].compareTo(tiers[b]);
      return byTier != 0 ? byTier : a.compareTo(b);
    });
  return [for (final i in order) unique[i]];
}

/// The [people] on this phone who match [query], best first: by name or
/// username in the tiers above, then those whose shared workspace matches.
List<T> matchPeople<T>(
  String query,
  Iterable<T> people, {
  required ({String name, String username, String workspace}) Function(T) of,
}) {
  final q = _normalize(query);
  if (q.isEmpty) return people.toList();
  final tiers = List.generate(5, (_) => <T>[]);
  for (final person in people) {
    final fields = of(person);
    final tier = _tier(q, fields.name, fields.username);
    if (tier == 4 && !_normalize(fields.workspace).contains(q)) continue;
    tiers[tier].add(person);
  }
  return [for (final tier in tiers) ...tier];
}

int _tier(String q, String displayName, String userName) {
  final name = _normalize(displayName);
  final username = _normalize(userName);

  if (name == q || username == q) return 0;
  if (name.startsWith(q) || username.startsWith(q)) return 1;

  final nameWords = name.split(' ');
  final usernameParts = username.split(RegExp(r'[_.\-]'));
  if (nameWords.any((w) => w.startsWith(q)) ||
      usernameParts.any((part) => part.startsWith(q)) ||
      name.contains(' $q')) {
    return 2;
  }

  if (name.contains(q) || username.contains(q)) return 3;
  return 4;
}

String _normalize(String value) {
  var text = foldArabic(value.trim().toLowerCase()).replaceAll(RegExp(r'\s+'), ' ');
  if (text.startsWith('@')) text = text.substring(1).trimLeft();
  return text;
}
