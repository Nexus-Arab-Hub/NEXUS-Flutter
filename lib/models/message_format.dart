import 'dart:typed_data';
import 'dart:ui' show TextDirection;

import '../utils/text_direction.dart';

/// What a person can do to message text, and how it is written.
enum TextFormat {
  bold('**'),
  italic('*'),
  underline('__'),
  strikethrough('~~'),
  code('`'),
  codeBlock('```'),
  bulletList('- '),
  numberedList('1. '),
  quote('> ');

  const TextFormat(this.marker);

  /// Typed on both sides of the words, or at the start of the line.
  final String marker;

  /// Written around words of one line (a code block spans lines, the last
  /// three belong to whole lines).
  bool get isInline => index <= code.index;

  int get _bit => 1 << index;
}

/// A part of [MessageFormat.text] whose words all look the same.
class FormattedPart {
  const FormattedPart(this.start, this.end, this._bits);

  final int start;
  final int end;
  final int _bits;

  /// Marks that are not shown once it is sent (only in
  /// [MessageFormat.writtenParts]).
  bool get isMarker => _bits & (_Reader._hidden | _Reader._bullet) != 0;

  bool has(TextFormat format) => _bits & format._bit != 0;
}

/// One format as it was written: the marker is [start, contentStart) and
/// [contentEnd, end), in the offsets of the written text.
typedef FormatMark = ({
  TextFormat format,
  int start,
  int contentStart,
  int contentEnd,
  int end,
});

/// A message as it is shown: `**bold**`, `*italic*`, `__underline__`,
/// `~~strikethrough~~`, `` `code` ``, code blocks between lines of ` ``` `,
/// and lines starting with `- `, `* `, `1. ` or `> `, all without their
/// markers. What is stored, sent, edited and copied keeps them.
///
/// Searching, links and previews all use [text], so what is found is what is
/// seen.
class MessageFormat {
  const MessageFormat._(this.text, this.parts, this.blocks);

  final String text;

  /// The formatted parts of [text], in order and never overlapping: words
  /// that are bold and italic are one part with both.
  final List<FormattedPart> parts;

  /// The quotes and code blocks of [text], in order.
  final List<({int start, int end, TextFormat format})> blocks;

  static final _anyMarker = RegExp(r'[*_~`]|^(?:[ \t]*-|>)', multiLine: true);

  static MessageFormat of(String raw) {
    if (!_anyMarker.hasMatch(raw)) {
      return MessageFormat._(raw, const [], const []);
    }
    final reader = _Reader(raw)..read();
    if (!reader.changed) return MessageFormat._(raw, const [], const []);
    final shown = reader.show(isolateCode: false);
    // Code reads left to right in an Arabic message too.
    return reader.hasCode && textDirectionOf(shown.text) == TextDirection.rtl
        ? reader.show(isolateCode: true)
        : shown;
  }

  /// Every completed format written in [raw], except those of whole lines.
  static List<FormatMark> marksIn(String raw) =>
      (_Reader(raw)..read()).marks;

  /// The formatted parts and the markers of [raw] itself, in its own
  /// offsets: for the field it is written in, which keeps the markers.
  static List<FormattedPart> writtenParts(String raw) {
    if (!_anyMarker.hasMatch(raw)) return const [];
    final reader = _Reader(raw)..read();
    return reader.changed ? reader.written() : const [];
  }

  /// Whether the character of [text] at [at] is part of a word. Markers do
  /// not work inside words, so "2*3*4" and "my__file__name" stay as written.
  static bool isWordAt(String text, int at) =>
      at >= 0 && at < text.length && _word.hasMatch(text[at]);
  static final _word = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);
}

class _Reader {
  _Reader(this.raw) : _look = Uint16List(raw.length);

  final String raw;
  final List<FormatMark> marks = [];
  bool changed = false;
  bool hasCode = false;

  /// For each character: the bits of its formats, and those below.
  final Uint16List _look;
  static const _hidden = 1 << 12;

  /// The formats of words, up to [TextFormat.codeBlock].
  static const _words = (1 << 6) - 1;
  static const _bullet = 1 << 13;

  /// Not read for markers: inside code or a link.
  static const _literal = 1 << 14;

  /// Where a code block written in the middle of a line gets its own.
  final Set<int> _breaks = {};

  static final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);

  /// What follows a link without being part of it.
  static const _afterUrl = '.,!?;:\'"“”‘’)]}>،؛؟*_~`';
  static final _space = RegExp(r'\s');
  static final _inlineCode = RegExp('`([^`\n]+)`');
  static final _markers = RegExp(r'[*_~]+');
  static final _listItem = RegExp(r'[ \t]*[-*](?=[ \t]+\S)');
  static final _fenceStart = RegExp(r'(?:([A-Za-z+#]{1,12}))?[ \t]*\n');
  static final _fenceEnd = RegExp(r'\n[ \t]*$');
  static const _languages = {
    'bash', 'c', 'cpp', 'cs', 'csharp', 'css', 'dart', 'diff', 'go', 'html',
    'java', 'javascript', 'js', 'json', 'jsx', 'kotlin', 'php', 'python', 'py',
    'ruby', 'rust', 'sh', 'shell', 'sql', 'swift', 'text', 'ts', 'tsx',
    'txt', 'typescript', 'xml', 'yaml', 'yml', 'c++', 'c#', //
  };

  void _add(int start, int end, int bits) {
    for (var i = start; i < end; i++) {
      _look[i] |= bits;
    }
  }

  void _mark(TextFormat format, int start, int from, int to, int end) {
    marks.add((
      format: format,
      start: start,
      contentStart: from,
      contentEnd: to,
      end: end,
    ));
    _add(start, from, _hidden);
    _add(from, to, format._bit);
    _add(to, end, _hidden);
    changed = true;
  }

  bool _isSpace(int at) =>
      at < 0 || at >= raw.length || _space.hasMatch(raw[at]);

  void read() {
    _readCodeBlocks();
    for (final link in _url.allMatches(raw)) {
      var end = link.end;
      while (end > link.start && _afterUrl.contains(raw[end - 1])) {
        end--;
      }
      _add(link.start, end, _literal);
    }
    var start = 0;
    var inQuote = false;
    while (start < raw.length) {
      var end = raw.indexOf('\n', start);
      if (end < 0) end = raw.length;
      inQuote = _readLine(start, end, inQuote);
      start = end + 1;
    }
  }

  void _readCodeBlocks() {
    const fence = '```';
    var open = raw.indexOf(fence);
    while (open >= 0) {
      final close = raw.indexOf(fence, open + 3);
      if (close < 0) return;
      var from = open + 3, to = close;
      if (raw.substring(from, to).trim().isEmpty) {
        open = close;
        continue;
      }
      final first = _fenceStart.matchAsPrefix(raw, from);
      if (first != null && first.end <= to) {
        final language = first[1];
        if (language == null || _languages.contains(language.toLowerCase())) {
          if (raw.substring(first.end, to).trim().isNotEmpty) from = first.end;
        }
      }
      to = from + raw.substring(from, to).replaceFirst(_fenceEnd, '').length;
      _mark(TextFormat.codeBlock, open, from, to, close + 3);
      _add(open, close + 3, _literal);
      hasCode = true;
      var before = open - 1;
      while (before >= 0 && raw[before] != '\n' && _isSpace(before)) {
        before--;
      }
      if (before >= 0 && raw[before] != '\n') _breaks.add(from);
      var after = close + 3;
      while (after < raw.length && raw[after] != '\n' && _isSpace(after)) {
        after++;
      }
      if (after < raw.length && raw[after] != '\n') {
        _add(close + 3, after, _hidden);
        _breaks.add(after);
      }
      open = raw.indexOf(fence, close + 3);
    }
  }

  /// Reads raw[start, end), one line. True when it is part of a quote.
  bool _readLine(int start, int end, bool afterQuote) {
    var from = start;
    var quoted = false;
    if (from < end && _look[from] & _literal == 0) {
      if (raw[from] == '>') {
        final empty = raw.substring(from + 1, end).trim().isEmpty;
        // An empty line belongs to the quote it is in.
        if (empty ? afterQuote : _isSpace(from + 1)) {
          quoted = true;
          from = empty ? end : from + 2;
          _add(start, from, _hidden);
          // With its line breaks, so that its lines are one block.
          _add(start, end, TextFormat.quote._bit);
          if (afterQuote) _add(start - 1, start, TextFormat.quote._bit);
          changed = true;
        }
      }
      final item = _listItem.matchAsPrefix(raw, from);
      if (item != null && item.end < end) {
        _look[item.end - 1] |= _bullet;
        from = item.end;
        changed = true;
      }
    }
    _readWords(from, end);
    return quoted;
  }

  void _readWords(int from, int end) {
    if (from >= end) return;
    final line = raw.substring(from, end);
    if (line.contains('`')) {
      var at = 0;
      while (at < line.length) {
        final code = _inlineCode.allMatches(line, at).firstOrNull;
        if (code == null) break;
        final start = from + code.start, stop = from + code.end;
        if (_look[start] & _literal != 0 ||
            code[1]!.trim().isEmpty ||
            MessageFormat.isWordAt(raw, start - 1) ||
            MessageFormat.isWordAt(raw, stop)) {
          // Its second mark may open the next one.
          at = code.end - 1;
          continue;
        }
        _mark(TextFormat.code, start, start + 1, stop - 1, stop);
        _add(start, stop, _literal);
        hasCode = true;
        at = code.end;
      }
    }

    // Each format's last opening marker that still waits for its end.
    final open = <TextFormat, ({int start, int end})>{};
    for (final found in _markers.allMatches(line)) {
      final start = from + found.start, stop = from + found.end;
      if (_look[start] & _literal != 0) continue;
      final spaceBefore = start == from || _isSpace(start - 1);
      final spaceAfter = _isSpace(stop);
      final opens = !spaceAfter && !MessageFormat.isWordAt(raw, start - 1);
      final ends = !MessageFormat.isWordAt(raw, stop);
      for (final (format, at) in _formatsOf(start, stop)) {
        final length = format.marker.length;
        final opened = open[format];
        // Phone keyboards add a space after a word: "**word **" still ends.
        // A single asterisk after a space is more likely a sum.
        if (opened != null &&
            ends &&
            (!spaceBefore || (length > 1 && spaceAfter))) {
          _mark(format, opened.start, opened.end, at, at + length);
          open.remove(format);
        } else if (opens) {
          open[format] = (start: at, end: at + length);
        }
      }
    }
  }

  /// The formats written by the markers raw[start, end), and where each is.
  Iterable<(TextFormat, int)> _formatsOf(int start, int end) sync* {
    var at = start;
    while (at < end) {
      var next = at + 1;
      while (next < end && raw[next] == raw[at]) {
        next++;
      }
      switch ((raw[at], next - at)) {
        case ('*', 1):
          yield (TextFormat.italic, at);
        case ('*', 2):
          yield (TextFormat.bold, at);
        case ('*', 3):
          yield (TextFormat.bold, at);
          yield (TextFormat.italic, at + 2);
        case ('_', 2):
          yield (TextFormat.underline, at);
        case ('~', 2):
          yield (TextFormat.strikethrough, at);
      }
      at = next;
    }
  }

  List<FormattedPart> written() {
    const words = _words;
    int lookAt(int i) {
      final marker = _look[i] & (_hidden | _bullet);
      return marker != 0 ? marker : _look[i] & words;
    }

    final parts = <FormattedPart>[];
    var start = 0;
    for (var i = 0; i < raw.length; i++) {
      final look = lookAt(i);
      if (i + 1 < raw.length && lookAt(i + 1) == look) continue;
      if (look != 0) parts.add(FormattedPart(start, i + 1, look));
      start = i + 1;
    }
    return parts;
  }

  /// Code of plain words needs no help to read left to right.
  static final _plainCode = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9 _.\-]*[A-Za-z0-9])?$',
  );

  /// Of the code block whose first shown line is at [from].
  int _longestLine(int from) {
    var longest = 0, length = 0;
    for (var i = from; i < raw.length; i++) {
      if (_look[i] & TextFormat.codeBlock._bit == 0) break;
      length = raw[i] == '\n' ? 0 : length + 1;
      if (length > longest) longest = length;
    }
    return longest;
  }

  MessageFormat show({required bool isolateCode}) {
    final code = TextFormat.code._bit | TextFormat.codeBlock._bit;
    const words = _words;
    final text = StringBuffer();
    final parts = <FormattedPart>[];
    final blocks = <({int start, int end, TextFormat format})>[];
    var partBits = 0, partStart = 0, blockBit = 0, blockStart = 0;
    var isolated = false;
    var lineWidth = 0, padding = 0;

    void endIsolate() {
      if (isolated) text.write('${'\u00A0' * padding}\u2069');
      isolated = false;
    }

    void setPart(int bits) {
      if (bits == partBits) return;
      if (partBits != 0 && text.length > partStart) {
        parts.add(FormattedPart(partStart, text.length, partBits));
      }
      partBits = bits;
      partStart = text.length;
    }

    void setBlock(int bit) {
      if (bit == blockBit) return;
      if (blockBit != 0 && text.length > blockStart) {
        blocks.add((
          start: blockStart,
          end: text.length,
          format: blockBit == TextFormat.quote._bit
              ? TextFormat.quote
              : TextFormat.codeBlock,
        ));
      }
      blockBit = bit;
      blockStart = text.length;
      lineWidth = 0;
    }

    for (var i = 0; i < raw.length; i++) {
      final look = _look[i];
      if (_breaks.contains(i)) {
        endIsolate();
        setPart(0);
        setBlock(0);
        text.write('\n');
      }
      final block =
          look & (TextFormat.quote._bit | TextFormat.codeBlock._bit);
      if (look & _hidden != 0) {
        // An empty line of a quote has only its marker.
        if (block == TextFormat.quote._bit) {
          endIsolate();
          setPart(0);
          setBlock(block);
        }
        continue;
      }
      final newLine = raw[i] == '\n';
      if (isolated && (look & code == 0 || newLine)) endIsolate();
      setPart(look & words);
      setBlock(block);
      if (isolateCode &&
          !newLine &&
          look & code != 0 &&
          (i == 0 || _look[i - 1] & code == 0 || raw[i - 1] == '\n')) {
        var end = i;
        while (end < raw.length && _look[end] & code != 0 && raw[end] != '\n') {
          end++;
        }
        final inBlock = look & TextFormat.codeBlock._bit != 0;
        if (inBlock && lineWidth == 0) lineWidth = _longestLine(i);
        // The lines of a block start under each other, although an Arabic
        // message is set from the right: all are made equally long. Lines
        // too long for a phone would only wrap.
        padding = inBlock && lineWidth <= 32 ? lineWidth - (end - i) : 0;
        if (padding > 0 || !_plainCode.hasMatch(raw.substring(i, end))) {
          text.write('\u2066');
          isolated = true;
        }
      }
      text.write(look & _bullet != 0 ? '•' : raw[i]);
    }
    endIsolate();
    setPart(0);
    setBlock(0);
    return MessageFormat._(text.toString(), parts, blocks);
  }
}
