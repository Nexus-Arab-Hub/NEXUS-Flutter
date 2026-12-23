import 'package:flutter/rendering.dart';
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

/// A size such as "2.3 MB" inside the app's own text: in Arabic the number
/// and its unit keep their order ("2.3 MB", not "MB 2.3").
String sizeForDisplay(BuildContext context, String size) =>
    size.isEmpty || Directionality.of(context) != TextDirection.rtl
    ? size
    : '\u2066$size\u2069';

/// The end of a file name worth keeping: a few letters or a number in
/// brackets, then the extension.
final RegExp _fileNameEnd = RegExp(
  r'(?:\([^()]{1,10}\)|[^\s.()]{0,5})(?:\.[A-Za-z0-9]{1,8})?$',
  unicode: true,
);

/// A file's name, shortened in its middle when it does not fit: two
/// versions of one lecture differ at the end ("ملخص…(2).docx").
class FileNameText extends StatelessWidget {
  const FileNameText(this.name, {super.key, this.style, this.maxLines = 1});

  final String name;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return _NoIntrinsicSize(
      child: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            maxLines: maxLines,
            textScaler: MediaQuery.textScalerOf(context),
          );
          final merged = DefaultTextStyle.of(context).style.merge(style);
          bool fits(String text) {
            painter
              ..text = TextSpan(text: fileNameForDisplay(text), style: merged)
              ..textDirection = contentDirection(context, text)
              ..layout(maxWidth: box.maxWidth);
            return !painter.didExceedMaxLines;
          }

          var shown = name;
          if (!fits(name)) {
            final end = _fileNameEnd.stringMatch(name) ?? '';
            final start = name
                .substring(0, name.length - end.length)
                .characters;
            String cut(int n) => '${start.take(n).string.trimRight()}…$end';
            // The longest start that still leaves room for the end.
            var low = 0, high = start.length;
            while (low < high) {
              final middle = (low + high + 1) ~/ 2;
              fits(cut(middle)) ? low = middle : high = middle - 1;
            }
            // No room even for that: the usual cut at the end.
            if (low > 0) shown = cut(low);
          }
          painter.dispose();
          return ContentText(
            fileNameForDisplay(shown),
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: shown == name ? null : name,
          );
        },
      ),
    );
  }
}

/// Lets a [LayoutBuilder] sit in a message bubble, whose [IntrinsicWidth]
/// asks every child for its natural size: this one says it needs none.
class _NoIntrinsicSize extends SingleChildRenderObjectWidget {
  const _NoIntrinsicSize({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNoIntrinsicSize();
}

class _RenderNoIntrinsicSize extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;
}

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
    this.semanticsLabel,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool alignToApp;
  final TextAlign? textAlign;
  final bool? softWrap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Text(
      data,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      semanticsLabel: semanticsLabel,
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
