import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_fonts.dart';

/// Loads every family: cached files from disk, missing ones from the
/// network (verified, then cached). One family failing never blocks the
/// others, and nothing here throws into the app.
Future<void> loadAppFonts(Map<String, List<AppFontFile>> families) async {
  // `flutter test` has no network and uses its own test font.
  if (Platform.environment.containsKey('FLUTTER_TEST')) return;
  Directory? dir;
  try {
    final base = await getApplicationSupportDirectory();
    dir = Directory('${base.path}${Platform.pathSeparator}fonts');
    await dir.create(recursive: true);
  } catch (e) {
    debugPrint('AppFonts: no cache directory: $e');
  }
  final client = http.Client();
  try {
    await Future.wait([
      for (final entry in families.entries)
        _loadFamily(entry.key, entry.value, dir, client),
    ]);
  } finally {
    client.close();
  }
}

Future<void> _loadFamily(
  String family,
  List<AppFontFile> files,
  Directory? dir,
  http.Client client,
) async {
  final loader = FontLoader(family);
  var added = 0;
  for (final file in files) {
    final bytes = await _bytesFor(file, dir, client);
    if (bytes == null) continue;
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    added++;
  }
  if (added == 0) return;
  try {
    await loader.load();
  } catch (e) {
    debugPrint('AppFonts: could not register $family: $e');
  }
}

bool _valid(Uint8List bytes, AppFontFile file) =>
    bytes.length == file.length &&
    sha256.convert(bytes).toString() == file.sha256;

Future<Uint8List?> _bytesFor(
  AppFontFile file,
  Directory? dir,
  http.Client client,
) async {
  final cached =
      dir == null ? null : File('${dir.path}${Platform.pathSeparator}${file.sha256}.ttf');
  try {
    if (cached != null && await cached.exists()) {
      final bytes = await cached.readAsBytes();
      if (_valid(bytes, file)) return bytes;
      await cached.delete();
    }
  } catch (_) {}
  try {
    final response = await client
        .get(Uri.parse(file.url))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return null;
    final bytes = response.bodyBytes;
    if (!_valid(bytes, file)) {
      debugPrint('AppFonts: checksum mismatch for ${file.sha256}');
      return null;
    }
    if (cached != null) {
      try {
        await cached.writeAsBytes(bytes, flush: true);
      } catch (_) {}
    }
    return bytes;
  } catch (e) {
    debugPrint('AppFonts: download failed (${file.weight}): $e');
    return null;
  }
}
