import 'package:flutter/foundation.dart';

import 'app_fonts_stub.dart'
    if (dart.library.io) 'app_fonts_io.dart'
    as platform;

/// One font file of a family: its weight, SHA-256 and byte length. Files
/// come from [source] when given, else from the Google Fonts catalogue
/// address `fonts.gstatic.com/s/a/<hash>.ttf`.
@immutable
class AppFontFile {
  const AppFontFile(this.weight, this.sha256, this.length, {this.source});

  final int weight;
  final String sha256;
  final int length;

  /// Direct address, for families the hash address does not serve.
  final String? source;

  String get url => source ?? 'https://fonts.gstatic.com/s/a/$sha256.ttf';
}

const String _plex = 'https://fonts.gstatic.com/s/ibmplexsansarabic/v15';

/// Registers IBM Plex Sans Arabic (round 7: one family for Arabic and
/// Latin) under its plain name with every weight the UI uses, so any text,
/// even one that only sets `fontWeight`, renders in the right face at its
/// real weight (no synthetic bold).
///
/// Files are downloaded once, checked against their SHA-256 and kept on the
/// device; later launches load them from disk, offline. Until they are
/// ready, text shows in the platform font and re-lays out automatically.
abstract final class AppFonts {
  static const Map<String, List<AppFontFile>> families = {
    'IBM Plex Sans Arabic': [
      AppFontFile(
        400,
        '93ac94c4b3174176d410381b86c19891086a091c3c8da940ca65d85aa6a4f8a4',
        226560,
        source: '$_plex/Qw3CZRtWPQCuHme67tEYUIx3Kh0PHR9N6bs61vSbfdlA.ttf',
      ),
      AppFontFile(
        500,
        'b60e43e9a2f454f3ef705bb29bb751a9eb915de14898dc0513a2d80d0d3e54f0',
        231796,
        source: '$_plex/Qw3NZRtWPQCuHme67tEYUIx3Kh0PHR9N6YPO_9CTVsVJKxTs.ttf',
      ),
      AppFontFile(
        600,
        'a45026a12d679d08bc1c28ca454aeb6aede0548e34addcc8a1141a6ef74dcbe4',
        234232,
        source: '$_plex/Qw3NZRtWPQCuHme67tEYUIx3Kh0PHR9N6YPi-NCTVsVJKxTs.ttf',
      ),
      AppFontFile(
        700,
        '44f73c1db689f2aac357cae39ef439d0705bd700b7d02e8d3f0079cda5a95e5f',
        236256,
        source: '$_plex/Qw3NZRtWPQCuHme67tEYUIx3Kh0PHR9N6YOG-dCTVsVJKxTs.ttf',
      ),
    ],
  };

  static Future<void>? _loading;

  /// Starts loading (once). Safe to call without awaiting.
  static Future<void> load() => _loading ??= platform.loadAppFonts(families);
}
