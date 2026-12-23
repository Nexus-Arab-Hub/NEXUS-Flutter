import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A sticker: a rounded square with a peeling corner and a smile. Material
/// has no such icon, and a plain smiley promises an emoji keyboard.
class StickerIcon extends StatelessWidget {
  const StickerIcon({super.key, required this.color, this.size = 24});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _StickerPainter(color));
}

class _StickerPainter extends CustomPainter {
  const _StickerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const corner = Radius.circular(4);
    canvas.drawPath(
      Path()
        ..moveTo(14, 21)
        ..lineTo(7, 21)
        ..arcToPoint(const Offset(3, 17), radius: corner)
        ..lineTo(3, 7)
        ..arcToPoint(const Offset(7, 3), radius: corner)
        ..lineTo(17, 3)
        ..arcToPoint(const Offset(21, 7), radius: corner)
        ..lineTo(21, 14)
        ..close()
        // The peeled corner.
        ..moveTo(14, 21)
        ..lineTo(14, 17)
        ..arcToPoint(const Offset(17, 14), radius: const Radius.circular(3))
        ..lineTo(21, 14),
      line,
    );
    final eye = Paint()..color = color;
    canvas.drawCircle(const Offset(8.5, 8.8), 1.25, eye);
    canvas.drawCircle(const Offset(15.5, 8.8), 1.25, eye);
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(11, 11), radius: 3.6),
      math.pi * .3,
      math.pi * .6,
      false,
      line..strokeWidth = 1.7,
    );
  }

  @override
  bool shouldRepaint(_StickerPainter old) => old.color != color;
}
