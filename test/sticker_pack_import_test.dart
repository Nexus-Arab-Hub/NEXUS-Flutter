import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/sticker_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;
  final store = StickerStore.instance;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp(
      'nexus-sticker-pack-test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => documents.path,
        );
  });

  tearDown(() async {
    await documents.delete(recursive: true);
  });

  test('a pack stays hidden until all its files and name are saved', () async {
    Stream<Uint8List> images() async* {
      yield Uint8List.fromList([1]);
      expect(
        (await store.loadPacks()).any((pack) => pack.id.startsWith('pack:')),
        isFalse,
      );
      yield Uint8List.fromList([2]);
    }

    final id = await store.importPack('Test pack', images());
    final pack = (await store.loadPacks()).singleWhere((pack) => pack.id == id);
    expect(pack.name, 'Test pack');
    final bytes = await Future.wait(
      pack.stickers.map((item) => item.loadBytes()),
    );
    expect(bytes.map((image) => image.single), unorderedEquals([1, 2]));
  });

  test('a failed import leaves no partially published pack', () async {
    Stream<Uint8List> images() async* {
      yield Uint8List.fromList([1]);
      throw const FormatException('Unreadable second image');
    }

    await expectLater(
      store.importPack('Test pack', images()),
      throwsFormatException,
    );
    expect(
      (await store.loadPacks()).any((pack) => pack.id.startsWith('pack:')),
      isFalse,
    );
    final root = Directory('${documents.path}/stickers');
    expect(
      await root.list().any(
        (entry) => entry.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last
            .startsWith('sticker-pack-'),
      ),
      isFalse,
    );
  });
}
