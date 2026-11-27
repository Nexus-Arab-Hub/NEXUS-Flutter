import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Decodes [image] just large enough to cover a [size] x [size] square
/// (physical pixels) without changing its aspect ratio.
///
/// Setting both cacheWidth and cacheHeight decodes to exactly that box, so
/// a non-square photo was squashed before BoxFit.cover cropped it. Here the
/// shorter side becomes [size] and the longer side follows; BoxFit.cover
/// then crops. Small photos are never scaled up.
@immutable
class CoverResizeImage extends ImageProvider<CoverResizeKey> {
  const CoverResizeImage(this.image, {required this.size});

  final ImageProvider<Object> image;
  final int size;

  /// Target size for a [width] x [height] image covering [size] x [size].
  static ({int width, int height}) targetSize(int width, int height, int size) {
    if (width <= 0 || height <= 0) return (width: width, height: height);
    final scale = size / (width < height ? width : height);
    if (scale >= 1) return (width: width, height: height);
    return (
      width: (width * scale).round().clamp(1, width),
      height: (height * scale).round().clamp(1, height),
    );
  }

  @override
  Future<CoverResizeKey> obtainKey(ImageConfiguration configuration) {
    return image
        .obtainKey(configuration)
        .then((key) => CoverResizeKey(key, size));
  }

  @override
  ImageStreamCompleter loadImage(
    CoverResizeKey key,
    ImageDecoderCallback decode,
  ) {
    Future<ui.Codec> decodeCovering(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) {
      return decode(
        buffer,
        getTargetSize: (int width, int height) {
          final target = targetSize(width, height, size);
          return ui.TargetImageSize(
            width: target.width,
            height: target.height,
          );
        },
      );
    }

    // Same delegation as Flutter's ResizeImage.
    // ignore: invalid_use_of_protected_member
    return image.loadImage(key._inner, decodeCovering);
  }
}

@immutable
class CoverResizeKey {
  const CoverResizeKey(this._inner, this._size);

  final Object _inner;
  final int _size;

  @override
  bool operator ==(Object other) =>
      other is CoverResizeKey && other._inner == _inner && other._size == _size;

  @override
  int get hashCode => Object.hash(_inner, _size);
}
