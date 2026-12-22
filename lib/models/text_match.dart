/// Case-insensitive search of [text] for [query]: the start/end offsets of
/// every non-overlapping match, in [text]'s own UTF-16 offsets.
///
/// Both the in-chat search count and the highlight use this, so "N matches"
/// always equals what is highlighted.
///
/// Safe for any script: offsets come from the original text, never from a
/// lower-cased copy whose length can differ (e.g. 'İ' lower-cases to two code
/// units), and a match never starts or ends inside an emoji's surrogate pair.
/// Arabic compares by its letters: see [foldArabic].
List<({int start, int end})> findSearchMatches(String text, String query) {
  final q = query.trim();
  if (q.isEmpty || text.isEmpty) return const [];
  // Digits too: "12" finds "١٢".
  if (_arabic.hasMatch(q) || (_digit.hasMatch(q) && _arabic.hasMatch(text))) {
    return _arabicMatches(text, q);
  }
  if (q.length > text.length) return const [];

  final lowerQuery = q.toLowerCase();
  final lowerText = text.toLowerCase();
  final matches = <({int start, int end})>[];

  if (lowerText.length == text.length && lowerQuery.length == q.length) {
    // Common case: lower-casing kept every offset, so search the copy.
    var from = 0;
    while (true) {
      final index = lowerText.indexOf(lowerQuery, from);
      if (index < 0) break;
      final end = index + lowerQuery.length;
      if (_isBoundary(text, index) && _isBoundary(text, end)) {
        matches.add((start: index, end: end));
        from = end;
      } else {
        from = index + 1;
      }
    }
    return matches;
  }

  // Rare case: compare original-text windows one offset at a time.
  var i = 0;
  while (i + q.length <= text.length) {
    final end = i + q.length;
    if (_isBoundary(text, i) &&
        _isBoundary(text, end) &&
        text.substring(i, end).toLowerCase() == lowerQuery) {
      matches.add((start: i, end: end));
      i = end;
    } else {
      i++;
    }
  }
  return matches;
}

final _digit = RegExp(r'[0-9]');
final _arabic = RegExp(r'[\u0600-\u06FF]');

/// [text] as Arabic is searched: hamza forms count as their plain letter
/// (أ إ آ are ا), ى as ي, ة as ه, and vowel marks and stretching (ـ) are
/// left out. "احمد" then finds "أحمد", as people type it.
String foldArabic(String text) =>
    _arabic.hasMatch(text) ? String.fromCharCodes(text.runes.expand(_fold)) : text;

Iterable<int> _fold(int rune) => switch (rune) {
  // Vowel marks, small Quranic signs and the stretching line.
  >= 0x064B && <= 0x065F || 0x0670 || 0x0640 => const [],
  >= 0x0610 && <= 0x061A || >= 0x06D6 && <= 0x06DC => const [],
  0x0622 || 0x0623 || 0x0625 || 0x0671 => const [0x0627],
  0x0649 || 0x0626 || 0x06CC => const [0x064A],
  0x0624 => const [0x0648],
  0x0629 => const [0x0647],
  0x06A9 => const [0x0643],
  // Arabic and Persian digits.
  >= 0x0660 && <= 0x0669 => [rune - 0x0660 + 0x30],
  >= 0x06F0 && <= 0x06F9 => [rune - 0x06F0 + 0x30],
  _ => [rune],
};

List<({int start, int end})> _arabicMatches(String text, String query) {
  final wanted = foldArabic(query.toLowerCase()).trim().codeUnits;
  if (wanted.isEmpty) return const [];

  // The folded text, and where in [text] each of its units comes from.
  final units = <int>[], starts = <int>[];
  var offset = 0;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    for (final lower in char.toLowerCase().runes) {
      for (final folded in _fold(lower)) {
        for (final unit in String.fromCharCode(folded).codeUnits) {
          units.add(unit);
          starts.add(offset);
        }
      }
    }
    offset += char.length;
  }

  // A letter never matches in part.
  bool boundary(int i) =>
      i == 0 || i == units.length || starts[i] != starts[i - 1];
  final folded = String.fromCharCodes(units);
  final pattern = String.fromCharCodes(wanted);
  final matches = <({int start, int end})>[];
  var from = 0;
  while (true) {
    final index = folded.indexOf(pattern, from);
    if (index < 0) return matches;
    final end = index + pattern.length;
    if (boundary(index) && boundary(end)) {
      // Marks on the last letter belong to the match.
      matches.add((
        start: starts[index],
        end: end == units.length ? text.length : starts[end],
      ));
      from = end;
    } else {
      from = index + 1;
    }
  }
}

/// Whether [text] contains [query], by the same rules as [findSearchMatches].
bool containsSearchMatch(String text, String query) =>
    findSearchMatches(text, query).isNotEmpty;

/// False when [offset] would split a UTF-16 surrogate pair (half an emoji).
bool _isBoundary(String text, int offset) {
  if (offset <= 0 || offset >= text.length) return true;
  final unit = text.codeUnitAt(offset);
  final previous = text.codeUnitAt(offset - 1);
  final splitsPair = (unit & 0xFC00) == 0xDC00 && (previous & 0xFC00) == 0xD800;
  return !splitsPair;
}
