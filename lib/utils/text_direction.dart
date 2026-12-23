import 'package:flutter/widgets.dart';

/// Arabic, Hebrew, Syriac, Thaana, N'Ko and their presentation forms.
final RegExp _rtlLetter = RegExp(
  r'[֐-ࣿיִ-﷿ﹰ-﻿]',
);
final RegExp _anyLetter = RegExp(r'\p{L}', unicode: true);

/// Direction of [text] from its first strong letter (the rule WhatsApp and
/// Telegram use): "احنا هنقابل new trend" is right-to-left even in the
/// English app, "Meeting بكرة" is left-to-right in the Arabic app. Null
/// when the text has no letters (emoji, numbers, links only).
TextDirection? textDirectionOf(String text) {
  for (final match in _anyLetter.allMatches(text)) {
    return _rtlLetter.hasMatch(match.group(0)!)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }
  return null;
}

/// [textDirectionOf], falling back to the app's direction.
TextDirection contentDirection(BuildContext context, String text) =>
    textDirectionOf(text) ?? Directionality.of(context);

/// How wide [text] is on one line, as a [Text] here would draw it.
double singleLineWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: contentDirection(context, text),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble();
}

final RegExp _digitBeforeExtension = RegExp(r'\d(?=\.[A-Za-z0-9]+$)', unicode: true);

/// "(2).docx", as phones name a second download: brackets with no Arabic
/// letters in them, then the extension.
final RegExp _bracketsAndExtension = RegExp(
  r'\([^()\u0621-\u064A]*\)\.[A-Za-z0-9]+$',
  unicode: true,
);

/// [name] as shown on screen: in an Arabic name ending with a number, plain
/// or in brackets, the number and the extension stay together
/// ("محاضرة 3.pdf", not "محاضرة pdf.3"). Adds invisible marks, so never
/// save or send the result. Show it with [ContentText].
String fileNameForDisplay(String name) =>
    textDirectionOf(name) != TextDirection.rtl
    ? name
    : name
          .replaceFirstMapped(_digitBeforeExtension, (m) => '${m[0]}\u200E')
          // An isolate: a mark alone would leave the brackets right to left.
          .replaceFirstMapped(
            _bracketsAndExtension,
            (m) => '\u2066${m[0]}\u2069',
          );

/// Aligns a single-line label (name, preview) with the app's start edge
/// while its words keep their own order: an Arabic preview in the English
/// list reads correctly but still lines up with the English ones.
TextAlign appStartAlign(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
    ? TextAlign.right
    : TextAlign.left;

/// Text whose words follow their own language's direction (user content:
/// names, messages, titles, descriptions).
///
/// [alignToApp] keeps the text lined up with the app's start edge (lists,
/// cards); otherwise it aligns to its own start (message bubbles).
class ContentText extends StatelessWidget {
  const ContentText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.alignToApp = true,
    this.textAlign,
    this.softWrap,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool alignToApp;
  final TextAlign? textAlign;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    return Text(
      data,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      textDirection: contentDirection(context, data),
      textAlign:
          textAlign ?? (alignToApp ? appStartAlign(context) : TextAlign.start),
    );
  }
}

/// Rebuilds [builder] with the direction of what is typed into [controller],
/// so Arabic typed in the English app (or English in the Arabic app) starts
/// on its own side while the field's icons stay where they are.
///
/// Only rebuilds when the direction changes, not on every keystroke.
class TypingDirection extends StatefulWidget {
  const TypingDirection({
    super.key,
    required this.controller,
    required this.builder,
  });

  final TextEditingController controller;
  final Widget Function(BuildContext context, TextDirection? direction)
  builder;

  @override
  State<TypingDirection> createState() => _TypingDirectionState();
}

class _TypingDirectionState extends State<TypingDirection> {
  TextDirection? _direction;

  @override
  void initState() {
    super.initState();
    _direction = textDirectionOf(widget.controller.text);
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(TypingDirection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _direction = textDirectionOf(widget.controller.text);
    }
  }

  void _onChanged() {
    final next = textDirectionOf(widget.controller.text);
    if (next != _direction) setState(() => _direction = next);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _direction);
}
