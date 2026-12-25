import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Message text with its time (and ticks) in the bottom end corner, laid
/// out as WhatsApp does:
///  • on the last line, after the text, when there is room;
///  • otherwise on a line of its own, still in the bottom end corner.
///
/// The corner is the app's end side (right in English, left in Arabic), so
/// the time stays in the same place whatever language the message is in.
///
/// [fill] makes it take all the width its parent offers, as under a reply
/// quote that is wider than the text: the time then still sits in the
/// bubble's corner instead of after the text.
/// A part of the text drawn as a block of its own, behind the words: a box
/// as wide as the message (code), or a bar where its lines start (a quote).
@immutable
class TextBlockMark {
  const TextBlockMark(this.start, this.end, this.color, {this.bar = false});

  final int start;
  final int end;
  final Color color;
  final bool bar;

  @override
  bool operator ==(Object other) =>
      other is TextBlockMark &&
      other.start == start &&
      other.end == end &&
      other.color == color &&
      other.bar == bar;

  @override
  int get hashCode => Object.hash(start, end, color, bar);
}

class TextWithMeta extends MultiChildRenderObjectWidget {
  TextWithMeta({
    super.key,
    required InlineSpan text,
    required TextDirection textDirection,
    required Widget meta,
    TextScaler textScaler = TextScaler.noScaling,
    this.fill = false,
    this.gap = 8,
    this.blocks = const [],
  }) : super(children: [
          RichText(
            text: text,
            textDirection: textDirection,
            textScaler: textScaler,
            // The paragraph is as wide as its longest line, not the parent.
            textWidthBasis: TextWidthBasis.longestLine,
          ),
          meta,
        ]);

  final bool fill;
  final double gap;
  final List<TextBlockMark> blocks;

  @override
  RenderTextWithMeta createRenderObject(BuildContext context) =>
      RenderTextWithMeta(
        fill: fill,
        gap: gap,
        direction: Directionality.of(context),
      )..blocks = blocks;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTextWithMeta renderObject,
  ) {
    renderObject
      ..fill = fill
      ..gap = gap
      ..direction = Directionality.of(context)
      ..blocks = blocks;
  }
}

class TextWithMetaParentData extends ContainerBoxParentData<RenderBox> {}

/// Whether two boxes of a paragraph sit on the same line: they share more
/// than half of the shorter one's height. Lines of a paragraph do not
/// overlap, while words of one line in different fonts do.
@visibleForTesting
bool sameTextLine(TextBox a, TextBox b) {
  final overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
  final shorter = math.min(a.bottom - a.top, b.bottom - b.top);
  return overlap > shorter / 2;
}

class RenderTextWithMeta extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, TextWithMetaParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, TextWithMetaParentData> {
  RenderTextWithMeta({
    required bool fill,
    required double gap,
    required TextDirection direction,
  }) : _fill = fill, // ignore: prefer_initializing_formals
       _gap = gap, // ignore: prefer_initializing_formals
       _direction = direction; // ignore: prefer_initializing_formals

  bool _fill;
  set fill(bool value) {
    if (value == _fill) return;
    _fill = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  /// The app's direction: the time sits at its end.
  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  List<TextBlockMark> _blocks = const [];
  set blocks(List<TextBlockMark> value) {
    if (listEquals(value, _blocks)) return;
    _blocks = value;
    markNeedsLayout();
  }

  /// What is drawn behind the text, from the last layout.
  final List<(RRect, Color)> blockShapes = [];

  /// How far a block reaches into the bubble's own padding.
  static const _blockReach = 6.0;

  void _layoutBlocks(RenderParagraph text, int length) {
    blockShapes.clear();
    final offset = (text.parentData! as TextWithMetaParentData).offset;
    for (final block in _blocks) {
      if (block.start >= length) continue;
      final boxes = text.getBoxesForSelection(
        TextSelection(
          baseOffset: block.start,
          extentOffset: math.min(block.end, length),
        ),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isEmpty) continue;
      var top = boxes.first.top, bottom = boxes.first.bottom;
      for (final box in boxes) {
        top = math.min(top, box.top);
        bottom = math.max(bottom, box.bottom);
      }
      top += offset.dy;
      bottom += offset.dy;
      final rtl = text.textDirection == TextDirection.rtl;
      final barAt = rtl
          ? offset.dx + text.size.width + _blockReach - 3
          : offset.dx - _blockReach;
      blockShapes.add((
        block.bar
            ? RRect.fromLTRBR(
                barAt,
                top,
                barAt + 3,
                bottom,
                const Radius.circular(1.5),
              )
            : RRect.fromLTRBR(
                -_blockReach,
                top,
                size.width + _blockReach,
                bottom,
                const Radius.circular(6),
              ),
        block.color,
      ));
    }
  }

  /// Where the time went in the last layout (for tests).
  bool metaInline = false;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! TextWithMetaParentData) {
      child.parentData = TextWithMetaParentData();
    }
  }

  RenderParagraph get _text => firstChild! as RenderParagraph;
  RenderBox get _meta => lastChild!;

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
        _text.getMinIntrinsicWidth(height),
        _meta.getMaxIntrinsicWidth(height),
      );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _text.getMaxIntrinsicWidth(height) +
      _gap +
      _meta.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _text.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _text.getMaxIntrinsicHeight(width) + _meta.getMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    // Without laying the text out its last line is unknown: assume the
    // time needs a line of its own (the larger of the two answers).
    final text = _text.getDryLayout(
      BoxConstraints(maxWidth: constraints.maxWidth),
    );
    final meta = _meta.getDryLayout(const BoxConstraints());
    final width = _fill && constraints.hasBoundedWidth
        ? constraints.maxWidth
        : math.max(text.width, meta.width);
    return constraints.constrain(Size(width, text.height + meta.height));
  }

  @override
  void performLayout() {
    final maxWidth = constraints.maxWidth;
    final meta = _meta..layout(const BoxConstraints(), parentUsesSize: true);
    final text = _text
      ..layout(BoxConstraints(maxWidth: maxWidth), parentUsesSize: true);
    final metaW = meta.size.width;
    final metaH = meta.size.height;
    final textW = text.size.width;
    final textH = text.size.height;
    final appRtl = _direction == TextDirection.rtl;
    final sameDirection = text.textDirection == _direction;

    // Lines of the text, from the boxes covering all of it.
    final length = text.text.toPlainText(includeSemanticsLabels: false).length;
    final boxes = length == 0
        ? const <TextBox>[]
        : text.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: length),
          );
    // Boxes are on the same line when they overlap vertically. Their tops
    // alone are not enough: Arabic and Latin words of one line come from
    // different fonts and start a few pixels apart, which made a mixed
    // line look like two and put the time over its last word.
    var singleLine = true;
    TextBox? lowest;
    for (final b in boxes) {
      if (!sameTextLine(b, boxes.first)) singleLine = false;
      if (lowest == null || b.bottom > lowest.bottom) lowest = b;
    }
    // The last line's extent, measured from the side where the time sits
    // ("far" = how far the line reaches towards the time).
    var lastFar = 0.0;
    for (final b in boxes) {
      if (!sameTextLine(b, lowest!)) continue;
      lastFar = math.max(lastFar, appRtl ? textW - b.left : b.right);
    }

    // Everything below is worked out as if the time were on the right
    // (left-to-right app) and mirrored at the end for a right-to-left app.
    double width;
    double height;
    double textX;
    double textY;
    double metaX;
    double metaY;

    // The time is not drawn in a code box, nor between a quote and its bar.
    final ownLine = _blocks.any(
      (b) => b.end >= length && (!b.bar || !sameDirection),
    );
    final singleNeed = textW + _gap + metaW;
    if (!ownLine && singleLine && singleNeed <= maxWidth) {
      // One line: text, then the time.
      metaInline = true;
      width = _fill ? maxWidth : singleNeed;
      height = math.max(textH, metaH);
      // Same direction as the app: at the start edge. Opposite (Arabic in
      // the English app): right before the time, where it is read from.
      textX = sameDirection ? 0 : width - metaW - _gap - textW;
      textY = height - textH;
      metaX = width - metaW;
      metaY = height - metaH;
    } else {
      final boxWidth = _fill ? maxWidth : textW;
      // The paragraph starts at its own reading side.
      final x = sameDirection ? 0.0 : boxWidth - textW;
      final lastLineEnd = x + lastFar;
      final need = lastLineEnd + _gap + metaW;
      if (!ownLine &&
          sameDirection &&
          need <= math.max(boxWidth, _fill ? 0 : maxWidth)) {
        // The time fits after the last line.
        metaInline = true;
        width = _fill ? maxWidth : math.max(textW, need);
        height = textH;
        textX = x;
        textY = 0;
        metaX = width - metaW;
        metaY = textH - metaH;
      } else {
        metaInline = false;
        width = _fill ? maxWidth : math.min(maxWidth, math.max(textW, metaW));
        // Clear of a code box that ends the message.
        final space = _blocks.any((b) => !b.bar && b.end >= length) ? 4.0 : 0.0;
        height = textH + space + metaH;
        textX = sameDirection ? 0 : width - textW;
        textY = 0;
        metaX = width - metaW;
        metaY = textH + space;
      }
    }

    size = constraints.constrain(Size(width, height));
    double mirror(double x, double w) => appRtl ? size.width - x - w : x;
    (text.parentData! as TextWithMetaParentData).offset =
        Offset(mirror(textX, textW), textY);
    (meta.parentData! as TextWithMetaParentData).offset =
        Offset(mirror(metaX, metaW), metaY);
    _layoutBlocks(text, length);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final (shape, color) in blockShapes) {
      context.canvas.drawRRect(shape.shift(offset), Paint()..color = color);
    }
    defaultPaint(context, offset);
  }
}
