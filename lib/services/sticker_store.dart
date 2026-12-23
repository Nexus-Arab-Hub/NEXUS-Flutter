import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show md5;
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
  static const String _favouritesKey = 'nexus_sticker_favourites';

  /// Favourite sticker ids, newest first (loaded by [warmUp]).
  List<String> _favouriteIds = <String>[];
  bool _favouritesLoaded = false;

  /// Folder of stickers favourited from a chat (named `<md5>.png`), cached
  /// so the message menu can check a sticker synchronously.
  String? _favouritesDirPath;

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

  Future<Directory> _favouritesDir() async {
    final dir = Directory('${(await _root()).path}/favourites');
    if (!await dir.exists()) await dir.create(recursive: true);
    _favouritesDirPath = dir.path;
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
          ?StickerItem.fromId(id),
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

  // ---------------------------------------------------------------- favourites

  /// Loads favourites once so [isFavourite] / [isFavouriteBytes] can answer
  /// synchronously (called when a chat or the picker opens).
  Future<void> warmUp() async {
    if (_favouritesLoaded) return;
    try {
      await _favouritesDir();
      final prefs = await SharedPreferences.getInstance();
      _favouriteIds = prefs.getStringList(_favouritesKey) ?? <String>[];
    } catch (e) {
      debugPrint('STICKERS: favourites unavailable: $e');
    }
    _favouritesLoaded = true;
  }

  Future<List<StickerItem>> favourites() async {
    await warmUp();
    return [
      for (final id in _favouriteIds)
        ?StickerItem.fromId(id),
    ];
  }

  bool isFavourite(StickerItem item) => _favouriteIds.contains(item.id);

  /// Whether a sticker received/sent in a chat ([png] bytes) is a favourite.
  bool isFavouriteBytes(Uint8List png) {
    final dir = _favouritesDirPath;
    if (dir == null || png.isEmpty) return false;
    return _favouriteIds.contains('file:${_favouritePath(dir, png)}');
  }

  static String _favouritePath(String dir, Uint8List png) =>
      '$dir${Platform.pathSeparator}${md5.convert(png)}.png';

  Future<void> _saveFavourites() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favouritesKey, _favouriteIds);
    version.value++;
  }

  /// Adds [item] to favourites, or removes it when it already is one.
  /// Returns true when it is a favourite afterwards.
  Future<bool> toggleFavourite(StickerItem item) async {
    await warmUp();
    if (_favouriteIds.contains(item.id)) {
      await removeFavourite(item);
      return false;
    }
    _favouriteIds.insert(0, item.id);
    await _saveFavourites();
    return true;
  }

  /// Same as [toggleFavourite] for a sticker shown in a chat: its image is
  /// copied into the favourites folder so it stays available offline.
  Future<bool> toggleFavouriteBytes(Uint8List png) async {
    await warmUp();
    final dir = await _favouritesDir();
    final file = File(_favouritePath(dir.path, png));
    final item = StickerItem.file(file.path);
    if (_favouriteIds.contains(item.id)) {
      await removeFavourite(item);
      return false;
    }
    if (!await file.exists()) await file.writeAsBytes(png, flush: true);
    _favouriteIds.insert(0, item.id);
    await _saveFavourites();
    return true;
  }

  Future<void> removeFavourite(StickerItem item) async {
    await warmUp();
    _favouriteIds.remove(item.id);
    // A copy made for favourites has no other home: drop the file too.
    final dir = _favouritesDirPath;
    if (item.isFile && dir != null && File(item.filePath!).parent.path == dir) {
      try {
        await File(item.filePath!).delete();
      } catch (_) {}
    }
    await _saveFavourites();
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

  /// Publishes the pack only after the full stream and metadata are saved.
  Future<String> importPack(String name, Stream<Uint8List> stickers) async {
    final packs = await _packsDir();
    final draft = await packs.parent.createTemp('sticker-pack-');
    try {
      var count = 0;
      await for (final png in stickers) {
        final index = count.toString().padLeft(6, '0');
        await File('${draft.path}/$index.png').writeAsBytes(png, flush: true);
        count++;
      }
      if (count == 0) throw StateError('A pack needs at least one sticker.');
      await File('${draft.path}/pack.json').writeAsString(
        jsonEncode({'name': name.trim().isEmpty ? 'Imported pack' : name.trim()}),
        flush: true,
      );
      final draftName = draft.uri.pathSegments.where((part) => part.isNotEmpty).last;
      // The separator [Directory.list] uses, so the id is the one
      // [loadPacks] gives this pack on Windows too.
      final directory = await draft.rename(
        '${packs.path}${Platform.pathSeparator}'
        '${DateTime.now().microsecondsSinceEpoch}-$draftName',
      );
      version.value++;
      return 'pack:${directory.path}';
    } finally {
      if (await draft.exists()) await draft.delete(recursive: true);
    }
  }

  Future<void> delete(StickerItem item) async {
    if (!item.isFile) return;
    if (isFavourite(item)) {
      _favouriteIds.remove(item.id);
      try {
        await _saveFavourites();
      } catch (_) {}
    }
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
