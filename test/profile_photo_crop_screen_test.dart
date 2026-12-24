import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/image_framing.dart';
import 'package:nexus/widgets/profile_photo_crop_screen.dart';

const red = Color(0xFFFF0000);
const blue = Color(0xFF0000FF);
const green = Color(0xFF00FF00);
const yellow = Color(0xFFFFFF00);
const white = Color(0xFFFFFFFF);

/// Draws [paint] into a [width] x [height] image.
Future<ui.Image> picture(
  int width,
  int height,
  void Function(Canvas canvas, Size size) paint,
) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
  final pic = recorder.endRecording();
  final image = await pic.toImage(width, height);
  pic.dispose();
  return image;
}

/// Landscape: left half red, right half blue.
Future<ui.Image> landscape() => picture(400, 200, (c, s) {
      c.drawRect(Rect.fromLTWH(0, 0, s.width / 2, s.height), Paint()..color = red);
      c.drawRect(Rect.fromLTWH(s.width / 2, 0, s.width / 2, s.height),
          Paint()..color = blue);
    });

/// Portrait: top half green, bottom half yellow.
Future<ui.Image> portrait() => picture(200, 400, (c, s) {
      c.drawRect(Rect.fromLTWH(0, 0, s.width, s.height / 2), Paint()..color = green);
      c.drawRect(Rect.fromLTWH(0, s.height / 2, s.width, s.height / 2),
          Paint()..color = yellow);
    });

/// Square: white with a blue square in the middle, 1/10 of the side.
Future<ui.Image> square() => picture(300, 300, (c, s) {
      c.drawRect(Offset.zero & s, Paint()..color = white);
      c.drawRect(
        Rect.fromCenter(center: s.center(Offset.zero), width: 30, height: 30),
        Paint()..color = blue,
      );
    });

class Harness {
  Uint8List? saved;
  int saveCalls = 0;
  Object? result = 'not popped';
  Object? failWith;
}

Future<Harness> open(WidgetTester tester, ui.Image image) async {
  tester.view.physicalSize = const Size(1080, 2280);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final h = Harness();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () async {
            h.result = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => ProfilePhotoCropScreen(
                  image: image,
                  onSave: (bytes) async {
                    h.saveCalls++;
                    if (h.failWith != null) throw h.failWith!;
                    h.saved = bytes;
                  },
                ),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await settle(tester);
  return h;
}

Finder get cropArea => find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_CropPainter',
    );

Future<void> done(WidgetTester tester, Harness h) async {
  final calls = h.saveCalls;
  await tester.tap(find.text('Done'));
  for (var i = 0; i < 100 && h.saveCalls == calls; i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump();
  }
  await settle(tester);
}

/// The saved PNG as (width, height, pixel reader).
Future<(int, int, Color Function(int x, int y))> decode(
  WidgetTester tester,
  Uint8List png,
) async {
  final data = (await tester.runAsync(() async {
    final image = await decodeFramingImage(png);
    final bytes = await image.toByteData();
    final size = (image.width, image.height);
    image.dispose();
    return (size, bytes!);
  }))!;
  final (w, hgt) = data.$1;
  Color at(int x, int y) {
    final i = (y * w + x) * 4;
    final b = data.$2;
    return Color.fromARGB(
      b.getUint8(i + 3),
      b.getUint8(i),
      b.getUint8(i + 1),
      b.getUint8(i + 2),
    );
  }

  return (w, hgt, at);
}

void expectAll(Color Function(int, int) at, int side, Color color) {
  // Every edge pixel is opaque: no empty space anywhere in the crop.
  for (var i = 0; i < side; i += 7) {
    for (final (x, y) in [(i, 0), (i, side - 1), (0, i), (side - 1, i)]) {
      expect(at(x, y).a, 1.0, reason: 'opaque ($x, $y)');
    }
  }
  // 2 px in from the edge: the last pixel row can blend with the
  // neighbouring photo pixel when the crop ends exactly on a colour edge.
  for (final (x, y) in [
    (2, 2),
    (side - 3, 2),
    (2, side - 3),
    (side - 3, side - 3),
    (side ~/ 2, side ~/ 2),
  ]) {
    expect(at(x, y), color, reason: 'pixel ($x, $y)');
  }
}

/// Length of the blue run along the middle row.
int blueRun(Color Function(int, int) at, int side) {
  var n = 0;
  for (var x = 0; x < side; x++) {
    if (at(x, side ~/ 2) == blue) n++;
  }
  return n;
}

void main() {
  testWidgets('landscape: dragging far right stops at the photo edge',
      (tester) async {
    final image = (await tester.runAsync(landscape))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);

    await tester.drag(cropArea, const Offset(600, 0));
    await tester.pump();
    await done(tester, h);

    expect(h.saveCalls, 1);
    expect(h.result, isTrue);
    final (w, hh, at) = await decode(tester, h.saved!);
    expect((w, hh), (640, 640), reason: 'square 640 export');
    // Clamped exactly at the left edge: all red, no transparent gap.
    expectAll(at, 640, red);
  });

  testWidgets('portrait: dragging up and down moves the photo vertically',
      (tester) async {
    final image = (await tester.runAsync(portrait))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);

    await tester.drag(cropArea, const Offset(0, -900));
    await tester.pump();
    await done(tester, h);
    var (_, _, at) = await decode(tester, h.saved!);
    expectAll(at, 640, yellow);
  });

  testWidgets('portrait: dragging down shows the top', (tester) async {
    final image = (await tester.runAsync(portrait))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);

    await tester.drag(cropArea, const Offset(0, 900));
    await tester.pump();
    await done(tester, h);
    final (_, _, at) = await decode(tester, h.saved!);
    expectAll(at, 640, green);
  });

  testWidgets('square: no zoom means nothing to move; the crop stays full',
      (tester) async {
    final image = (await tester.runAsync(square))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);

    await tester.drag(cropArea, const Offset(300, -300));
    await tester.pump();
    await done(tester, h);
    final (_, _, at) = await decode(tester, h.saved!);
    expect(at(0, 0), white);
    expect(at(639, 639), white);
    expect(blueRun(at, 640), closeTo(64, 2), reason: 'centre, unzoomed');
  });

  testWidgets('pinch zooms around the fingers, Reset undoes it',
      (tester) async {
    final image = (await tester.runAsync(square))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);
    final center = tester.getCenter(cropArea);

    Future<void> pinch() async {
      final a = await tester.startGesture(center - const Offset(30, 0));
      final b = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 7,
      );
      for (var i = 1; i <= 10; i++) {
        await a.moveTo(center - Offset(30 + 6.0 * i, 0));
        await b.moveTo(center + Offset(30 + 6.0 * i, 0));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
    }

    await pinch(); // 60 -> 180 px apart: 3x
    await done(tester, h);
    var (_, _, at) = await decode(tester, h.saved!);
    expect(blueRun(at, 640), closeTo(192, 6), reason: '3x the unzoomed 64');

    // Zoomed in, a huge drag still cannot open an empty gap.
    await tester.tap(find.text('open'));
    await settle(tester);
    await pinch();
    await tester.drag(cropArea, const Offset(-2000, 2000));
    await tester.pump();
    await done(tester, h);
    (_, _, at) = await decode(tester, h.saved!);
    expectAll(at, 640, white);

    await tester.tap(find.text('open'));
    await settle(tester);
    await pinch();
    await tester.tap(find.text('Reset'));
    await tester.pump();
    await done(tester, h);
    (_, _, at) = await decode(tester, h.saved!);
    expect(blueRun(at, 640), closeTo(64, 2), reason: 'back to the start');
  });

  testWidgets('Cancel and the close button never save', (tester) async {
    final image = (await tester.runAsync(landscape))!;
    addTearDown(image.dispose);
    final h = await open(tester, image);

    await tester.drag(cropArea, const Offset(200, 0));
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(h.saveCalls, 0);
    expect(h.result, isNull);
    expect(find.byType(ProfilePhotoCropScreen), findsNothing);

    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.byTooltip('Cancel'));
    await settle(tester);
    expect(h.saveCalls, 0);
    expect(h.result, isNull);
  });

  testWidgets('a failed save keeps the editor open with an error',
      (tester) async {
    final image = (await tester.runAsync(landscape))!;
    addTearDown(image.dispose);
    final h = await open(tester, image)..failWith = Exception('offline');

    await done(tester, h);
    expect(h.saveCalls, 1);
    expect(find.byType(ProfilePhotoCropScreen), findsOneWidget);
    expect(find.text('Could not save the photo. Please try again.'),
        findsOneWidget);
    // The screen is dark in light mode too, so the error needs a light red.
    final red = tester
        .widget<Text>(find.text('Could not save the photo. Please try again.'))
        .style!
        .color!;
    expect((red.computeLuminance() + .05) / .055, greaterThanOrEqualTo(4.5));
    expect(h.result, 'not popped');
  });

  testWidgets('the crop square fits small and large screens', (tester) async {
    expect(_crop(const Size(320, 500)).width, 272);
    expect(_crop(const Size(392, 650)).width, 344);
    final tablet = _crop(const Size(800, 1100));
    expect(tablet.width, 560, reason: 'capped on tablets');
    expect(tablet.center, const Offset(400, 550));
  });
}

Rect _crop(Size size) => ProfilePhotoCropScreen.cropRectFor(size);

/// The Done button's glow animates forever, so pumpAndSettle never ends:
/// pump long enough for route transitions instead.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
