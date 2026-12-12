import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_image_editor.dart';
import 'package:nexus/screens/chat_media_viewer.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

ChatMessage _msg(
  String id, {
  String fileName = 'photo.png',
  String mime = 'image/png',
  String text = '',
  bool deleted = false,
}) => ChatMessage(
  localId: id,
  conversationId: 'c1',
  senderId: 'u2',
  senderName: 'Sara',
  isMe: false,
  kind: ChatMessageKind.attachment,
  text: text,
  attachment: ChatAttachment(
    assetId: 'a-$id',
    fileName: fileName,
    mimeType: mime,
    sizeBytes: 10,
  ),
  status: ChatMessageStatus.sent,
  seqId: int.tryParse(id),
  createdAt: DateTime(2026, 12, 8, 10, 30),
  isDeleted: deleted,
);

/// The editor decodes the photo for real, which needs real async time.
Future<void> _waitForPhoto(WidgetTester tester) async {
  await tester.pump();
  for (
    var i = 0;
    i < 100 && find.byKey(const ValueKey('edit-send')).evaluate().isEmpty;
    i++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 300));
  expect(find.byKey(const ValueKey('edit-send')), findsOneWidget);
}

void main() {
  late Directory tmp;
  late File photo;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    tmp = Directory.systemTemp.createTempSync('nexus_media_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp.path,
        );
    final image = img.Image(width: 40, height: 30);
    img.fill(image, color: img.ColorRgb8(30, 120, 200));
    photo = File('${tmp.path}/photo.png')
      ..writeAsBytesSync(img.encodePng(image));
  });

  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('only photos and videos open in the media viewer', () {
    expect(isViewableChatMedia(_msg('1')), isTrue);
    expect(
      isViewableChatMedia(_msg('2', fileName: 'clip.mp4', mime: 'video/mp4')),
      isTrue,
    );
    expect(
      isViewableChatMedia(
        _msg('3', fileName: 'cv.pdf', mime: 'application/pdf'),
      ),
      isFalse,
    );
    expect(isViewableChatMedia(_msg('4', deleted: true)), isFalse);
  });

  testWidgets('Share opens the phone share sheet and stays in the viewer', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    messenger.setMockMethodCallHandler(share, (call) async {
      calls.add(call);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    const openFile = MethodChannel('open_file');
    var openedElsewhere = false;
    messenger.setMockMethodCallHandler(openFile, (_) async {
      openedElsewhere = true;
      return '{"type":0,"message":"done"}';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(share, null);
      messenger.setMockMethodCallHandler(openFile, null);
    });

    final items = [_msg('1')];
    await tester.pumpWidget(_app(Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => openChatMediaViewer(
            context,
            items: items,
            initial: items.first,
            resolveFile: (_) async => photo,
          ),
          child: const Text('open'),
        ),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('media-share')));
    for (var i = 0; i < 20 && calls.isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(calls.map((c) => c.method), ['share']);
    final args = calls.single.arguments as Map;
    expect((args['paths'] as List).single, photo.path);
    expect(openedElsewhere, isFalse, reason: 'no other app/page');
    expect(find.byType(ChatMediaViewer), findsOneWidget);
  });

  testWidgets('viewer opens in the chat, swipes, and hands actions back', (
    tester,
  ) async {
    final items = [_msg('1'), _msg('2'), _msg('3')];
    final forwarded = <String>[];
    final deleted = <String>[];
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openChatMediaViewer(
                context,
                items: items,
                initial: items[1],
                resolveFile: (_) async => photo,
                actions: ChatMediaActions(
                  onEdit: (_, _) {},
                  onForward: (m) => forwarded.add(m.localId),
                  onDelete: (_, m, close) {
                    deleted.add(m.localId);
                    close();
                  },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChatMediaViewer), findsOneWidget);
    expect(find.text('Sara'), findsOneWidget);
    expect(find.text('08/12/2026, 10:30 AM'), findsOneWidget);
    for (final k in [
      'media-share',
      'media-forward',
      'media-save',
      'media-delete',
      'media-edit',
      'media-more',
      'media-thumb-0',
      'media-thumb-2',
    ]) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }

    // Swipe to the third, then delete it: the chat gets that message.
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1500);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('media-delete')));
    await tester.pumpAndSettle();
    expect(deleted, ['3']);
    expect(find.byType(ChatMediaViewer), findsNothing);

    // Open again, jump with the strip to the first, forward it.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('media-thumb-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('media-forward')));
    await tester.pumpAndSettle();
    expect(forwarded, ['1']);
    expect(find.byType(ChatMediaViewer), findsNothing);
  });

  testWidgets('editor sends the original photo when nothing changed', (
    tester,
  ) async {
    File? result;
    var closed = false;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await openChatImageEditor(context, photo);
                closed = true;
              },
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _waitForPhoto(tester);
    expect(find.byKey(const ValueKey('edit-crop')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-draw')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-text')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('edit-send')));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result?.path, photo.path);
  });

  testWidgets('drawing and cropping produce a new JPEG to send', (
    tester,
  ) async {
    File? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await openChatImageEditor(context, photo),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _waitForPhoto(tester);

    // Pen: one stroke across the photo.
    await tester.tap(find.byKey(const ValueKey('edit-draw')));
    await tester.pump();
    final canvas = find.byType(AspectRatio).last;
    final c = tester.getCenter(canvas);
    await tester.dragFrom(c - const Offset(60, 0), const Offset(120, 30));
    await tester.pump();

    // Crop: square, then done.
    await tester.tap(find.byKey(const ValueKey('edit-crop')));
    await tester.pump();
    await tester.tap(find.text('Square'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('edit-crop-done')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('edit-send')));
    for (var i = 0; i < 200 && result == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(result, isNotNull);
    expect(result!.path, isNot(photo.path));
    expect(result!.path.endsWith('.jpg'), isTrue);
    final decoded = img.decodeJpg(result!.readAsBytesSync());
    expect(decoded, isNotNull);
    // Square crop of a 40x30 photo.
    expect(decoded!.width, decoded.height);
    expect(decoded.height, 30);
  });

  testWidgets('editor cancel returns nothing', (tester) async {
    File? result = File('x');
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await openChatImageEditor(context, photo),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _waitForPhoto(tester);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('a caption box when the caller asks for one', (tester) async {
    final caption = TextEditingController();
    addTearDown(caption.dispose);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  openChatImageEditor(context, photo, caption: caption),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _waitForPhoto(tester);
    expect(find.text('Add a caption…'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('caption-field')), 'Hi');
    expect(caption.text, 'Hi');
  });

  testWidgets('crop: a side can be dragged (as in WhatsApp)', (tester) async {
    File? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await openChatImageEditor(context, photo),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await _waitForPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('edit-crop')));
    await tester.pump();
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('9:16'), findsOneWidget);

    // The right side's middle, dragged halfway in.
    final box = tester.getRect(find.byType(AspectRatio).last);
    await tester.dragFrom(
      Offset(box.right - 4, box.center.dy),
      Offset(-box.width / 2, 0),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('edit-crop-done')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('edit-send')));
    for (var i = 0; i < 200 && result == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final decoded = img.decodeJpg(result!.readAsBytesSync())!;
    // 40x30 photo: about half the width, full height.
    expect(decoded.height, 30);
    expect(decoded.width, inInclusiveRange(17, 24));
  });
}
