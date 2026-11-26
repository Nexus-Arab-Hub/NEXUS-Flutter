import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/image_framing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a landscape image can pan to either side of a square avatar', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = const Color(0xFFFF0000),
    );
    canvas.drawRect(
      const Rect.fromLTWH(100, 0, 100, 100),
      Paint()..color = const Color(0xFF0000FF),
    );
    final picture = recorder.endRecording();
    addTearDown(picture.dispose);
    final image = await picture.toImage(200, 100);
    addTearDown(image.dispose);

    const start = ImageFraming();
    final left = start.adjusted(
      image,
      BoxFit.cover,
      zoom: 1,
      offset: const Offset(2, 2),
    );
    expect(left.offset, const Offset(.5, 0));

    final png = await left.exportPng(image, BoxFit.cover);
    final exported = await decodeFramingImage(png);
    addTearDown(exported.dispose);
    expect((exported.width, exported.height), (512, 512));
    final rgba = (await exported.toByteData())!;
    expect(rgba.getUint32((256 * 512 + 256) * 4), 0xFF0000FF);

    final fitted = await decodeFramingImage(
      await start.exportPng(image, BoxFit.contain),
    );
    addTearDown(fitted.dispose);
    final fittedRgba = (await fitted.toByteData())!;
    expect(fittedRgba.getUint32(0), 0, reason: 'padding stays transparent');
  });

  testWidgets('a vertical drag inside a scrolling page moves the photo',
      (tester) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = const Color(0xFF00FF00),
    );
    final picture = recorder.endRecording();
    addTearDown(picture.dispose);
    final image = (await tester.runAsync(() => picture.toImage(100, 100)))!;
    addTearDown(image.dispose);

    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var framing = const ImageFraming(zoom: 3);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(
            controller: scroll,
            children: [
              SizedBox(
                height: 300,
                child: FramingViewport(
                  image: image,
                  fit: BoxFit.cover,
                  framing: framing,
                  onChanged: (next) => setState(() => framing = next),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    ));

    await tester.drag(find.byType(FramingViewport), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(framing.offset.dy, isNot(0), reason: 'the photo moved');
    expect(scroll.offset, 0, reason: 'the page did not take the drag');

    // Below the preview the page still scrolls.
    await tester.dragFrom(const Offset(400, 500), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
  });
}
