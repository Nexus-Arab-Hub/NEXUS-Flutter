import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/conversation_avatar.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// A [width] x [height] PNG: left half red, right half blue.
Future<Uint8List> photo(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width / 2, height.toDouble()),
    Paint()..color = const Color(0xFFFF0000),
  );
  canvas.drawRect(
    Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
    Paint()..color = const Color(0xFF0000FF),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

ChatConversation direct() => ChatConversation(
      id: 'd1',
      name: 'Peer Person',
      avatarUrl: '',
      lastMessage: 'hi',
      timestamp: DateTime(2026, 11, 27, 12),
      unreadCount: 0,
      isOnline: false,
      type: ChatType.direct,
      members: [
        ChatMember(
          userId: 'me',
          username: 'me',
          displayName: 'Me',
          avatarUrl: '',
          role: ConversationRole.values.last,
          isMe: true,
        ),
        ChatMember(
          userId: 'peer',
          username: 'peer',
          displayName: 'Peer Person',
          avatarUrl: '',
          role: ConversationRole.values.last,
          isMe: false,
        ),
      ],
    );

/// Pumps [child], lets the photo decode for real, and returns the one
/// [RenderImage] once it has its picture.
Future<RenderImage> settle(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: Center(child: child))),
  );
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump();
    final render = tester.renderObject<RenderImage>(find.byType(RawImage));
    if (render.image != null) return render;
  }
  fail('the photo never decoded');
}

void main() {
  for (final (name, w, h) in [
    ('landscape', 400, 200),
    ('portrait', 200, 400),
  ]) {
    testWidgets('a $name photo fills the whole person avatar circle',
        (tester) async {
      final bytes = (await tester.runAsync(() => photo(w, h)))!;
      final render = await settle(
        tester,
        NexusPersonAvatar(
          initials: 'PP',
          tone: NexusTone.neutral,
          size: 40,
          image: Image.memory(bytes, fit: BoxFit.cover),
        ),
      );
      // Inside the 2px border: 36 x 36, not a 36 x 18 strip.
      expect(render.size, const Size(36, 36));
      expect(render.fit, BoxFit.cover);
    });

    testWidgets('a $name photo keeps its shape in the chat header',
        (tester) async {
      final bytes = (await tester.runAsync(() => photo(w, h)))!;
      final render = await settle(
        tester,
        ConversationHeaderAvatar(
          isGroup: false,
          photo: bytes,
          name: 'Peer Person',
          id: 'peer',
        ),
      );
      final box = tester.getSize(find.byType(NexusPersonAvatar));
      expect(render.size, Size(box.width - 4, box.height - 4),
          reason: 'the photo covers the circle');
      // Round like WhatsApp: the photo itself is clipped to a circle, not
      // just its corners trimmed by the outer border's circle.
      final clip = find.ancestor(
        of: find.byType(RawImage),
        matching: find.byType(ClipOval),
      );
      expect(clip, findsOneWidget);
      expect(tester.getSize(clip), render.size);
    });

    testWidgets('a $name photo is not squashed in a chat list row',
        (tester) async {
      final bytes = (await tester.runAsync(() => photo(w, h)))!;
      final render = await settle(
        tester,
        ChatListItem(chat: direct(), photo: bytes, onTap: () {}),
      );
      final image = render.image!;
      expect(image.width / image.height, closeTo(w / h, .02),
          reason: 'decoded at its own aspect ratio, then cropped by cover');
      expect(render.fit, BoxFit.cover);
      final shortSide = image.width < image.height ? image.width : image.height;
      final shown = render.size.shortestSide *
          tester.view.devicePixelRatio;
      expect(shortSide, greaterThanOrEqualTo(shown.floor()),
          reason: 'sharp: never upscaled');
    });
  }
}
