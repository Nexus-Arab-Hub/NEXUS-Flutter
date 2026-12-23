import 'dart:typed_data';

/// Joins two .m4a voice recordings made with the same settings into one
/// file: the second plays right after the first. The compressed audio is
/// copied as it is (nothing is decoded). Null when either file cannot be
/// read or their formats differ.
Uint8List? joinM4a(Uint8List first, Uint8List second) {
  try {
    final a = _Track.read(first), b = _Track.read(second);
    if (a == null || b == null) return null;
    if (a.timescale != b.timescale || a.format != b.format) return null;
    return _write(a, b);
  } on RangeError {
    return null; // cut off or damaged
  }
}

class _Box {
  const _Box(this.type, this.start, this.body, this.end);
  final String type;
  final int start, body, end;
}

Iterable<_Box> _boxes(ByteData d, int from, int to) sync* {
  var at = from;
  while (at + 8 <= to) {
    var size = d.getUint32(at);
    var header = 8;
    if (size == 1) {
      size = d.getUint32(at + 8) * 0x100000000 + d.getUint32(at + 12);
      header = 16;
    } else if (size == 0) {
      size = to - at;
    }
    if (size < header || at + size > to) return;
    final type = String.fromCharCodes([
      for (var i = 4; i < 8; i++) d.getUint8(at + i),
    ]);
    yield _Box(type, at, at + header, at + size);
    at += size;
  }
}

/// The audio track of one recording.
class _Track {
  _Track(
    this.bytes,
    this.ftyp,
    this.stsd,
    this.format,
    this.timescale,
    this.sizes,
    this.offsets,
    this.durations,
  );

  final Uint8List bytes;
  final Uint8List ftyp;

  /// The sample description box: how the audio is encoded.
  final Uint8List stsd;

  /// Codec, channels and sample rate, to compare two recordings.
  final (String, int, int) format;
  final int timescale;

  /// One entry per compressed frame.
  final List<int> sizes, offsets, durations;

  static _Track? read(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    _Box? child(_Box? parent, String type) {
      if (parent == null) return null;
      for (final box in _boxes(d, parent.body, parent.end)) {
        if (box.type == type) return box;
      }
      return null;
    }

    final file = _Box('', 0, 0, bytes.length);
    final ftyp = child(file, 'ftyp');
    final mdia = child(child(child(file, 'moov'), 'trak'), 'mdia');
    final mdhd = child(mdia, 'mdhd');
    final stbl = child(child(mdia, 'minf'), 'stbl');
    final stsd = child(stbl, 'stsd');
    final stts = child(stbl, 'stts');
    final stsc = child(stbl, 'stsc');
    final stsz = child(stbl, 'stsz');
    final stco = child(stbl, 'stco'), co64 = child(stbl, 'co64');
    if (ftyp == null ||
        mdhd == null ||
        stsd == null ||
        stts == null ||
        stsc == null ||
        stsz == null ||
        (stco == null && co64 == null)) {
      return null;
    }

    final timescale = d.getUint32(
      mdhd.body + (d.getUint8(mdhd.body) == 1 ? 20 : 12),
    );
    final entry = stsd.body + 8;
    final format = (
      String.fromCharCodes(bytes, entry + 4, entry + 8),
      d.getUint16(entry + 24), // channels
      d.getUint32(entry + 32), // sample rate
    );

    final fixed = d.getUint32(stsz.body + 4);
    final count = d.getUint32(stsz.body + 8);
    // Each frame takes at least a byte: a larger count is damage.
    if (count == 0 || count > bytes.length || timescale == 0) return null;
    final sizes = [
      for (var i = 0; i < count; i++)
        fixed != 0 ? fixed : d.getUint32(stsz.body + 12 + i * 4),
    ];

    final durations = <int>[];
    for (var i = 0; i < d.getUint32(stts.body + 4); i++) {
      final n = d.getUint32(stts.body + 8 + i * 8);
      if (durations.length + n > count) return null;
      durations.addAll(
        List.filled(n, d.getUint32(stts.body + 12 + i * 8)),
      );
    }
    if (durations.length != count) return null;

    // Chunk → frames: each stsc entry holds until the next one's chunk.
    final chunks = stco ?? co64!;
    final chunkCount = d.getUint32(chunks.body + 4);
    final runs = d.getUint32(stsc.body + 4);
    final offsets = <int>[];
    var run = 0;
    for (var chunk = 1; chunk <= chunkCount; chunk++) {
      while (run + 1 < runs &&
          d.getUint32(stsc.body + 8 + (run + 1) * 12) <= chunk) {
        run++;
      }
      var at = stco != null
          ? d.getUint32(chunks.body + 8 + (chunk - 1) * 4)
          : d.getUint32(chunks.body + 8 + (chunk - 1) * 8) * 0x100000000 +
                d.getUint32(chunks.body + 12 + (chunk - 1) * 8);
      final perChunk = d.getUint32(stsc.body + 12 + run * 12);
      for (var i = 0; i < perChunk && offsets.length < count; i++) {
        final size = sizes[offsets.length];
        if (at + size > bytes.length) return null;
        offsets.add(at);
        at += size;
      }
    }
    if (offsets.length != count) return null;

    return _Track(
      bytes,
      Uint8List.sublistView(bytes, ftyp.start, ftyp.end),
      Uint8List.sublistView(bytes, stsd.start, stsd.end),
      format,
      timescale,
      sizes,
      offsets,
      durations,
    );
  }
}

const _framesPerChunk = 40;

Uint8List _write(_Track a, _Track b) {
  final sizes = [...a.sizes, ...b.sizes];
  final durations = [...a.durations, ...b.durations];
  final audio = BytesBuilder(copy: false);
  for (final track in [a, b]) {
    for (var i = 0; i < track.sizes.length; i++) {
      audio.add(
        Uint8List.sublistView(
          track.bytes,
          track.offsets[i],
          track.offsets[i] + track.sizes[i],
        ),
      );
    }
  }

  final chunkOffsets = <int>[];
  var at = a.ftyp.length + 8;
  for (var i = 0; i < sizes.length; i++) {
    if (i % _framesPerChunk == 0) chunkOffsets.add(at);
    at += sizes[i];
  }

  final runs = <(int, int)>[];
  for (final duration in durations) {
    if (runs.isNotEmpty && runs.last.$2 == duration) {
      runs.last = (runs.last.$1 + 1, duration);
    } else {
      runs.add((1, duration));
    }
  }

  final total = durations.fold(0, (sum, d) => sum + d);
  const movieScale = 1000;
  final movieLength = (total * movieScale / a.timescale).round();
  final lastChunk = sizes.length % _framesPerChunk;
  final fullChunks = sizes.length ~/ _framesPerChunk;

  final stbl = _box('stbl', [
    a.stsd,
    _box('stts', [
      _u32([0, runs.length, for (final r in runs) ...[r.$1, r.$2]]),
    ]),
    _box('stsc', [
      _u32([
        0,
        (fullChunks > 0 ? 1 : 0) + (lastChunk > 0 ? 1 : 0),
        if (fullChunks > 0) ...[1, _framesPerChunk, 1],
        if (lastChunk > 0) ...[fullChunks + 1, lastChunk, 1],
      ]),
    ]),
    _box('stsz', [
      _u32([0, 0, sizes.length, ...sizes]),
    ]),
    _box('stco', [
      _u32([0, chunkOffsets.length, ...chunkOffsets]),
    ]),
  ]);
  const matrix = [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000];
  final moov = _box('moov', [
    _box('mvhd', [
      _u32([
        0, 0, 0, movieScale, movieLength, //
        0x10000, 0x01000000, 0, 0, ...matrix, 0, 0, 0, 0, 0, 0, 2,
      ]),
    ]),
    _box('trak', [
      _box('tkhd', [
        // Flags 7: enabled, in the movie, in the preview.
        _u32([
          7, 0, 0, 1, 0, movieLength, 0, 0, 0, 0x01000000, ...matrix, 0, 0, //
        ]),
      ]),
      _box('mdia', [
        // 0x55c4: language "und".
        _box('mdhd', [
          _u32([0, 0, 0, a.timescale, total, 0x55c40000]),
        ]),
        _box('hdlr', [
          _u32([0, 0]),
          _ascii('soun'),
          _u32([0, 0, 0]),
          _ascii('Sound\u0000'),
        ]),
        _box('minf', [
          _box('smhd', [
            _u32([0, 0]),
          ]),
          _box('dinf', [
            _box('dref', [
              _u32([0, 1]),
              _box('url ', [
                _u32([1]),
              ]),
            ]),
          ]),
          stbl,
        ]),
      ]),
    ]),
  ]);

  return (BytesBuilder(copy: false)
        ..add(a.ftyp)
        ..add(_box('mdat', [audio.takeBytes()]))
        ..add(moov))
      .takeBytes();
}

Uint8List _ascii(String text) => Uint8List.fromList(text.codeUnits);

Uint8List _u32(List<int> values) {
  final d = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    d.setUint32(i * 4, values[i]);
  }
  return d.buffer.asUint8List();
}

Uint8List _box(String type, List<Uint8List> parts) {
  final size = parts.fold(8, (sum, part) => sum + part.length);
  final out = BytesBuilder(copy: false)
    ..add(_u32([size]))
    ..add(_ascii(type));
  parts.forEach(out.add);
  return out.takeBytes();
}
