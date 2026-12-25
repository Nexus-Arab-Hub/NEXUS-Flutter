import 'package:flutter/material.dart';

import '../core/theme/app_typography.dart';
import '../models/message_format.dart';
import '../utils/message_formatting.dart';
import 'nexus_ui/nexus_ui.dart';

/// Behind a quote or a link card inside my bubble. Darker than the bubble,
/// not lighter: the small text on it stays readable in every chat colour.
const Color kMyBubbleInset = Color(0x29000000);

/// The box behind code in a message, on my bubble or on someone else's.
Color messageCodeBackground(TextStyle message) => message.color == Colors.white
    ? kMyBubbleInset
    : (message.color ?? nexusInkOnLight).withValues(alpha: .08);

/// [style] (null: the message's own, [base]) with the formats of [part].
TextStyle formattedMessageStyle(
  FormattedPart part,
  TextStyle base,
  TextStyle? style,
) {
  var look = style ?? const TextStyle();
  final code = part.has(TextFormat.code);
  if (code || part.has(TextFormat.codeBlock)) {
    look = AppTypography.asCode(look.copyWith(fontSize: base.fontSize));
    // A search match keeps its own colour behind it.
    if (code && look.backgroundColor == null) {
      look = look.copyWith(backgroundColor: messageCodeBackground(base));
    }
  }
  final lines = [
    if (part.has(TextFormat.underline) ||
        look.decoration == TextDecoration.underline)
      TextDecoration.underline,
    if (part.has(TextFormat.strikethrough)) TextDecoration.lineThrough,
  ];
  return look.copyWith(
    fontWeight: part.has(TextFormat.bold) ? FontWeight.w700 : null,
    fontStyle: part.has(TextFormat.italic) ? FontStyle.italic : null,
    decoration: lines.isEmpty ? null : TextDecoration.combine(lines),
    // The theme's own could be dark on dark.
    decorationColor: lines.isEmpty ? null : look.color ?? base.color,
  );
}

/// The message field's text, already looking as it will once it is sent. The
/// markers stay, fainter: the text itself is never changed here, so the
/// cursor, the selection and the keyboard work as in any field.
class MessageTextController extends TextEditingController {
  MessageTextController({super.text});

  /// Longer than anyone types by hand: shown plain, so typing stays quick.
  static const _longest = 10000;

  String? _readText;
  List<FormattedPart> _parts = const [];

  /// Moving the cursor or redrawing the field reads nothing again.
  List<FormattedPart> _partsOf(TextEditingValue value) {
    final text = textWhileTyping(value);
    if (text != _readText) {
      _readText = text;
      _parts = MessageFormat.writtenParts(text);
    }
    return _parts;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final parts = text.length > _longest
        ? const <FormattedPart>[]
        : _partsOf(value);
    if (parts.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final base = style ?? const TextStyle();
    final faint = TextStyle(color: NexusScope.of(context).ink3);
    // The word the keyboard is still working on is underlined.
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final spans = <TextSpan>[];

    void add(int start, int end, TextStyle? look) {
      if (start >= end) return;
      spans.add(TextSpan(text: text.substring(start, end), style: look));
    }

    void addPart(int start, int end, TextStyle? look) {
      final from = composing.start.clamp(start, end);
      final to = composing.end.clamp(start, end);
      if (from >= to) return add(start, end, look);
      add(start, from, look);
      final lines = look?.decoration;
      add(
        from,
        to,
        (look ?? const TextStyle()).copyWith(
          decoration: lines == null
              ? TextDecoration.underline
              : TextDecoration.combine([lines, TextDecoration.underline]),
        ),
      );
      add(to, end, look);
    }

    var at = 0;
    for (final part in parts) {
      addPart(at, part.start, null);
      addPart(
        part.start,
        part.end,
        part.isMarker ? faint : formattedMessageStyle(part, base, null),
      );
      at = part.end;
    }
    addPart(at, text.length, null);
    return TextSpan(style: style, children: spans);
  }
}
