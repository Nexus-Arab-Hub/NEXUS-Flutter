/// Case-insensitive search of [text] for [query]: the start/end offsets of
/// every non-overlapping match, in [text]'s own UTF-16 offsets.
///
/// Both the in-chat search count and the highlight use this, so "N matches"
/// always equals what is highlighted.
///
/// Safe for any script: offsets come from the original text, never from a
/// lower-cased copy whose length can differ (e.g. 'İ' lower-cases to two code
/// units), and a match never starts or ends inside an emoji's surrogate pair.
/// Scripts without case (Arabic, emoji) compare exactly.
List<({int start, int end})> findSearchMatches(String text, String query) {
  final q = query.trim();
  if (q.isEmpty || text.isEmpty || q.length > text.length) return const [];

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
