import 'dart:io';
import 'dart:typed_data';

import '../models/chat_models.dart' show parseM4aDuration;

typedef VideoDetails = ({Duration? duration, int? width, int? height});

/// The length and size of a video on this phone, from the header of an MP4
/// or MOV file (as the phone's camera and gallery give). Only the header is
/// read, wherever it is in the file, so a large video costs nothing. Null
/// for other formats and damaged files.
Future<VideoDetails?> readVideoDetails(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final length = await input.length();
    var offset = 0;
    // Top-level boxes: [size(4) type(4) payload…].
    for (var boxes = 0; boxes < 1000 && offset + 8 <= length; boxes++) {
      await input.setPosition(offset);
      final head = ByteData.sublistView(await input.read(16));
      if (head.lengthInBytes < 8) return null;
      var size = head.getUint32(0);
      final type = _type(head, 4);
      var header = 8;
      if (size == 1) {
        if (head.lengthInBytes < 16) return null;
        size = head.getUint64(8);
        header = 16;
      } else if (size == 0) {
        size = length - offset;
      }
      if (size < header || offset + size > length) return null;
      if (type == 'moov') {
        if (size > 32 * 1024 * 1024) return null;
        await input.setPosition(offset);
        final moov = await input.read(size);
        final frame = _frameSize(moov, header);
        final duration = parseM4aDuration(moov);
        return duration == null && frame == null
            ? null
            : (
                duration: duration,
                width: frame?.width,
                height: frame?.height,
              );
      }
      offset += size;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    await input?.close();
  }
}

String _type(ByteData data, int at) =>
    String.fromCharCodes([for (var i = 0; i < 4; i++) data.getUint8(at + i)]);

/// The first track with a picture, as it is shown: a video filmed upright is
/// stored on its side with a turn in its matrix.
({int width, int height})? _frameSize(Uint8List moov, int start) {
  final data = ByteData.sublistView(moov);
  for (final (track, trackEnd) in _children(data, start, moov.length, 'trak')) {
    for (final (at, end) in _children(data, track, trackEnd, 'tkhd')) {
      final matrix = at + (data.getUint8(at) == 1 ? 52 : 40);
      if (matrix + 44 > end) continue;
      // 16.16 fixed point.
      final width = data.getUint32(matrix + 36) >> 16;
      final height = data.getUint32(matrix + 40) >> 16;
      if (width == 0 || height == 0) continue; // sound
      final turned =
          data.getInt32(matrix) == 0 && data.getInt32(matrix + 16) == 0;
      return turned
          ? (width: height, height: width)
          : (width: width, height: height);
    }
  }
  return null;
}

/// Where the contents of each [type] box between [start] and [end] begin
/// and end.
Iterable<(int, int)> _children(
  ByteData data,
  int start,
  int end,
  String type,
) sync* {
  var at = start;
  while (at + 8 <= end) {
    final size = data.getUint32(at);
    if (size < 8 || at + size > end) return;
    if (_type(data, at + 4) == type) yield (at + 8, at + size);
    at += size;
  }
}
