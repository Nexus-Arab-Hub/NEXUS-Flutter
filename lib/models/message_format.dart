/// A message as it is shown: `*word*` is bold, without its asterisks (as in
/// WhatsApp). What is stored, sent, edited and copied keeps them.
///
/// Searching, links and previews all use [text], so what is found is what is
/// seen.
class MessageFormat {
  const MessageFormat._(this.text, this.bold);

  final String text;

  /// The bold parts of [text], in order.
  final List<({int start, int end})> bold;

  // On one line, touching its asterisks, and not part of a word or a sum:
  // "2*3*4", "* item" and "f**k" stay as they were written.
  static final _bold = RegExp(
    r'(?<![\p{L}\p{M}\p{N}*])\*([^\s*](?:[^*\n]*[^\s*])?)\*(?![\p{L}\p{M}\p{N}*])',
    unicode: true,
  );
  static final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
  static final _afterUrl = RegExp('^[.,!?;:\'"“”‘’)\\]}>،؛؟]*\$');

  static MessageFormat of(String raw) {
    final first = raw.indexOf('*');
    if (first < 0 || raw.indexOf('*', first + 1) < 0) {
      return MessageFormat._(raw, const []);
    }
    final urls = _url.allMatches(raw).toList();
    // An asterisk that belongs to a link is never taken out of it.
    bool inLink(int at) => urls.any(
      (u) =>
          at > u.start &&
          at < u.end &&
          !_afterUrl.hasMatch(raw.substring(at + 1, u.end)),
    );
    final shown = StringBuffer();
    final bold = <({int start, int end})>[];
    var copied = 0, from = first;
    while (true) {
      final match = _bold.allMatches(raw, from).firstOrNull;
      if (match == null) break;
      if (inLink(match.start) || inLink(match.end - 1)) {
        from = match.start + 1;
        continue;
      }
      shown.write(raw.substring(copied, match.start));
      final start = shown.length;
      shown.write(match[1]);
      bold.add((start: start, end: shown.length));
      copied = from = match.end;
    }
    if (bold.isEmpty) return MessageFormat._(raw, const []);
    shown.write(raw.substring(copied));
    return MessageFormat._(shown.toString(), bold);
  }
}
