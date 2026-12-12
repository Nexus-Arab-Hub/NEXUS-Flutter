import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/utils/attachment_picker.dart';

class FakeGallery extends ImagePicker {
  FakeGallery({this.count = 2});
  final int count;
  int calls = 0;
  bool? multiple;
  int? limitAsked;

  @override
  Future<List<XFile>> pickMultipleMedia({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    multiple = true;
    limitAsked = limit;
    if (count != 2) {
      return [
        for (var i = 0; i < count; i++)
          XFile.fromData(Uint8List.fromList([i]), path: '/picked/p$i.jpg'),
      ];
    }
    return [
      XFile.fromData(Uint8List.fromList([1, 2, 3]), path: '/picked/photo.jpg'),
      XFile.fromData(Uint8List.fromList([4, 5]), path: '/picked/clip.mp4'),
    ];
  }

  @override
  Future<XFile?> pickMedia({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    multiple = false;
    return XFile.fromData(Uint8List.fromList([9]), path: '/picked/one.png');
  }
}

void main() {
  test('Android uses the system photo picker (no Drive / Files screen)', () {
    final android = ImagePickerAndroid();
    ImagePickerPlatform.instance = android;
    expect(android.useAndroidPhotoPicker, isFalse, reason: 'plugin default');
    useSystemPhotoPicker();
    expect(android.useAndroidPhotoPicker, isTrue);
  });

  Future<FilePickerResult? Function()> open(
    WidgetTester tester, {
    required FakeGallery gallery,
    bool allowMultiple = true,
    Future<FilePickerResult?> Function()? files,
  }) async {
    FilePickerResult? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await pickFilesOrMedia(
              context,
              allowMultiple: allowMultiple,
              imagePicker: gallery,
              pickFilesOverride: files,
            );
          },
          child: const Text('attach'),
        ),
      ),
    ));
    return () => result;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('Gallery returns photos and videos with their bytes', (
    tester,
  ) async {
    final gallery = FakeGallery();
    final result = await open(tester, gallery: gallery);
    await tester.tap(find.text('attach'));
    await settle(tester);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('Document'), findsOneWidget);

    await tester.tap(find.text('Gallery'));
    await settle(tester);
    final files = result()!.files;
    expect(gallery.multiple, isTrue);
    expect(gallery.limitAsked, 30, reason: 'up to 30 at once');
    expect(files.map((f) => f.name), ['photo.jpg', 'clip.mp4']);
    expect(files.first.bytes, [1, 2, 3]);
    expect(files.first.size, 3);
  });

  testWidgets('one file only: the gallery picks one', (tester) async {
    final gallery = FakeGallery();
    final result = await open(tester, gallery: gallery, allowMultiple: false);
    await tester.tap(find.text('attach'));
    await settle(tester);
    await tester.tap(find.text('Gallery'));
    await settle(tester);
    expect(gallery.multiple, isFalse);
    expect(result()!.files.single.name, 'one.png');
  });

  testWidgets('Document opens the file browser instead', (tester) async {
    final gallery = FakeGallery();
    var filesOpened = 0;
    final result = await open(tester, gallery: gallery, files: () async {
      filesOpened++;
      return FilePickerResult([PlatformFile(name: 'a.pdf', size: 1)]);
    });
    await tester.tap(find.text('attach'));
    await settle(tester);
    await tester.tap(find.text('Document'));
    await settle(tester);
    expect(filesOpened, 1);
    expect(gallery.calls, 0);
    expect(result()!.files.single.name, 'a.pdf');
  });

  testWidgets('never more than 30, even if the picker returns more', (
    tester,
  ) async {
    final gallery = FakeGallery(count: 35);
    final result = await open(tester, gallery: gallery);
    await tester.tap(find.text('attach'));
    await settle(tester);
    await tester.tap(find.text('Gallery'));
    await settle(tester);
    final files = result()!.files;
    expect(files, hasLength(30));
    expect(files.first.name, 'p0.jpg');
    expect(files.last.name, 'p29.jpg');
  });

  testWidgets('Document picks are capped at 30 too', (tester) async {
    final result = await open(tester, gallery: FakeGallery(), files: () async {
      return FilePickerResult([
        for (var i = 0; i < 40; i++) PlatformFile(name: 'f$i.pdf', size: 1),
      ]);
    });
    await tester.tap(find.text('attach'));
    await settle(tester);
    await tester.tap(find.text('Document'));
    await settle(tester);
    expect(result()!.files, hasLength(30));
  });
}
