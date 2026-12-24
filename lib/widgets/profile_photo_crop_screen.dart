import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'image_framing.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

/// Full-screen profile photo crop editor (the WhatsApp pattern).
///
/// A fixed square crop with a circular window sits in the middle; the whole
/// photo moves underneath it and everything outside the circle is dimmed.
/// One finger drags in any direction, two fingers pinch to zoom around the
/// fingers. The photo always covers the crop (no empty space) and keeps its
/// aspect ratio. Done exports the crop as an [exportSide] square PNG through
/// the same geometry as the preview ([ImageFraming.imageRect]), so the saved
/// photo is exactly what the circle showed. Cancel pops with null and never
/// calls [onSave].
class ProfilePhotoCropScreen extends StatefulWidget {
  const ProfilePhotoCropScreen({
    super.key,
    required this.image,
    required this.onSave,
    this.exportSide = 640,
  });

  final ui.Image image;

  /// Uploads/stores the cropped photo. Throwing keeps the editor open and
  /// shows the error, so the user can retry or cancel.
  final Future<void> Function(Uint8List bytes) onSave;

  final int exportSide;

  /// Largest zoom, relative to the photo just covering the crop.
  static const double maxZoom = 5;

  /// The crop square for a [size] editing area: as large as fits with a
  /// margin, centred, capped on tablets.
  static Rect cropRectFor(Size size) {
    final side = math.max(
      0.0,
      math.min(math.min(size.width, size.height) - 48, 560.0),
    );
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
  }

  @override
  State<ProfilePhotoCropScreen> createState() => _ProfilePhotoCropScreenState();
}

class _ProfilePhotoCropScreenState extends State<ProfilePhotoCropScreen> {
  static const _fit = BoxFit.cover;
  static const _surface = Color(0xFF0D0A0C);

  late final ui.Image _image = widget.image.clone();
  ImageFraming _framing = const ImageFraming();
  bool _saving = false;
  String? _error;

  // Gesture state.
  late ImageFraming _start;
  late Offset _startFocal;

  @override
  void dispose() {
    _image.dispose();
    super.dispose();
  }

  void _onScaleStart(ScaleStartDetails details, Rect crop) {
    _start = _framing;
    _startFocal = (details.localFocalPoint - crop.center) / crop.width;
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Rect crop) {
    if (_saving || crop.width <= 0) return;
    final zoom = (_start.zoom * details.scale)
        .clamp(1.0, ProfilePhotoCropScreen.maxZoom);
    final focal = (details.localFocalPoint - crop.center) / crop.width;
    // Keep the photo point under the fingers under the fingers.
    final offset = focal - (_startFocal - _start.offset) * (zoom / _start.zoom);
    setState(() {
      _framing = _framing.adjusted(_image, _fit, zoom: zoom, offset: offset);
    });
  }

  Future<void> _done() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final bytes =
          await _framing.exportPng(_image, _fit, side: widget.exportSide);
      await widget.onSave(bytes);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the photo. Please try again.';
        });
      }
      debugPrint('PROFILE PHOTO SAVE FAILED: $error');
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final controlStyle = TextButton.styleFrom(
      foregroundColor: Colors.white,
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      minimumSize: const Size(72, 48),
    );
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: _surface,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: context.l10n.cancel,
                      color: Colors.white,
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        context.l10n.cropProfilePhoto,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final crop = ProfilePhotoCropScreen.cropRectFor(constraints.biggest);
                    return Semantics(
                      label: context.l10n.cropAreaLabel,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: (d) => _onScaleStart(d, crop),
                        onScaleUpdate: (d) => _onScaleUpdate(d, crop),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _CropPainter(
                              image: _image,
                              framing: _framing,
                              crop: crop,
                              fit: _fit,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: _error != null
                    ? Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          // This screen is dark in light mode too.
                          style: TextStyle(color: NexusPalette.night.danger),
                        ),
                      )
                    : Text(
                        context.l10n.dragToMovePinchToZoom,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .7),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 16, 16),
                child: Row(
                  children: [
                    TextButton(
                      style: controlStyle,
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: Text(context.l10n.cancel),
                    ),
                    TextButton(
                      style: controlStyle,
                      onPressed: _saving
                          ? null
                          : () => setState(
                                () => _framing = const ImageFraming(),
                              ),
                      child: Text(context.l10n.reset),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 132,
                      child: NexusButton(
                        label: context.l10n.done,
                        leadingIcon: Icons.check_rounded,
                        loading: _saving,
                        onPressed: _saving ? null : _done,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.image,
    required this.framing,
    required this.crop,
    required this.fit,
  });

  final ui.Image image;
  final ImageFraming framing;
  final Rect crop;
  final BoxFit fit;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    canvas.save();
    canvas.clipRect(whole);
    // The whole photo, also outside the crop, so the user sees what is left
    // out (it is dimmed below).
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      framing.imageRect(image, fit, crop),
      Paint()..filterQuality = FilterQuality.medium,
    );
    // Dim everything outside the circle.
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(whole)
        ..addOval(crop),
      Paint()..color = const Color(0xB3000000),
    );
    canvas.drawOval(
      crop.deflate(.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: .9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      image != old.image ||
      framing != old.framing ||
      crop != old.crop ||
      fit != old.fit;
}
