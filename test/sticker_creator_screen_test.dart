import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/screens/sticker_creator_screen.dart';
import 'package:nexus/widgets/image_framing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Save & send exports the offscreen preview as a 512 pixel PNG', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final documents = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('nexus-sticker-editor-test'),
    ))!;
    addTearDown(() => documents.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => documents.path,
        );

    final source = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 96, 64),
        Paint()..color = Colors.red,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(96, 64);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      picture.dispose();
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    }))!;

    final saved = ValueNotifier<StickerCreatorResult?>(null);
    addTearDown(saved.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                saved.value = await StickerCreatorScreen.open(
                  context,
                  initialImage: source,
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Open editor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      for (
        var attempt = 0;
        attempt < 100 && find.byType(FramingViewport).evaluate().isEmpty;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    expect(find.byType(FramingViewport), findsOneWidget);

    final send = find.text('Save & send');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    expect(find.byType(FramingViewport).hitTestable(), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(send);
      for (var attempt = 0; attempt < 100 && saved.value == null; attempt++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final result = saved.value;
      expect(result?.send, isTrue);
      final image = await decodeFramingImage(await result!.item.loadBytes());
      try {
        expect((image.width, image.height), (512, 512));
        final pixels = (await image.toByteData())!;
        expect(
          pixels.getUint32(0),
          0,
          reason: 'the checkerboard stays outside the PNG',
        );
      } finally {
        image.dispose();
      }
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
