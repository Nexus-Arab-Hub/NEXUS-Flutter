import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stickers are sent as an ordinary image attachment through the existing
/// upload flow; only the file name marks them (`sticker_<time>.png`), the
/// same way voice notes are `voice_<time>.m4a`. No backend/API change.
const String kStickerFilePrefix = 'sticker_';

/// True when a message text / attachment file name is a sticker.
bool isStickerName(String? name) =>
    (name ?? '').trim().toLowerCase().startsWith(kStickerFilePrefix);

String newStickerFileName() =>
    '$kStickerFilePrefix${DateTime.now().millisecondsSinceEpoch}.png';

/// One sticker: a bundled asset or a PNG file saved on this device.
class StickerItem {
  const StickerItem._({required this.id, this.assetPath, this.filePath});

  factory StickerItem.asset(String path) =>
      StickerItem._(id: 'asset:$path', assetPath: path);

  factory StickerItem.file(String path) =>
      StickerItem._(id: 'file:$path', filePath: path);

  static StickerItem? fromId(String id) {
    if (id.startsWith('asset:')) return StickerItem.asset(id.substring(6));
    if (id.startsWith('file:')) {
      final path = id.substring(5);
      return File(path).existsSync() ? StickerItem.file(path) : null;
    }
    return null;
  }

  final String id;
  final String? assetPath;
  final String? filePath;

  bool get isFile => filePath != null;

  Future<Uint8List> loadBytes() async {
    if (assetPath != null) {
      final data = await rootBundle.load(assetPath!);
      return data.buffer.asUint8List();
    }
    return File(filePath!).readAsBytes();
  }
}

/// A group of stickers shown as one tab in the picker.
class StickerPack {
  const StickerPack({
    required this.id,
    required this.name,
    required this.stickers,
    this.builtIn = false,
    this.editable = false,
  });

  final String id;
  final String name;
  final List<StickerItem> stickers;

  /// Bundled with the app (assets/stickers/...).
  final bool builtIn;

  /// The user can delete stickers from it (My stickers / imported packs).
  final bool editable;
}

/// Device-local sticker library: bundled packs + "My stickers" + imported
/// packs + recently used. Nothing is uploaded except the sticker you send.
class StickerStore {
  StickerStore._();
  static final StickerStore instance = StickerStore._();

  /// Bumps when stickers are added/removed or recents change.
  final ValueNotifier<int> version = ValueNotifier(0);

  static const String _recentsKey = 'nexus_sticker_recents';
  static const int _maxRecents = 16;

  static const Map<String, (String, List<String>)> _bundled = {
    'nexi': ('Nexi', [
      'hi', 'happy', 'love', 'lol', 'wink', 'cool', 'shocked', 'cry',
      'angry', 'sleepy', 'deadline', 'done', 'study', 'coffee', 'on_fire',
      'party',
    ]),
    'study_life': ('Study Life', [
      'done', 'on_it', 'deadline', 'exam_mode', 'group_work', 'good_luck',
      'thank_you', 'brb', 'coffee_time', 'im_late', 'lol', 'you_got_this',
    ]),
    'cat_memes': ('Cat memes', [
      'cat_01', 'cat_02', 'cat_03', 'cat_04', 'cat_05', 'cat_06', 'cat_07', 'cat_08', 'cat_09', 'cat_10', 'cat_11', 'cat_12', 'cat_13', 'cat_14', 'cat_15', 'cat_16', 'cat_17', 'cat_18', 'cat_19', 'cat_20', 'cat_21', 'cat_22', 'cat_23', 'cat_24',
    ]),
    'reactions': ('Reactions', [
      'heart', 'check', 'cross', 'fire', 'star', 'hundred', 'party',
      'laugh', 'wow', 'sad', 'question', 'thanks',
    ]),
  };

  Future<Directory> _root() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/stickers');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _mineDir() async {
    final dir = Directory('${(await _root()).path}/mine');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _packsDir() async {
    final dir = Directory('${(await _root()).path}/packs');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  List<StickerItem> _pngsIn(Directory dir) {
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.png'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path)); // newest first
    return [for (final f in files) StickerItem.file(f.path)];
  }

  /// All packs in picker order: My stickers, bundled, imported.
  Future<List<StickerPack>> loadPacks() async {
    final packs = <StickerPack>[];
    try {
      packs.add(StickerPack(
        id: 'mine',
        name: 'My stickers',
        stickers: _pngsIn(await _mineDir()),
        editable: true,
      ));
    } catch (e) {
      debugPrint('STICKERS: my stickers unavailable: $e');
    }

    for (final entry in _bundled.entries) {
      packs.add(StickerPack(
        id: entry.key,
        name: entry.value.$1,
        builtIn: true,
        stickers: [
          for (final name in entry.value.$2)
            StickerItem.asset('assets/stickers/${entry.key}/$name.png'),
        ],
      ));
    }

    try {
      final dirs = (await _packsDir()).listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final dir in dirs) {
        var name = 'Imported pack';
        final meta = File('${dir.path}/pack.json');
        if (meta.existsSync()) {
          try {
            final decoded = jsonDecode(meta.readAsStringSync());
            if (decoded is Map && decoded['name'] is String) {
              name = decoded['name'] as String;
            }
          } catch (_) {}
        }
        final stickers = _pngsIn(dir);
        if (stickers.isEmpty) continue;
        packs.add(StickerPack(
          id: 'pack:${dir.path}',
          name: name,
          stickers: stickers,
          editable: true,
        ));
      }
    } catch (e) {
      debugPrint('STICKERS: imported packs unavailable: $e');
    }
    return packs;
  }

  Future<List<StickerItem>> recents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs.getStringList(_recentsKey) ?? const <String>[];
      return [
        for (final id in ids)
          if (StickerItem.fromId(id) case final item?) item,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> markUsed(StickerItem item) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs.getStringList(_recentsKey) ?? <String>[];
      ids
        ..remove(item.id)
        ..insert(0, item.id);
      await prefs.setStringList(_recentsKey, ids.take(_maxRecents).toList());
      version.value++;
    } catch (_) {}
  }

  /// Saves a finished 512×512 PNG to "My stickers".
  Future<StickerItem> saveMine(Uint8List png) async {
    final dir = await _mineDir();
    final file = File(
      '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(png, flush: true);
    version.value++;
    return StickerItem.file(file.path);
  }

  /// Creates a new pack from picked images (each fitted into 512×512 PNG).
  /// Returns how many stickers were imported.
  Future<int> importPack(String name, List<Uint8List> images) async {
    final dir = Directory(
      '${(await _packsDir()).path}/${DateTime.now().millisecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    var count = 0;
    for (var i = 0; i < images.length; i++) {
      final png = await fitToStickerPng(images[i]);
      if (png == null) continue;
      await File('${dir.path}/${i.toString().padLeft(3, '0')}.png')
          .writeAsBytes(png, flush: true);
      count++;
    }
    if (count == 0) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    } else {
      await File('${dir.path}/pack.json').writeAsString(
        jsonEncode({'name': name.trim().isEmpty ? 'Imported pack' : name}),
      );
    }
    version.value++;
    return count;
  }

  Future<void> delete(StickerItem item) async {
    if (!item.isFile) return;
    try {
      final file = File(item.filePath!);
      final parent = file.parent;
      if (await file.exists()) await file.delete();
      // Drop an imported pack that became empty.
      if (parent.path.contains('${Platform.pathSeparator}packs') ||
          parent.path.contains('/packs/')) {
        final left = parent
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.png'));
        if (left.isEmpty) await parent.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('STICKERS: delete failed: $e');
    }
    version.value++;
  }

  Future<void> deletePack(StickerPack pack) async {
    if (!pack.id.startsWith('pack:')) return;
    try {
      await Directory(pack.id.substring(5)).delete(recursive: true);
    } catch (_) {}
    version.value++;
  }
}

/// Decodes any image and draws it centred ("contain") on a transparent
/// 512×512 canvas, returning PNG bytes (null if it can't be decoded).
Future<Uint8List?> fitToStickerPng(Uint8List bytes, {int size = 512}) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    final scale = size / (w > h ? w : h);
    final dw = w * scale;
    final dh = h * scale;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, w, h),
      ui.Rect.fromLTWH((size - dw) / 2, (size - dh) / 2, dw, dh),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final out = await recorder.endRecording().toImage(size, size);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    out.dispose();
    return data?.buffer.asUint8List();
  } catch (e) {
    debugPrint('STICKERS: could not convert image: $e');
    return null;
  }
}
