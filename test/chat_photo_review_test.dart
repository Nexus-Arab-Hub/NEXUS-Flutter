import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/screens/chat_photo_review_screen.dart';

void main() {
  late Directory dir;
  late List<PlatformFile> picked;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('review');
    File('${dir.path}/a.jpg').writeAsBytesSync([1]);
    File('${dir.path}/b.png').writeAsBytesSync([2]);
    File('${dir.path}/c.mp4').writeAsBytesSync([3]);
    File('${dir.path}/edited.jpg').writeAsBytesSync([4, 4]);
    picked = [
      for (final n in ['a.jpg', 'b.png', 'c.mp4'])
        PlatformFile(name: n, path: '${dir.path}/$n', size: 1),
    ];
  });
  tearDown(() {
    // Windows may still hold an image file open for a moment.
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException catch (_) {}
  });

  Future<List<ReviewedAttachment>? Function()> open(
    WidgetTester tester, {
    Future<File?> Function(BuildContext, File)? edit,
  }) async {
    List<ReviewedAttachment>? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              result = await openChatPhotoReview(context, picked, editPhoto: edit),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  testWidgets('shows every picked item and sends them all in order',
      (tester) async {
    final result = await open(tester);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-thumb-2')), findsOneWidget);
    expect(find.text('Send 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await tester.pumpAndSettle();
    expect(result()!.map((r) => r.file.name), ['a.jpg', 'b.png', 'c.mp4']);
  });

  testWidgets('edit any photo: the edited copy is what gets sent',
      (tester) async {
    File? editedSource;
    final result = await open(tester, edit: (_, source) async {
      editedSource = source;
      return File('${dir.path}/edited.jpg');
    });
    await tester.tap(find.byKey(const ValueKey('review-thumb-1')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('review-edit')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(editedSource!.path, endsWith('b.png'));
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await tester.pumpAndSettle();
    final sent = [for (final r in result()!) r.file];
    expect(sent[0].name, 'a.jpg');
    expect(sent[1].name, 'b.jpg');
    expect(sent[1].path, endsWith('edited.jpg'));
    expect(sent[1].size, 2);
    expect(sent[2].name, 'c.mp4');
  });

  testWidgets('videos cannot be edited', (tester) async {
    var edits = 0;
    await open(tester, edit: (_, _) async {
      edits++;
      return null;
    });
    await tester.tap(find.byKey(const ValueKey('review-thumb-2')));
    await tester.pumpAndSettle();
    final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('review-edit')));
    expect(button.onPressed, isNull);
    expect(edits, 0);
  });

  testWidgets('remove one, the rest are sent', (tester) async {
    final result = await open(tester);
    await tester.tap(find.byKey(const ValueKey('review-remove')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('Send 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await tester.pumpAndSettle();
    expect(result()!.map((r) => r.file.name), ['b.png', 'c.mp4']);
  });

  testWidgets('closing sends nothing', (tester) async {
    final result = await open(tester);
    await tester.tap(find.byKey(const ValueKey('review-close')));
    await tester.pumpAndSettle();
    expect(result(), isNull);
  });

  testWidgets('each item keeps its own caption', (tester) async {
    final result = await open(tester);
    final box = find.byKey(const ValueKey('caption-field'));
    await tester.enterText(box, 'first one');
    await tester.tap(find.byKey(const ValueKey('review-thumb-2')));
    await tester.pumpAndSettle();
    expect(find.text('first one'), findsNothing);
    await tester.enterText(box, '  the video  ');
    await tester.tap(find.byKey(const ValueKey('review-thumb-0')));
    await tester.pumpAndSettle();
    expect(find.text('first one'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await tester.pumpAndSettle();
    expect(result()!.map((r) => r.caption), ['first one', '', 'the video']);
  });

  testWidgets('removing an item drops its caption too', (tester) async {
    final result = await open(tester);
    final box = find.byKey(const ValueKey('caption-field'));
    await tester.enterText(box, 'gone');
    await tester.tap(find.byKey(const ValueKey('review-remove')));
    await tester.pumpAndSettle();
    expect(find.text('gone'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await tester.pumpAndSettle();
    expect(result()!.map((r) => r.caption), ['', '']);
  });
}
