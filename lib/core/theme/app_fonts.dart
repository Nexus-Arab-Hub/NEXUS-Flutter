import 'package:flutter/foundation.dart';

import 'app_fonts_stub.dart' if (dart.library.io) 'app_fonts_io.dart'
    as platform;

/// One font file of a family: its weight, SHA-256 and byte length (from the
/// Google Fonts catalogue; files live at `fonts.gstatic.com/s/a/<hash>.ttf`).
@immutable
class AppFontFile {
  const AppFontFile(this.weight, this.sha256, this.length);

  final int weight;
  final String sha256;
  final int length;

  String get url => 'https://fonts.gstatic.com/s/a/$sha256.ttf';
}

/// Registers Source Serif 4 under its plain name with every weight the UI
/// uses, so
/// any text — even one that only sets `fontWeight` — renders in the right
/// face at its real weight (no synthetic bold).
///
/// Files are downloaded once, checked against their SHA-256 and kept on the
/// device; later launches load them from disk, offline. Until they are
/// ready, text shows in the platform font and re-lays out automatically.
abstract final class AppFonts {
  static const Map<String, List<AppFontFile>> families = {
    'Source Serif 4': [
      AppFontFile(400, '444d1df62a9693f8ff54dcb9fca4da2d4da7ccbce5c39c91644d0d983cf4cd0d', 194440),
      AppFontFile(500, '0bf8089ceff9125fe74e101b322c936bd3c66ed336f8f02cddcd978759153db8', 194692),
      AppFontFile(600, '532158a64c3ff8cf4c71ea05ac5bdd9d3a067287061634f513aab275af942db1', 194776),
      AppFontFile(700, 'bb37bf8029423d8045d0f4d39730f68297ef7167d9510f0eca7d7c6c111bc40b', 194736),
      AppFontFile(800, '0b91ff909f063d670aab6ac7d72c695d4c33ac7a95c7ed654795d2818d6b69d7', 194772),
    ],
  };

  static Future<void>? _loading;

  /// Starts loading (once). Safe to call without awaiting.
  static Future<void> load() => _loading ??= platform.loadAppFonts(families);
}
