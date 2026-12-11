import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum SavedTo { gallery, downloads }

/// The user said no to photo access.
class MediaSaverDenied implements Exception {
  const MediaSaverDenied();
}

/// Saves a chat photo or video where the user expects it: the phone's
/// gallery (album "Nexus") on Android and iOS, Photos on macOS, the
/// Downloads folder on other desktops.
abstract final class MediaSaver {
  static const album = 'Nexus';

  static bool get _hasGallery =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static Future<SavedTo> save(
    File file, {
    required bool isVideo,
    String? fileName,
  }) async {
    if (_hasGallery) {
      if (!await Gal.hasPermission(toAlbum: true) &&
          !await Gal.requestPermission(toAlbum: true)) {
        throw const MediaSaverDenied();
      }
      try {
        if (isVideo) {
          await Gal.putVideo(file.path, album: album);
        } else {
          await Gal.putImage(file.path, album: album);
        }
        return SavedTo.gallery;
      } on GalException catch (e) {
        if (e.type == GalExceptionType.permissionDenied) {
          throw const MediaSaverDenied();
        }
        rethrow;
      }
    }

    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final name = (fileName == null || fileName.trim().isEmpty)
        ? p.basename(file.path)
        : p.basename(fileName.trim());
    var target = File(p.join(dir.path, name));
    // Never overwrite: "photo.jpg", "photo (1).jpg", ...
    var n = 1;
    while (await target.exists()) {
      target = File(
        p.join(
          dir.path,
          '${p.basenameWithoutExtension(name)} ($n)${p.extension(name)}',
        ),
      );
      n++;
    }
    await file.copy(target.path);
    return SavedTo.downloads;
  }
}
