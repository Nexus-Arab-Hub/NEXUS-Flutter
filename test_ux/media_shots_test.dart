// Shots of the in-chat media viewer and the pre-send photo editor.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_image_editor.dart';
import 'package:nexus/screens/chat_media_viewer.dart';

import 'harness.dart';

ChatMessage _msg(String id) => ChatMessage(
      localId: id,
      conversationId: 'c1',
      senderId: 'u2',
      senderName: 'Sara Ahmed',
      isMe: id == '2',
      kind: ChatMessageKind.attachment,
      attachment: ChatAttachment(
          assetId: 'a$id',
          fileName: 'photo.png',
          mimeType: 'image/png',
          sizeBytes: 10),
      status: ChatMessageStatus.read,
      seqId: int.parse(id),
      createdAt: DateTime(2026, 12, 8, 10, 30),
    );

void main() {
  late File photo;
  setUpAll(() async {
    await loadUxFonts();
    final dir = Directory.systemTemp.createTempSync('nexus_media_shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    // A landscape "photo": sky gradient, hill, sun.
    final im = img.Image(width: 800, height: 600);
    for (var y = 0; y < 600; y++) {
      for (var x = 0; x < 800; x++) {
        final hill = y > 400 + 60 * (x / 800 - .5) * (x / 800 - .5) * 4 - 60;
        final sun = (x - 600) * (x - 600) + (y - 160) * (y - 160) < 60 * 60;
        im.setPixelRgb(
          x,
          y,
          sun ? 255 : (hill ? 60 : 90 + y ~/ 5),
          sun ? 210 : (hill ? 140 + y ~/ 12 : 150 + y ~/ 6),
          sun ? 80 : (hill ? 70 : 230),
        );
      }
    }
    photo = File('${dir.path}/photo.png')..writeAsBytesSync(img.encodePng(im));
  });

  Future<void> waitReal(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    await settle(t, 6);
  }

  Future<void> openEditor(WidgetTester t, {Locale locale = const Locale('en')}) async {
    phone(t);
    await t.pumpWidget(app(Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => openChatImageEditor(context, photo),
            child: const Text('edit'),
          ),
        ),
      ),
    ), locale: locale));
    await t.tap(find.text('edit'));
    await waitReal(t, () => find.byKey(const ValueKey('edit-send')).evaluate().isNotEmpty);
  }

  testWidgets('media_viewer', (t) async {
    phone(t);
    final items = [for (var i = 1; i <= 9; i++) _msg('$i')];
    final bytes = photo.readAsBytesSync();
    await t.pumpWidget(app(Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => openChatMediaViewer(context,
                items: items,
                initial: items[1],
                resolveFile: (_) async => photo,
                previewBytes: (_) => bytes,
                actions: ChatMediaActions(
                  onEdit: (_, _) {},
                  onForward: (_) {},
                  onDelete: (_, _, _) {},
                )),
            child: const Text('open'),
          ),
        ),
      ),
    )));
    await t.tap(find.text('open'));
    await waitReal(t, () => false);
    await snap(t, 'after_media_viewer');
    await t.tap(find.byKey(const ValueKey('media-more')));
    await settle(t, 6);
    await snap(t, 'after_media_viewer_more');
  });

  testWidgets('photo_editor', (t) async {
    await openEditor(t);
    await snap(t, 'after_photo_editor');
  });

  testWidgets('photo_editor_draw', (t) async {
    await openEditor(t);
    await t.tap(find.byKey(const ValueKey('edit-draw')));
    await t.pump();
    final c = t.getCenter(find.byType(AspectRatio).last);
    final g = await t.startGesture(c + const Offset(-110, 40));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(Offset(11, (i < 10 ? -6 : 6).toDouble()));
      await t.pump();
    }
    await g.up();
    await t.tap(find.byKey(const ValueKey('edit-text')));
    await settle(t, 6);
    await t.enterText(find.byType(TextField), 'Look at this!');
    await t.tap(find.text('Done'));
    await settle(t, 6);
    await snap(t, 'after_photo_editor_draw');
  });

  testWidgets('photo_editor_crop', (t) async {
    await openEditor(t, locale: const Locale('ar'));
    await t.tap(find.byKey(const ValueKey('edit-crop')));
    await settle(t, 4);
    await t.tap(find.text('مربع'));
    await settle(t, 4);
    await snap(t, 'after_photo_editor_crop_ar');
  });
}
