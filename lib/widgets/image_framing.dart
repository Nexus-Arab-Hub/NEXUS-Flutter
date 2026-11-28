import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'nexus_ui/nexus_ui.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';

Future<ui.Image> decodeFramingImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  try {
    final source = descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = source.width;
    final height = source.height;
    const limit = 4096;
    final scale = math.min(1.0, limit / math.max(width, height));
    final codec = await source.instantiateCodec(
      targetWidth: math.max(1, (width * scale).round()),
      targetHeight: math.max(1, (height * scale).round()),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } finally {
    descriptor?.dispose();
    buffer.dispose();
  }
}

class ImageFraming {
  const ImageFraming({this.zoom = 1, this.offset = Offset.zero});

  final double zoom;

  /// Image-center offset, in fractions of the square frame's side.
  final Offset offset;

  Size _fullImageSize(ui.Image image, BoxFit fit) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    final side = fit == BoxFit.contain
        ? math.max(width, height)
        : math.min(width, height);
    return Size(width / side, height / side);
  }

  ImageFraming adjusted(
    ui.Image image,
    BoxFit fit, {
    required double zoom,
    required Offset offset,
  }) {
    final scale = zoom.clamp(1.0, 5.0);
    final size = _fullImageSize(image, fit) * scale;
    final horizontal = math.max(0.0, (size.width - 1) / 2);
    final vertical = math.max(0.0, (size.height - 1) / 2);
    return ImageFraming(
      zoom: scale,
      offset: Offset(
        offset.dx.clamp(-horizontal, horizontal),
        offset.dy.clamp(-vertical, vertical),
      ),
    );
  }

  /// Where the whole image lands when the square frame is [frame]. The
  /// on-screen crop editor and [exportPng] both use this, so what is saved
  /// is exactly what the frame showed.
  Rect imageRect(ui.Image image, BoxFit fit, Rect frame) {
    final size = _fullImageSize(image, fit) * (frame.width * zoom);
    return Rect.fromCenter(
      center: frame.center + offset * frame.width,
      width: size.width,
      height: size.height,
    );
  }

  void _draw(Canvas canvas, double side, ui.Image image, BoxFit fit) {
    final target = imageRect(image, fit, Offset.zero & Size.square(side));
    canvas.save();
    canvas.clipRect(Offset.zero & Size.square(side));
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      target,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  Future<Uint8List> exportPng(
    ui.Image image,
    BoxFit fit, {
    int side = 512,
  }) async {
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder), side.toDouble(), image, fit);
    final picture = recorder.endRecording();
    try {
      final output = await picture.toImage(side, side);
      try {
        final data = await output.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Could not encode the image.');
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        output.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

class FramingViewport extends StatefulWidget {
  const FramingViewport({
    super.key,
    required this.image,
    required this.fit,
    required this.framing,
    required this.onChanged,
  });

  final ui.Image image;
  final BoxFit fit;
  final ImageFraming framing;
  final ValueChanged<ImageFraming>? onChanged;

  @override
  State<FramingViewport> createState() => _FramingViewportState();
}

class _FramingViewportState extends State<FramingViewport> {
  late ImageFraming _start;
  late Offset _focalPoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth;
        final center = Offset(side / 2, side / 2);
        final onChanged = widget.onChanged;
        // The editors sit in scrolling pages. With a plain GestureDetector
        // the page's vertical drag won any mostly up/down drag (it claims
        // after 18 px, a pan after 36 px), so the photo could only be moved
        // sideways. This recognizer claims a touch on the photo at once:
        // one finger moves it in any direction, two fingers zoom, and the
        // page still scrolls from anywhere outside the photo.
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            if (onChanged != null)
              _EagerScaleGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                      _EagerScaleGestureRecognizer>(
                () => _EagerScaleGestureRecognizer(debugOwner: this),
                (recognizer) => recognizer
                  ..onStart = (event) {
                    _start = widget.framing;
                    _focalPoint = (event.localFocalPoint - center) / side;
                  }
                  ..onUpdate = (event) {
                  final zoom = (_start.zoom * event.scale).clamp(1.0, 5.0);
                  final focal = (event.localFocalPoint - center) / side;
                  onChanged(
                    widget.framing.adjusted(
                      widget.image,
                      widget.fit,
                      zoom: zoom,
                      offset:
                          focal -
                          (_focalPoint - _start.offset) * (zoom / _start.zoom),
                    ),
                  );
                },
              ),
          },
          child: CustomPaint(
            painter: _FramingPainter(widget.image, widget.fit, widget.framing),
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }
}

/// Wins the gesture arena as soon as a finger is down on the photo, so an
/// enclosing scroll view cannot take the drag.
class _EagerScaleGestureRecognizer extends ScaleGestureRecognizer {
  _EagerScaleGestureRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _FramingPainter extends CustomPainter {
  const _FramingPainter(this.image, this.fit, this.framing);
  final ui.Image image;
  final BoxFit fit;
  final ImageFraming framing;

  @override
  void paint(Canvas canvas, Size size) =>
      framing._draw(canvas, size.width, image, fit);

  @override
  bool shouldRepaint(_FramingPainter oldDelegate) =>
      image != oldDelegate.image ||
      fit != oldDelegate.fit ||
      framing != oldDelegate.framing;
}

class FramingControls extends StatelessWidget {
  const FramingControls({
    super.key,
    required this.image,
    required this.fit,
    required this.framing,
    required this.onChanged,
  });

  final ui.Image image;
  final BoxFit fit;
  final ImageFraming framing;
  final ValueChanged<ImageFraming>? onChanged;

  void _zoom(double step) {
    onChanged?.call(
      framing.adjusted(
        image,
        fit,
        zoom: framing.zoom + step,
        offset: framing.offset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = NexusScope.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        IconButton(
          tooltip: context.l10n.zoomOut,
          color: palette.ink,
          onPressed: onChanged != null && framing.zoom > 1
              ? () => _zoom(-.5)
              : null,
          icon: const Icon(Icons.remove_rounded),
        ),
        IconButton(
          tooltip: context.l10n.zoomIn,
          color: palette.ink,
          onPressed: onChanged != null && framing.zoom < 5
              ? () => _zoom(.5)
              : null,
          icon: const Icon(Icons.add_rounded),
        ),
        TextButton(
          onPressed: onChanged == null
              ? null
              : () => onChanged!(const ImageFraming()),
          style: TextButton.styleFrom(foregroundColor: palette.ink),
          child: Text(context.l10n.reset),
        ),
      ],
    );
  }
}

class ImageFramingScreen extends StatefulWidget {
  const ImageFramingScreen({
    super.key,
    required this.title,
    required this.image,
    required this.fit,
    required this.saveLabel,
    this.circularPreview = false,
    this.initialFraming = const ImageFraming(),
    this.onSave,
  });

  final String title;
  final ui.Image image;
  final BoxFit fit;
  final String saveLabel;
  final bool circularPreview;
  final ImageFraming initialFraming;
  final Future<void> Function(Uint8List bytes)? onSave;

  @override
  State<ImageFramingScreen> createState() => _ImageFramingScreenState();
}

class _ImageFramingScreenState extends State<ImageFramingScreen> {
  late final ui.Image _image = widget.image.clone();
  late ImageFraming _framing = widget.initialFraming;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _image.dispose();
    super.dispose();
  }

  void _setFraming(ImageFraming framing) => setState(() => _framing = framing);

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final onSave = widget.onSave;
      if (onSave != null) {
        await onSave(await _framing.exportPng(_image, widget.fit));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          // A raw exception ("Exception: ...") used to be shown here.
          _error = userMessageFor(error);
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context, _framing);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        body: NexusBackdrop(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                NexusTopRow(
                  title: widget.title,
                  onBack: () => Navigator.maybePop(context),
                ),
                const SizedBox(height: 16),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Builder(
                        builder: (context) {
                          final viewport = FramingViewport(
                            image: _image,
                            fit: widget.fit,
                            framing: _framing,
                            onChanged: _saving ? null : _setFraming,
                          );
                          return ColoredBox(
                            color: NexusScope.of(context).soft,
                            child: widget.circularPreview
                                ? ClipOval(child: viewport)
                                : viewport,
                          );
                        },
                      ),
                    ),
                  ),
                ),
                FramingControls(
                  image: _image,
                  fit: widget.fit,
                  framing: _framing,
                  onChanged: _saving ? null : _setFraming,
                ),
                if (_saving) const LinearProgressIndicator(),
                if (_error != null)
                  Builder(
                    builder: (context) => Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: TextStyle(color: NexusScope.of(context).danger),
                      ),
                    ),
                  ),
                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: Text(context.l10n.cancel),
                      ),
                      NexusButton(
                        label: widget.saveLabel,
                        onPressed: _saving ? null : _save,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
