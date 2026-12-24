import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import '../services/sticker_store.dart';
import '../widgets/image_framing.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

/// Result of the sticker editor: the saved sticker and whether the user
/// tapped "Save & send".
class StickerCreatorResult {
  const StickerCreatorResult({required this.item, required this.send});
  final StickerItem item;
  final bool send;
}

enum _StickerShape { rounded, circle, full }

/// "Create sticker": pick a photo, move/zoom it inside a square, choose a
/// shape, add a caption, then save to "My stickers" (512×512 PNG).
class StickerCreatorScreen extends StatefulWidget {
  const StickerCreatorScreen({super.key, this.initialImage});

  /// Start from this image (e.g. "Make sticker" on a chat photo). When null
  /// the gallery opens first.
  final Uint8List? initialImage;

  static Future<StickerCreatorResult?> open(
    BuildContext context, {
    Uint8List? initialImage,
  }) {
    return Navigator.of(context).push<StickerCreatorResult>(
      MaterialPageRoute(
        builder: (_) => StickerCreatorScreen(initialImage: initialImage),
      ),
    );
  }

  @override
  State<StickerCreatorScreen> createState() => _StickerCreatorScreenState();
}

class _StickerCreatorScreenState extends State<StickerCreatorScreen> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _caption = TextEditingController();
  ImageFraming _framing = const ImageFraming();
  ui.Image? _image;
  bool _opening = false;
  _StickerShape _shape = _StickerShape.rounded;
  bool _outline = true;
  bool _captionTop = false;
  int _colorIndex = 0;
  bool _saving = false;

  static const List<(Color, Color)> _captionColors = [
    (Colors.white, Color(0xFF28121C)),
    (Color(0xFFFFD24A), Color(0xFF3A2500)),
    (Color(0xFFE0466A), Colors.white),
    (Color(0xFF5B8DEF), Colors.white),
    (Color(0xFF28121C), Colors.white),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pick(initialImage: widget.initialImage);
    });
    _caption.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _caption.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _pick({
    ImageSource source = ImageSource.gallery,
    Uint8List? initialImage,
  }) async {
    if (_opening || _saving) return;
    setState(() => _opening = true);
    try {
      var bytes = initialImage;
      if (bytes == null) {
        final file = await ImagePicker().pickImage(source: source);
        if (!mounted) return;
        if (file == null) {
          if (_image == null) Navigator.of(context).maybePop();
          return;
        }
        bytes = await file.readAsBytes();
      }
      final image = await decodeFramingImage(bytes);
      if (!mounted) {
        image.dispose();
        return;
      }
      final previous = _image;
      setState(() {
        _image = image;
        _framing = const ImageFraming();
      });
      previous?.dispose();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenThePhoto)),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _setFraming(ImageFraming framing) => setState(() => _framing = framing);

  Future<void> _save({required bool send}) async {
    if (_image == null || _saving || _opening) return;
    setState(() => _saving = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _captureKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('nothing to capture');
      final ratio = (512 - 1e-6) / boundary.size.width;
      final image = await boundary.toImage(pixelRatio: ratio);
      final ByteData? data;
      try {
        data = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (data == null) throw StateError('encode failed');
      final png = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final item = await StickerStore.instance.saveMine(png);
      if (!mounted) return;
      Navigator.of(context).pop(StickerCreatorResult(item: item, send: send));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotCreateTheSticker)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: NexusBackdrop(
          child: SafeArea(
            child: Builder(
              builder: (context) {
                final p = NexusScope.of(context);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  child: Column(
                    children: [
                      NexusTopRow(
                        title: context.l10n.createSticker,
                        onBack: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final side = constraints.maxWidth.clamp(1.0, 360.0);
                          return Center(
                            child: _CheckerBox(
                              size: side,
                              child: _image == null
                                  ? Center(
                                      child: _opening
                                          ? const NexusLoader()
                                          : const Icon(Icons.image_outlined),
                                    )
                                  : RepaintBoundary(
                                      key: _captureKey,
                                      child: SizedBox.square(
                                        dimension: side,
                                        child: _StickerFrame(
                                          shape: _shape,
                                          outline: _outline,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              FramingViewport(
                                                image: _image!,
                                                fit: BoxFit.cover,
                                                framing: _framing,
                                                onChanged: _saving
                                                    ? null
                                                    : _setFraming,
                                              ),
                                              if (_caption.text
                                                  .trim()
                                                  .isNotEmpty)
                                                Align(
                                                  alignment: _captionTop
                                                      ? const Alignment(0, -.82)
                                                      : const Alignment(0, .82),
                                                  child: IgnorePointer(
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 12,
                                                          ),
                                                      child: _OutlinedCaption(
                                                        text: _caption.text
                                                            .trim(),
                                                        fill:
                                                            _captionColors[_colorIndex]
                                                                .$1,
                                                        stroke:
                                                            _captionColors[_colorIndex]
                                                                .$2,
                                                        size: side * .11,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.l10n.pinchToZoomAndDragTo,
                        textAlign: TextAlign.center,
                        style: NexusText.cap(p),
                      ),
                      if (_image != null)
                        FramingControls(
                          image: _image!,
                          fit: BoxFit.cover,
                          framing: _framing,
                          onChanged: _saving ? null : _setFraming,
                        ),
                      const SizedBox(height: 18),
                      GlassSurface(
                        radius: 22,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.l10n.shape, style: NexusText.strong(p)),
                            const SizedBox(height: 10),
                            NexusSegmentedTabs(
                              labels: [
                                context.l10n.stickerShapeRounded,
                                context.l10n.stickerShapeCircle,
                                context.l10n.stickerShapeFull,
                              ],
                              selected: _shape.index,
                              onChanged: (i) => setState(
                                () => _shape = _StickerShape.values[i],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    context.l10n.whiteOutline,
                                    style: NexusText.strong(p),
                                  ),
                                ),
                                Switch(
                                  value: _outline,
                                  activeTrackColor: p.primary,
                                  onChanged: (v) =>
                                      setState(() => _outline = v),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassSurface(
                        radius: 22,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.l10n.caption, style: NexusText.strong(p)),
                            const SizedBox(height: 10),
                            NexusInput(
                              controller: _caption,
                              hintText: context.l10n.addTextOptional,
                              icon: Icons.text_fields_rounded,
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (var i = 0; i < _captionColors.length; i++)
                                  IconButton(
                                    tooltip: context.l10n.captionColorNumber(i + 1),
                                    isSelected: i == _colorIndex,
                                    onPressed: _saving
                                        ? null
                                        : () => setState(() => _colorIndex = i),
                                    icon: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _captionColors[i].$1,
                                        border: Border.all(
                                          color: i == _colorIndex
                                              ? p.accent
                                              : p.ink3,
                                          width: i == _colorIndex ? 3 : 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                TextButton.icon(
                                  onPressed: () => setState(
                                    () => _captionTop = !_captionTop,
                                  ),
                                  icon: Icon(
                                    _captionTop
                                        ? Icons.vertical_align_top_rounded
                                        : Icons.vertical_align_bottom_rounded,
                                    color: p.accent,
                                  ),
                                  label: Text(
                                    _captionTop ? context.l10n.top : context.l10n.bottom,
                                    style: TextStyle(color: p.accent),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: NexusButton(
                              label: context.l10n.attachGallery,
                              leadingIcon: Icons.photo_library_outlined,
                              tone: NexusButtonTone.soft,
                              onPressed: _saving || _opening
                                  ? null
                                  : () => _pick(),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: NexusButton(
                              label: context.l10n.attachCamera,
                              leadingIcon: Icons.photo_camera_outlined,
                              tone: NexusButtonTone.soft,
                              onPressed: _saving || _opening
                                  ? null
                                  : () => _pick(source: ImageSource.camera),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          // The longer label gets the wider half, so it is not cut
                          // on a small phone.
                          Expanded(
                            flex: 3,
                            child: NexusButton(
                              label: context.l10n.save,
                              tone: NexusButtonTone.soft,
                              onPressed: _image == null || _saving || _opening
                                  ? null
                                  : () => _save(send: false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 5,
                            child: NexusButton(
                              label: context.l10n.saveSend,
                              leadingIcon: Icons.send_rounded,
                              loading: _saving,
                              onPressed: _image == null || _saving || _opening
                                  ? null
                                  : () => _save(send: true),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Clips the photo to the chosen shape and draws the white die-cut outline.
class _StickerFrame extends StatelessWidget {
  const _StickerFrame({
    required this.shape,
    required this.outline,
    required this.child,
  });

  final _StickerShape shape;
  final bool outline;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final border = outline ? Border.all(color: Colors.white, width: 10) : null;
    switch (shape) {
      case _StickerShape.circle:
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(shape: BoxShape.circle, border: border),
          child: ClipOval(child: child),
        );
      case _StickerShape.rounded:
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            border: border,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            child: child,
          ),
        );
      case _StickerShape.full:
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: border),
          child: ClipRect(child: child),
        );
    }
  }
}

/// Bold caption with a thick contrasting stroke (sticker style).
class _OutlinedCaption extends StatelessWidget {
  const _OutlinedCaption({
    required this.text,
    required this.fill,
    required this.stroke,
    required this.size,
  });

  final String text;
  final Color fill;
  final Color stroke;
  final double size;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: 1.05,
    );
    return Stack(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: base.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = size * .18
              ..strokeJoin = StrokeJoin.round
              ..color = stroke,
          ),
        ),
        Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: base.copyWith(color: fill),
        ),
      ],
    );
  }
}

/// Transparent-checkerboard backdrop so the cut-out edges are visible.
class _CheckerBox extends StatelessWidget {
  const _CheckerBox({required this.size, required this.child});
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _CheckerPainter(), child: child),
    );
  }
}

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const cell = 16.0;
    final a = Paint()..color = const Color(0x22FFFFFF);
    final b = Paint()..color = const Color(0x11000000);
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        final even = ((x / cell).floor() + (y / cell).floor()).isEven;
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), even ? a : b);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
