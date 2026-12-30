import 'package:flutter/material.dart';

import '../utils/text_direction.dart';

/// Renders the assistant's Markdown replies (bold, italic, code, lists,
/// headings and links) with the app's typography and direction rules.
class AssistantMarkdown extends StatelessWidget {
  const AssistantMarkdown(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = (style ?? theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(height: 1.4);
    final direction = contentDirection(context, text);
    final blocks = _parseBlocks(text);
    final rendered = <Widget>[];
    for (final block in blocks) {
      if (rendered.isNotEmpty) rendered.add(const SizedBox(height: 8));
      switch (block.kind) {
        case _BlockKind.paragraph:
          rendered.add(
            SelectableText.rich(
              TextSpan(children: _inline(block.text, base, colors)),
              textDirection: direction,
            ),
          );
        case _BlockKind.heading:
          final headingStyle = base.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: switch (block.level) {
              1 => 22,
              2 => 19,
              _ => 17,
            },
            height: 1.3,
          );
          rendered.add(
            SelectableText.rich(
              TextSpan(children: _inline(block.text, headingStyle, colors)),
              textDirection: direction,
            ),
          );
        case _BlockKind.bullet:
          rendered.add(
            _listRow(
              context,
              marker: '•',
              indent: block.level,
              spans: _inline(block.text, base, colors),
              direction: direction,
            ),
          );
        case _BlockKind.numbered:
          rendered.add(
            _listRow(
              context,
              marker: '${block.number}.',
              indent: block.level,
              spans: _inline(block.text, base, colors),
              direction: direction,
            ),
          );
        case _BlockKind.code:
          rendered.add(
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  block.text,
                  textDirection: TextDirection.ltr,
                  style: base.copyWith(
                    fontFamily: 'monospace',
                    fontSize: (base.fontSize ?? 14) - 1,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rendered,
    );
  }

  Widget _listRow(
    BuildContext context, {
    required String marker,
    required int indent,
    required List<InlineSpan> spans,
    required TextDirection direction,
  }) {
    final base = DefaultTextStyle.of(context).style;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent * 14.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Text(marker, textDirection: direction, style: base),
          ),
          Expanded(
            child: SelectableText.rich(
              TextSpan(children: spans),
              textDirection: direction,
            ),
          ),
        ],
      ),
    );
  }
}

enum _BlockKind { paragraph, heading, bullet, numbered, code }

class _Block {
  _Block(this.kind, this.text, {this.level = 0, this.number = 0});
  final _BlockKind kind;
  final String text;
  final int level;
  final int number;
}

final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final _bullet = RegExp(r'^(\s*)[-*+•]\s+(.*)$');
final _numbered = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$');
final _fence = RegExp(r'^\s*```');

List<_Block> _parseBlocks(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final blocks = <_Block>[];
  final paragraph = <String>[];
  var code = <String>[];
  var inCode = false;

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final text = paragraph.join('\n').trimRight();
    if (text.trim().isNotEmpty) blocks.add(_Block(_BlockKind.paragraph, text));
    paragraph.clear();
  }

  for (final line in lines) {
    if (inCode) {
      if (_fence.hasMatch(line)) {
        blocks.add(_Block(_BlockKind.code, code.join('\n')));
        code = <String>[];
        inCode = false;
      } else {
        code.add(line);
      }
      continue;
    }
    if (_fence.hasMatch(line)) {
      flushParagraph();
      inCode = true;
      continue;
    }
    if (line.trim().isEmpty) {
      flushParagraph();
      continue;
    }
    final heading = _heading.firstMatch(line);
    if (heading != null) {
      flushParagraph();
      blocks.add(
        _Block(
          _BlockKind.heading,
          heading.group(2)!.trim(),
          level: heading.group(1)!.length,
        ),
      );
      continue;
    }
    final bullet = _bullet.firstMatch(line);
    if (bullet != null) {
      flushParagraph();
      final spaces = bullet.group(1)!.replaceAll('\t', '  ').length;
      blocks.add(
        _Block(_BlockKind.bullet, bullet.group(2)!.trim(), level: spaces ~/ 2),
      );
      continue;
    }
    final numbered = _numbered.firstMatch(line);
    if (numbered != null) {
      flushParagraph();
      final spaces = numbered.group(1)!.replaceAll('\t', '  ').length;
      blocks.add(
        _Block(
          _BlockKind.numbered,
          numbered.group(3)!.trim(),
          level: spaces ~/ 2,
          number: int.tryParse(numbered.group(2)!) ?? 1,
        ),
      );
      continue;
    }
    if (RegExp(r'^\s*([-*_])\s*\1\s*\1[\s\-*_]*$').hasMatch(line)) {
      flushParagraph();
      continue;
    }
    paragraph.add(line);
  }
  if (inCode) blocks.add(_Block(_BlockKind.code, code.join('\n')));
  flushParagraph();
  return blocks;
}

List<InlineSpan> _inline(String text, TextStyle base, ColorScheme colors) {
  final spans = <InlineSpan>[];
  var i = 0;
  final plain = StringBuffer();

  void flush() {
    if (plain.isEmpty) return;
    spans.add(TextSpan(text: plain.toString(), style: base));
    plain.clear();
  }

  while (i < text.length) {
    // Inline code.
    if (text[i] == '`') {
      final end = text.indexOf('`', i + 1);
      if (end > i + 1) {
        flush();
        spans.add(
          TextSpan(
            text: text.substring(i + 1, end),
            style: base.copyWith(
              fontFamily: 'monospace',
              backgroundColor: colors.surfaceContainerHighest,
              fontSize: (base.fontSize ?? 14) - 0.5,
            ),
          ),
        );
        i = end + 1;
        continue;
      }
    }

    // Links: [label](url) - show the label styled like a link.
    if (text[i] == '[') {
      final close = text.indexOf(']', i + 1);
      if (close > i && close + 1 < text.length && text[close + 1] == '(') {
        final end = text.indexOf(')', close + 2);
        if (end > close + 1) {
          flush();
          final label = text.substring(i + 1, close);
          spans.add(
            TextSpan(
              children: _inline(
                label,
                base.merge(
                  TextStyle(
                    color: colors.primary,
                    decoration: TextDecoration.underline,
                    decorationColor: colors.primary,
                  ),
                ),
                colors,
              ),
            ),
          );
          i = end + 1;
          continue;
        }
      }
    }

    // Bold, strikethrough, italic.
    String? matchedMarker;
    for (final marker in const ['**', '__', '~~', '*', '_']) {
      if (text.startsWith(marker, i)) {
        final end = text.indexOf(marker, i + marker.length);
        if (end > i + marker.length) {
          matchedMarker = marker;
          final content = text.substring(i + marker.length, end);
          final style = switch (marker) {
            '**' || '__' => const TextStyle(fontWeight: FontWeight.w700),
            '~~' => const TextStyle(decoration: TextDecoration.lineThrough),
            _ => const TextStyle(fontStyle: FontStyle.italic),
          };
          flush();
          spans.add(
            TextSpan(children: _inline(content, base.merge(style), colors)),
          );
          i = end + marker.length;
          break;
        }
      }
    }
    if (matchedMarker != null) continue;

    plain.write(text[i]);
    i++;
  }
  flush();
  return spans;
}
