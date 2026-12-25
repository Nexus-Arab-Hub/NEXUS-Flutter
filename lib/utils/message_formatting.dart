import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../models/message_format.dart';

/// Formatting text while it is written. Everything here takes what is in the
/// field and gives what should be in it instead: the markers are ordinary
/// characters, so sending, drafts, copying and undo need nothing special.

const _fence = '```';
const _inline = [
  TextFormat.bold,
  TextFormat.italic,
  TextFormat.underline,
  TextFormat.strikethrough,
  TextFormat.code,
];
final _markersBefore = RegExp(r'[*_~`]+$');
final _markersAfter = RegExp(r'^[*_~`]+');
final _spaceBefore = RegExp(r'[ \t]+$');
final _blank = RegExp(r'\s');
final _quotePrefix = RegExp(r'^> ?');
final _bulletPrefix = RegExp(r'^[-*•] ');
final _numberPrefix = RegExp(r'^[0-9٠-٩]+[.)] ');
final _linePrefix = RegExp(r'^\s*(?:> ?)?(?:[-*•] |[0-9٠-٩]+[.)] )?');

typedef _Range = ({int start, int end});
typedef _Edit = ({int at, int remove, String insert});

/// The formats at the cursor, or of all the selected words.
Set<TextFormat> activeFormats(TextEditingValue value) {
  final text = value.text;
  final (start, end) = _selected(value);
  if (_codeBlockAt(text, start, end) != null) return {TextFormat.codeBlock};

  final active = <TextFormat>{};
  final lines = _filledLines(text, _linesOf(text, start, end));
  for (final format in const [
    TextFormat.bulletList,
    TextFormat.numberedList,
    TextFormat.quote,
  ]) {
    if (lines.isNotEmpty &&
        lines.every(
          (l) => _hasPrefix(text.substring(l.start, l.end), format),
        )) {
      active.add(format);
    }
  }
  if (start == end) return active..addAll(_atCursor(text, start));

  final parts = _wordsIn(text, start, end);
  for (final format in _inline) {
    if (parts.isNotEmpty &&
        parts.every((p) => _around(text, p, format) != null)) {
      active.add(format);
    }
  }
  return active;
}

/// Adds [format] to the selected words, or takes it off when they all have
/// it. With nothing selected it starts for what is typed next, or ends.
TextEditingValue toggleFormat(TextEditingValue value, TextFormat format) {
  final (start, end) = _selected(value);
  final block = _codeBlockAt(value.text, start, end);
  if (format == TextFormat.codeBlock) return _toggleCodeBlock(value, block);
  // Inside code every other marker is only a character.
  if (block != null) return value;
  if (!format.isInline) return _toggleLines(value, format);
  return start == end
      ? _toggleAtCursor(value, format)
      : _toggleSelected(value, format);
}

/// The text as it should be sent: a format still open at the cursor ends
/// after its last word, and one that nothing was typed in is left out.
TextEditingValue finishFormats(TextEditingValue value) {
  final (start, end) = _selected(value);
  if (start != end) return value;
  final text = value.text;
  var before = text.substring(0, start), after = text.substring(start);
  if (before.trimRight().endsWith(_fence) &&
      after.trimLeft().startsWith(_fence) &&
      _codeBlockAt(text, start, end) != null) {
    before = before.trimRight();
    after = after.trimLeft();
    return _collapsed(
      before.substring(0, before.length - 3),
      after.substring(3),
    );
  }
  (before, after, _) = _withoutEmptyPairs(before, after);
  final space = _spaceBefore.firstMatch(before);
  final closing = _markersAfter.firstMatch(after)?[0];
  if (space != null &&
      closing != null &&
      _atCursor(before + after, before.length).isNotEmpty) {
    before = before.substring(0, space.start) + closing + space[0]!;
    after = after.substring(closing.length);
  }
  if (before + after == text) return value;
  return _collapsed(before, after);
}

/// The text of [value] as its formats are read while it is typed, equally
/// long: "*word |*" is still italic, although a space cannot end a format.
String textWhileTyping(TextEditingValue value) {
  final (at, end) = _selected(value);
  final text = value.text;
  if (at != end ||
      at == 0 ||
      at == text.length ||
      !'*_~`'.contains(text[at])) {
    return text;
  }
  var from = at;
  while (from > 0 && (text[from - 1] == ' ' || text[from - 1] == '\t')) {
    from--;
  }
  return from == at
      ? text
      : text.replaceRange(from, at, 'x' * (at - from));
}

/// Keeps a format working while it is typed in: it cannot start with a
/// space, and it goes on in the next line after Enter.
class FormatTypingFormatter extends TextInputFormatter {
  const FormatTypingFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final at = oldValue.selection.baseOffset;
    if (!oldValue.selection.isCollapsed ||
        at < 1 ||
        newValue.text.length != oldValue.text.length + 1 ||
        newValue.selection.baseOffset != at + 1) {
      return newValue;
    }
    final typed = newValue.text[at];
    if (typed != ' ' && typed != '\n') return newValue;
    final before = oldValue.text.substring(0, at);
    final after = oldValue.text.substring(at);
    if (!_markersAfter.hasMatch(after) && typed == ' ' ||
        newValue.text.substring(0, at) != before ||
        newValue.text.substring(at + 1) != after ||
        _codeBlockAt(oldValue.text, at, at) != null) {
      return newValue;
    }
    final (outerBefore, outerAfter, empty) = _withoutEmptyPairs(before, after);
    if (typed == ' ') {
      if (empty.isEmpty || outerBefore.trimRight() != outerBefore) {
        return empty.isEmpty ? newValue : oldValue;
      }
      return outerBefore.isEmpty
          ? oldValue
          : _collapsed(
              '$outerBefore ${_opening(empty)}',
              '${_closing(empty)}$outerAfter',
            );
    }
    final open = _atCursor(outerBefore + outerAfter, outerBefore.length);
    if (open.isEmpty && empty.isEmpty) return newValue;
    final formats = {...open, ...empty};
    return _collapsed(
      '${outerBefore.trimRight()}${_closing(open)}\n${_opening(formats)}',
      '${_closing(empty)}$outerAfter',
    );
  }
}

String _opening(Iterable<TextFormat> formats) => [
  for (final format in _inline)
    if (formats.contains(format)) format.marker,
].join();

String _closing(Iterable<TextFormat> formats) => [
  for (final format in _inline.reversed)
    if (formats.contains(format)) format.marker,
].join();

TextEditingValue _collapsed(String before, String after) => TextEditingValue(
  text: before + after,
  selection: TextSelection.collapsed(offset: before.length),
);

/// The selection, first to last; the end of the text when the field was
/// never touched.
(int, int) _selected(TextEditingValue value) {
  final selection = value.selection;
  return selection.isValid
      ? (selection.start, selection.end)
      : (value.text.length, value.text.length);
}

/// The lines touched by text[start, end).
List<_Range> _linesOf(String text, int start, int end) {
  // A selection ending where a line starts does not include that line.
  if (end > start && text[end - 1] == '\n') end--;
  final lines = <_Range>[];
  var from = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  while (true) {
    var to = text.indexOf('\n', from);
    if (to < 0) to = text.length;
    lines.add((start: from, end: to));
    if (to >= end) return lines;
    from = to + 1;
  }
}

List<_Range> _filledLines(String text, List<_Range> lines) => [
  for (final line in lines)
    if (text.substring(line.start, line.end).trim().isNotEmpty) line,
];

/// The selected words of each line, without the spaces around them and the
/// marks of a list or a quote.
List<_Range> _wordsIn(String text, int start, int end) {
  final parts = <_Range>[];
  for (final line in _linesOf(text, start, end)) {
    final prefix = _linePrefix.firstMatch(text.substring(line.start, line.end))!;
    var from = math.max(start, line.start + prefix.end);
    var to = math.min(end, line.end);
    while (from < to && _blank.hasMatch(text[from])) {
      from++;
    }
    while (to > from && _blank.hasMatch(text[to - 1])) {
      to--;
    }
    if (from < to) parts.add((start: from, end: to));
  }
  return parts;
}

/// The marks of the line that holds [part], in the offsets of [text].
Iterable<FormatMark> _marksAt(String text, _Range part) {
  final line = _linesOf(text, part.start, part.end).first;
  return MessageFormat.marksIn(text.substring(line.start, line.end)).map(
    (m) => (
      format: m.format,
      start: m.start + line.start,
      contentStart: m.contentStart + line.start,
      contentEnd: m.contentEnd + line.start,
      end: m.end + line.start,
    ),
  );
}

FormatMark? _around(String text, _Range part, TextFormat format) {
  for (final mark in _marksAt(text, part)) {
    if (mark.format == format &&
        mark.start <= part.start &&
        mark.end >= part.end) {
      return mark;
    }
  }
  return null;
}

/// The two fences around text[start, end), written or still empty.
(int, int)? _codeBlockAt(String text, int start, int end) {
  if (!text.contains(_fence)) return null;
  var from = 0;
  while (true) {
    final open = text.indexOf(_fence, from);
    if (open < 0 || open + 3 > start) return null;
    final close = text.indexOf(_fence, open + 3);
    if (close < 0) return null;
    if (start <= close) return end <= close ? (open, close) : null;
    from = close + 3;
  }
}

/// Takes away the marker pairs with only the cursor between them.
(String, String, Set<TextFormat>) _withoutEmptyPairs(
  String before,
  String after,
) {
  final empty = <TextFormat>{};
  var found = true;
  while (found) {
    found = false;
    for (final format in _inline) {
      final marker = format.marker;
      if (empty.contains(format) ||
          !before.endsWith(marker) ||
          !after.startsWith(marker)) {
        continue;
      }
      before = before.substring(0, before.length - marker.length);
      after = after.substring(marker.length);
      empty.add(format);
      found = true;
      break;
    }
  }
  return (before, after, empty);
}

/// The formats that text typed at [at] would get.
Set<TextFormat> _atCursor(String text, int at) {
  final line = _linesOf(text, at, at).single;
  final (before, after, active) = _withoutEmptyPairs(
    text.substring(line.start, at),
    text.substring(at, line.end),
  );
  // "**word |**": the space just typed is still inside.
  final words = _markersAfter.hasMatch(after)
      ? before.replaceFirst(_spaceBefore, '')
      : before;
  if (words.isEmpty) return active;
  for (final mark in MessageFormat.marksIn(words + after)) {
    if (mark.contentStart <= words.length && words.length <= mark.contentEnd) {
      active.add(mark.format);
    }
  }
  return active;
}

TextEditingValue _toggleAtCursor(TextEditingValue value, TextFormat format) {
  final text = value.text;
  final (at, _) = _selected(value);
  final marker = format.marker;
  final active = _atCursor(text, at);
  final before = text.substring(0, at), after = text.substring(at);

  if (!active.contains(format)) {
    if (active.contains(TextFormat.code)) return value;
    final wordBefore = MessageFormat.isWordAt(text, at - 1);
    final wordAfter = MessageFormat.isWordAt(text, at);
    if (wordBefore && wordAfter) {
      // In the middle of a word: that word, as markers do not work in it.
      var start = at, end = at;
      while (MessageFormat.isWordAt(text, start - 1)) {
        start--;
      }
      while (MessageFormat.isWordAt(text, end)) {
        end++;
      }
      final done = _toggleSelected(
        value.copyWith(
          selection: TextSelection(baseOffset: start, extentOffset: end),
        ),
        format,
      );
      return done.copyWith(
        selection: TextSelection.collapsed(
          offset: done.selection.start + at - start,
        ),
      );
    }
    return _collapsed(
      '$before${wordBefore ? ' ' : ''}$marker',
      '$marker${wordAfter ? ' ' : ''}$after',
    );
  }

  final closing = _markersAfter.firstMatch(after)?[0] ?? '';
  final closes = _markerIn(closing, format);
  final (_, _, empty) = _withoutEmptyPairs(before, after);
  if (empty.contains(format)) {
    final opening = _markersBefore.firstMatch(before)![0]!;
    final opens = _markerIn(opening, format);
    final from = before.length - opening.length + opens;
    return _collapsed(
      before.replaceRange(from, from + marker.length, ''),
      after.replaceRange(closes, closes + marker.length, ''),
    );
  }
  if (closes >= 0) {
    // At its end: what is typed next is after it.
    final space = _spaceBefore.firstMatch(before)?[0] ?? '';
    return _collapsed(
      before.substring(0, before.length - space.length) + marker + space,
      after.replaceRange(closes, closes + marker.length, ''),
    );
  }
  // Inside it: the words around the cursor lose it.
  final mark = _around(text, (start: at, end: at), format);
  if (mark == null) return value;
  return _apply(value, _removing(mark));
}

/// Where [format]'s marker is in a run of markers, or -1.
int _markerIn(String run, TextFormat format) {
  if (format != TextFormat.italic) return run.indexOf(format.marker);
  // Two asterisks are bold; one, or the third, is italic.
  for (final stars in RegExp(r'\*+').allMatches(run)) {
    if (stars[0]!.length.isOdd) return stars.end - 1;
  }
  return -1;
}

List<_Edit> _removing(FormatMark mark) => [
  (at: mark.start, remove: mark.contentStart - mark.start, insert: ''),
  (at: mark.contentEnd, remove: mark.end - mark.contentEnd, insert: ''),
];

TextEditingValue _toggleSelected(TextEditingValue value, TextFormat format) {
  final text = value.text;
  final marker = format.marker;
  final (start, end) = _selected(value);
  final parts = _wordsIn(text, start, end);
  if (parts.isEmpty) return value;
  final edits = <_Edit>[];

  final around = [for (final part in parts) _around(text, part, format)];
  if (!around.contains(null)) {
    for (var i = 0; i < parts.length; i++) {
      final mark = around[i]!, part = parts[i];
      // Only some of its words: the others keep it.
      final left = text.substring(
        mark.contentStart,
        math.max(mark.contentStart, part.start),
      );
      final right = text.substring(
        math.min(mark.contentEnd, part.end),
        mark.contentEnd,
      );
      final leftWords = left.trimRight(), rightWords = right.trimLeft();
      if (leftWords.length == left.length && left.isNotEmpty ||
          rightWords.length == right.length && right.isNotEmpty) {
        edits.addAll(_removing(mark));
        continue;
      }
      final [open, close] = _removing(mark);
      edits
        ..addAll([
          if (leftWords.isEmpty)
            open
          else
            (
              at: mark.contentStart + leftWords.length,
              remove: 0,
              insert: marker,
            ),
        ])
        ..addAll([
          if (rightWords.isEmpty)
            close
          else
            (
              at: mark.contentEnd - rightWords.length,
              remove: 0,
              insert: marker,
            ),
        ]);
    }
    return _apply(value, edits);
  }

  for (var i = 0; i < parts.length; i++) {
    if (around[i] != null) continue;
    var (:start, :end) = parts[i];
    // Whole words: markers do not work inside one.
    while (MessageFormat.isWordAt(text, start - 1) &&
        MessageFormat.isWordAt(text, start)) {
      start--;
    }
    while (MessageFormat.isWordAt(text, end) &&
        MessageFormat.isWordAt(text, end - 1)) {
      end++;
    }
    final inner = <_Edit>[];
    var inCode = false;
    for (final mark in _marksAt(text, parts[i])) {
      if (mark.end <= start || mark.start >= end) continue;
      if (mark.format == format) {
        // One pair around all of it, instead of the ones inside.
        inner.addAll(_removing(mark));
        start = math.min(start, mark.start);
        end = math.max(end, mark.end);
      } else if (mark.format == TextFormat.code &&
          (mark.start < start || mark.end > end)) {
        inCode = true;
      }
    }
    if (inCode) continue;
    inner.sort((a, b) => a.at.compareTo(b.at));
    edits
      ..add((at: start, remove: 0, insert: marker))
      ..addAll(inner)
      ..add((at: end, remove: 0, insert: marker));
  }
  return edits.isEmpty ? value : _apply(value, edits);
}

bool _hasPrefix(String line, TextFormat format) {
  if (format == TextFormat.quote) return _quotePrefix.hasMatch(line);
  final item = line.replaceFirst(_quotePrefix, '').trimLeft();
  return (format == TextFormat.bulletList ? _bulletPrefix : _numberPrefix)
      .hasMatch(item);
}

TextEditingValue _toggleLines(TextEditingValue value, TextFormat format) {
  final text = value.text;
  final (start, end) = _selected(value);
  final all = _linesOf(text, start, end);
  final filled = _filledLines(text, all);
  // An empty line starts one; among others it is only a gap.
  final lines = filled.isEmpty ? [all.first] : filled;
  final remove = lines.every(
    (l) => _hasPrefix(text.substring(l.start, l.end), format),
  );
  final edits = <_Edit>[];
  var number = 1;
  for (final range in lines) {
    final line = text.substring(range.start, range.end);
    final quote = _quotePrefix.firstMatch(line)?.end ?? 0;
    if (format == TextFormat.quote) {
      edits.add((
        at: range.start,
        remove: remove ? quote : 0,
        insert: remove ? '' : format.marker,
      ));
      continue;
    }
    var at = quote;
    while (at < line.length && _blank.hasMatch(line[at])) {
      at++;
    }
    final item = line.substring(at);
    final old = _bulletPrefix.firstMatch(item) ?? _numberPrefix.firstMatch(item);
    edits.add((
      at: range.start + at,
      remove: old?.end ?? 0,
      insert: remove
          ? ''
          : format == TextFormat.bulletList
          ? format.marker
          : '${number++}. ',
    ));
  }
  return _apply(value, edits);
}

TextEditingValue _toggleCodeBlock(TextEditingValue value, (int, int)? block) {
  final text = value.text;
  if (block != null) {
    final (open, close) = block;
    // With the line breaks that only the fences needed.
    final opens = text.startsWith('\n', open + 3) ? 4 : 3;
    final own = close > open + opens && text[close - 1] == '\n';
    return _apply(value, [
      (at: open, remove: opens, insert: ''),
      (at: own ? close - 1 : close, remove: own ? 4 : 3, insert: ''),
    ]);
  }
  final (start, end) = _selected(value);
  final before = text.substring(0, start), after = text.substring(end);
  final inside = text.substring(start, end);
  if (inside.contains(_fence)) return value;
  final opening =
      '${before.isEmpty || before.endsWith('\n') ? '' : '\n'}$_fence\n';
  final closing =
      '\n$_fence${after.isEmpty || after.startsWith('\n') ? '' : '\n'}';
  final from = before.length + opening.length;
  return TextEditingValue(
    text: '$before$opening$inside$closing$after',
    selection: TextSelection(
      baseOffset: from,
      extentOffset: from + inside.length,
    ),
  );
}

/// [value] with [edits] made, in order of place, the same words selected.
TextEditingValue _apply(TextEditingValue value, List<_Edit> edits) {
  final text = StringBuffer();
  final (start, end) = _selected(value);
  var from = start, to = end, copied = 0;
  for (final edit in edits) {
    text
      ..write(value.text.substring(copied, edit.at))
      ..write(edit.insert);
    copied = edit.at + edit.remove;
    int moved(int at, bool after) => edit.at < at || (after && edit.at == at)
        ? edit.insert.length - math.min(edit.remove, at - edit.at)
        : 0;
    from += moved(start, true);
    // A marker put right after the selection is not part of it.
    to += moved(end, start == end);
  }
  text.write(value.text.substring(copied));
  final reversed =
      value.selection.isValid &&
      value.selection.baseOffset > value.selection.extentOffset;
  return TextEditingValue(
    text: text.toString(),
    selection: TextSelection(
      baseOffset: reversed ? to : from,
      extentOffset: reversed ? from : to,
    ),
  );
}
