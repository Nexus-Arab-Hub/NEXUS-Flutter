import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/theme/app_typography.dart';
import '../l10n/l10n.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// WhatsApp-style editor shown before a photo is sent: crop (free or a fixed
/// shape), rotate, draw with a pen, add text, undo. Returns the file to send
/// (the original when nothing was changed, a new JPEG otherwise) or null
/// when the user backs out.
///
/// [doneInsteadOfSend]: the round button is a tick ("Done"), for editing
/// one photo of several in the review before they are all sent.
///
/// [caption]: shows a caption box (as WhatsApp does) bound to it; the
/// caller reads its text after the editor closes.
Future<File?> openChatImageEditor(
  BuildContext context,
  File source, {
  bool doneInsteadOfSend = false,
  TextEditingController? caption,
}) {
  return Navigator.of(context).push<File?>(
    PageRouteBuilder<File?>(
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => ChatImageEditor(
        source: source,
        doneInsteadOfSend: doneInsteadOfSend,
        caption: caption,
      ),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    ),
  );
}

enum _Tool { none, crop, draw, text }

class _Stroke {
  _Stroke(this.color, this.width, [List<Offset>? points])
    : points = points ?? [];
  final Color color;

  /// Relative to the image's shorter side (stays right after rotating).
  final double width;

  /// Normalised 0..1 in the rotated, uncropped image.
  final List<Offset> points;
  _Stroke copy() => _Stroke(color, width, List.of(points));
}

class _TextItem {
  _TextItem(this.text, this.color, this.center, [this.size = .075]);
  String text;
  Color color;
  Offset center;

  /// Font size relative to the image's shorter side.
  double size;
  _TextItem copy() => _TextItem(text, color, center, size);
}

class _Snapshot {
  _Snapshot(this.turns, this.crop, this.strokes, this.texts);
  final int turns;
  final Rect crop;
  final List<_Stroke> strokes;
  final List<_TextItem> texts;
}

class ChatImageEditor extends StatefulWidget {
  const ChatImageEditor({
    super.key,
    required this.source,
    this.doneInsteadOfSend = false,
    this.caption,
  });
  final File source;
  final bool doneInsteadOfSend;
  final TextEditingController? caption;

  @override
  State<ChatImageEditor> createState() => _ChatImageEditorState();
}

class _ChatImageEditorState extends State<ChatImageEditor> {
  static const _full = Rect.fromLTWH(0, 0, 1, 1);
  static const _colors = [
    Colors.white,
    Colors.black,
    Color(0xFFE53935),
    Color(0xFFFDD835),
    Color(0xFF43A047),
    Color(0xFF1E88E5),
    Color(0xFF8E24AA),
  ];
  static const _widths = [.006, .012, .022];

  ui.Image? _image;
  bool _failed = false;
  bool _exporting = false;

  int _turns = 0;
  Rect _crop = _full;
  final List<_Stroke> _strokes = [];
  final List<_TextItem> _texts = [];
  final List<_Snapshot> _undo = [];

  _Tool _tool = _Tool.none;
  Color _color = const Color(0xFFE53935);
  double _width = _widths[1];

  // Crop gesture state.
  double? _aspect; // null = free
  // 0..3 corners (TL, TR, BL, BR), 4 = move, 5..8 edges (L, R, T, B).
  int _dragHandle = -1;
  bool _cropDragging = false; // the thirds grid shows while dragging
  Rect _cropAtStart = _full;
  Offset _dragStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.source.readAsBytes();
      final probe = await ui.instantiateImageCodec(bytes);
      final first = await probe.getNextFrame();
      final w = first.image.width, h = first.image.height;
      first.image.dispose();
      // Cap the long side: plenty for a chat, keeps editing smooth.
      const cap = 2560;
      final big = math.max(w, h) > cap;
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: big && w >= h ? cap : null,
        targetHeight: big && h > w ? cap : null,
      );
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  // ---- geometry -----------------------------------------------------------

  /// Size of the rotated, uncropped image in pixels.
  Size get _rotated {
    final i = _image!;
    return _turns.isOdd
        ? Size(i.height.toDouble(), i.width.toDouble())
        : Size(i.width.toDouble(), i.height.toDouble());
  }

  Rect get _region => _tool == _Tool.crop ? _full : _crop;

  bool get _edited =>
      _turns % 4 != 0 ||
      _crop != _full ||
      _strokes.isNotEmpty ||
      _texts.isNotEmpty;

  Offset _toNorm(Offset local, Size box) {
    final r = _region;
    return Offset(
      r.left + local.dx / box.width * r.width,
      r.top + local.dy / box.height * r.height,
    );
  }

  Offset _toLocal(Offset norm, Size box) {
    final r = _region;
    return Offset(
      (norm.dx - r.left) / r.width * box.width,
      (norm.dy - r.top) / r.height * box.height,
    );
  }

  void _remember() {
    _undo.add(
      _Snapshot(
        _turns,
        _crop,
        [for (final s in _strokes) s.copy()],
        [for (final t in _texts) t.copy()],
      ),
    );
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    setState(() {
      _turns = s.turns;
      _crop = s.crop;
      _strokes
        ..clear()
        ..addAll(s.strokes);
      _texts
        ..clear()
        ..addAll(s.texts);
    });
  }

  /// 90° clockwise: everything drawn turns with the photo.
  void _rotate() {
    _remember();
    Offset r(Offset o) => Offset(1 - o.dy, o.dx);
    setState(() {
      _turns = (_turns + 1) % 4;
      _crop = Rect.fromLTRB(
        1 - _crop.bottom,
        _crop.left,
        1 - _crop.top,
        _crop.right,
      );
      for (final s in _strokes) {
        for (var i = 0; i < s.points.length; i++) {
          s.points[i] = r(s.points[i]);
        }
      }
      for (final t in _texts) {
        t.center = r(t.center);
      }
      if (_aspect != null) _aspect = 1 / _aspect!;
    });
  }

  void _setAspect(double? aspect) {
    setState(() {
      _aspect = aspect;
      if (aspect == null) return;
      // Largest centred rect of that shape.
      final rs = _rotated;
      var w = 1.0, h = rs.width / (aspect * rs.height);
      if (h > 1) {
        h = 1;
        w = aspect * rs.height / rs.width;
      }
      _crop = Rect.fromCenter(
        center: const Offset(.5, .5),
        width: w,
        height: h,
      );
    });
  }

  // ---- crop gestures ------------------------------------------------------

  void _cropStart(Offset local, Size box) {
    _cropAtStart = _crop;
    _dragStart = local;
    final corners = [
      _toLocal(_crop.topLeft, box),
      _toLocal(_crop.topRight, box),
      _toLocal(_crop.bottomLeft, box),
      _toLocal(_crop.bottomRight, box),
    ];
    _dragHandle = -1;
    var best = 40.0; // generous, finger-sized corners
    for (var i = 0; i < 4; i++) {
      final d = (corners[i] - local).distance;
      if (d < best) {
        best = d;
        _dragHandle = i;
      }
    }
    final r = Rect.fromPoints(corners[0], corners[3]);
    if (_dragHandle == -1) {
      // The edges: grab anywhere along a side (as in WhatsApp).
      const reach = 26.0;
      final alongX = local.dx > r.left && local.dx < r.right;
      final alongY = local.dy > r.top && local.dy < r.bottom;
      final edges = <int, double>{
        if (alongY) 5: (local.dx - r.left).abs(),
        if (alongY) 6: (local.dx - r.right).abs(),
        if (alongX) 7: (local.dy - r.top).abs(),
        if (alongX) 8: (local.dy - r.bottom).abs(),
      };
      var near = reach;
      edges.forEach((i, d) {
        if (d < near) {
          near = d;
          _dragHandle = i;
        }
      });
    }
    if (_dragHandle == -1 && r.contains(local)) _dragHandle = 4;
    if (_dragHandle >= 0) setState(() => _cropDragging = true);
  }

  void _cropEnd() {
    if (_cropDragging) setState(() => _cropDragging = false);
    _dragHandle = -1;
  }

  void _cropUpdate(Offset local, Size box) {
    if (_dragHandle < 0) return;
    final d = Offset(
      (local.dx - _dragStart.dx) / box.width,
      (local.dy - _dragStart.dy) / box.height,
    );
    final s = _cropAtStart;
    const minSide = .08;
    Rect next;
    if (_dragHandle == 4) {
      final dx = d.dx.clamp(-s.left, 1 - s.right);
      final dy = d.dy.clamp(-s.top, 1 - s.bottom);
      next = s.shift(Offset(dx, dy));
    } else {
      var l = s.left, t = s.top, r = s.right, b = s.bottom;
      final h = _dragHandle;
      final moveL = h == 0 || h == 2 || h == 5;
      final moveR = h == 1 || h == 3 || h == 6;
      final moveT = h == 0 || h == 1 || h == 7;
      final moveB = h == 2 || h == 3 || h == 8;
      if (moveL) l = (l + d.dx).clamp(0.0, r - minSide);
      if (moveR) r = (r + d.dx).clamp(l + minSide, 1.0);
      if (_aspect != null) {
        // Keep the chosen shape: the other side follows.
        final rs = _rotated;
        final k = rs.width / (_aspect! * rs.height); // height per width
        if (moveL || moveR) {
          final nh = (r - l) * k;
          if (moveT) {
            t = b - nh;
          } else if (moveB) {
            b = t + nh;
          } else {
            final cy = s.center.dy;
            t = cy - nh / 2;
            b = cy + nh / 2;
          }
        } else {
          if (moveT) t = (t + d.dy).clamp(0.0, b - minSide);
          if (moveB) b = (b + d.dy).clamp(t + minSide, 1.0);
          final nw = (b - t) / k;
          final cx = s.center.dx;
          l = cx - nw / 2;
          r = cx + nw / 2;
        }
        if (t < -1e-6 || b > 1 + 1e-6 || l < -1e-6 || r > 1 + 1e-6) return;
        if (r - l < minSide || b - t < minSide) return;
      } else {
        if (moveT) t = (t + d.dy).clamp(0.0, b - minSide);
        if (moveB) b = (b + d.dy).clamp(t + minSide, 1.0);
      }
      next = Rect.fromLTRB(l, t, r, b);
    }
    setState(() => _crop = next);
  }

  // ---- text ---------------------------------------------------------------

  Future<void> _editText([_TextItem? item]) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => _TextDialog(initial: item?.text),
    );
    if (text == null || !mounted) return;
    _remember();
    setState(() {
      if (item == null) {
        if (text.trim().isNotEmpty) {
          _texts.add(
            _TextItem(
              text.trim(),
              _color,
              Offset(_crop.center.dx, _crop.center.dy),
            ),
          );
        }
      } else if (text.trim().isEmpty) {
        _texts.remove(item);
      } else {
        item
          ..text = text.trim()
          ..color = _color;
      }
    });
  }

  // ---- export -------------------------------------------------------------

  Future<void> _send() async {
    if (_exporting) return;
    if (!_edited) {
      Navigator.of(context).pop(widget.source);
      return;
    }
    setState(() => _exporting = true);
    try {
      final rs = _rotated;
      final out = Size(
        (_crop.width * rs.width).roundToDouble(),
        (_crop.height * rs.height).roundToDouble(),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _EditPainter(
        image: _image!,
        turns: _turns,
        region: _crop,
        strokes: _strokes,
        texts: _texts,
        cropOverlay: null,
      ).paint(canvas, out);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(
        out.width.toInt(),
        out.height.toInt(),
      );
      final rgba = await rendered.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = rendered.width, height = rendered.height;
      rendered.dispose();
      picture.dispose();
      final jpeg = await compute(_encodeJpeg, (
        rgba!.buffer.asUint8List(),
        width,
        height,
      ));
      final dir = await getTemporaryDirectory();
      final name = p.basenameWithoutExtension(widget.source.path);
      final file = File(
        p.join(
          dir.path,
          '${name}_edited_${DateTime.now().millisecondsSinceEpoch}.jpg',
        ),
      );
      await file.writeAsBytes(jpeg, flush: true);
      if (mounted) Navigator.of(context).pop(file);
    } catch (_) {
      if (!mounted) return;
      setState(() => _exporting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.couldNotSaveEdits)));
    }
  }

  // ---- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final image = _image;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(l10n),
            Expanded(
              child: image == null
                  ? Center(
                      child: _failed
                          ? Text(
                              l10n.couldNotReadFile,
                              style: const TextStyle(color: Colors.white70),
                            )
                          : const CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(child: _canvas(image)),
                    ),
            ),
            if (image != null) _bottomBar(l10n),
          ],
        ),
      ),
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String tooltip,
    required bool selected,
    required VoidCallback? onPressed,
    Key? key,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: selected ? Colors.white : Colors.transparent,
        foregroundColor: selected ? Colors.black : Colors.white,
        disabledForegroundColor: Colors.white38,
      ),
      icon: Icon(icon),
    );
  }

  Widget _topBar(AppLocalizations l10n) {
    final ready = _image != null && !_exporting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.cancel,
            color: Colors.white,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          const Spacer(),
          _toolButton(
            key: const ValueKey('edit-undo'),
            icon: Icons.undo_rounded,
            tooltip: l10n.undo,
            selected: false,
            onPressed: ready && _undo.isNotEmpty ? _undoLast : null,
          ),
          _toolButton(
            key: const ValueKey('edit-crop'),
            icon: Icons.crop_rotate_rounded,
            tooltip: l10n.cropAndRotate,
            selected: _tool == _Tool.crop,
            onPressed: ready
                ? () {
                    if (_tool != _Tool.crop) _remember();
                    setState(
                      () =>
                          _tool = _tool == _Tool.crop ? _Tool.none : _Tool.crop,
                    );
                  }
                : null,
          ),
          _toolButton(
            key: const ValueKey('edit-text'),
            icon: Icons.title_rounded,
            tooltip: l10n.addText,
            selected: _tool == _Tool.text,
            onPressed: ready
                ? () {
                    setState(() => _tool = _Tool.text);
                    _editText();
                  }
                : null,
          ),
          _toolButton(
            key: const ValueKey('edit-draw'),
            icon: Icons.edit_rounded,
            tooltip: l10n.draw,
            selected: _tool == _Tool.draw,
            onPressed: ready
                ? () => setState(
                    () => _tool = _tool == _Tool.draw ? _Tool.none : _Tool.draw,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _canvas(ui.Image image) {
    final rs = _rotated;
    final r = _region;
    final aspect = (r.width * rs.width) / (r.height * rs.height);
    return AspectRatio(
      aspectRatio: aspect,
      child: LayoutBuilder(
        builder: (context, c) {
          final box = c.biggest;
          final painter = CustomPaint(
            size: box,
            painter: _EditPainter(
              image: image,
              turns: _turns,
              region: r,
              strokes: _strokes,
              texts: _texts,
              cropOverlay: _tool == _Tool.crop ? _crop : null,
              cropGrid: _cropDragging,
            ),
          );
          switch (_tool) {
            case _Tool.crop:
              return GestureDetector(
                onPanStart: (d) => _cropStart(d.localPosition, box),
                onPanUpdate: (d) => _cropUpdate(d.localPosition, box),
                onPanEnd: (_) => _cropEnd(),
                onPanCancel: _cropEnd,
                child: painter,
              );
            case _Tool.draw:
              return GestureDetector(
                onPanStart: (d) {
                  _remember();
                  setState(
                    () => _strokes.add(
                      _Stroke(_color, _width, [_toNorm(d.localPosition, box)]),
                    ),
                  );
                },
                onPanUpdate: (d) => setState(
                  () => _strokes.last.points.add(_toNorm(d.localPosition, box)),
                ),
                child: painter,
              );
            case _Tool.none:
            case _Tool.text:
              final short =
                  math.min(rs.width, rs.height) /
                  (r.width * rs.width) *
                  box.width;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  painter,
                  // Drag a text to move it, tap it to change or delete it.
                  for (final t in _texts)
                    Builder(
                      builder: (context) {
                        final at = _toLocal(t.center, box);
                        final tp = TextPainter(
                          text: TextSpan(
                            text: t.text,
                            style: TextStyle(
                              fontFamily: AppTypography.sansFamily,
                              fontSize: t.size * short,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          textDirection: Directionality.of(context),
                          textAlign: TextAlign.center,
                        )..layout(maxWidth: box.width);
                        return Positioned(
                          left: at.dx - tp.width / 2 - 8,
                          top: at.dy - tp.height / 2 - 8,
                          width: tp.width + 16,
                          height: tp.height + 16,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _editText(t),
                            onPanStart: (_) => _remember(),
                            onPanUpdate: (d) => setState(() {
                              t.center += Offset(
                                d.delta.dx / box.width * r.width,
                                d.delta.dy / box.height * r.height,
                              );
                            }),
                          ),
                        );
                      },
                    ),
                ],
              );
          }
        },
      ),
    );
  }

  Widget _bottomBar(AppLocalizations l10n) {
    if (_tool == _Tool.crop) {
      Widget chip(String label, double? aspect) {
        final on = _aspect == aspect;
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? Colors.white : Colors.white12,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => _setAspect(aspect),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: on ? Colors.black : Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final rs = _rotated;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  chip(l10n.cropFree, null),
                  chip(l10n.cropOriginal, rs.width / rs.height),
                  chip(l10n.cropSquare, 1),
                  chip('3:4', 3 / 4),
                  chip('4:3', 4 / 3),
                  chip('9:16', 9 / 16),
                  chip('16:9', 16 / 9),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('edit-rotate'),
                  tooltip: l10n.rotate,
                  color: Colors.white,
                  onPressed: _rotate,
                  icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                ),
                TextButton(
                  onPressed: () {
                    _remember();
                    setState(() {
                      _crop = _full;
                      _aspect = null;
                    });
                  },
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: Text(l10n.reset),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('edit-crop-done'),
                  onPressed: () => setState(() => _tool = _Tool.none),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                  ),
                  child: Text(l10n.done),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Row(
        children: [
          if (_tool == _Tool.draw || _tool == _Tool.text) ...[
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final c in _colors)
                      GestureDetector(
                        onTap: () => setState(() => _color = c),
                        child: Container(
                          width: 30,
                          height: 30,
                          margin: const EdgeInsetsDirectional.only(end: 8),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _color == c
                                  ? Colors.white
                                  : Colors.white54,
                              width: _color == c ? 3 : 1,
                            ),
                          ),
                        ),
                      ),
                    if (_tool == _Tool.draw)
                      for (final w in _widths)
                        IconButton(
                          tooltip: l10n.penSize,
                          onPressed: () => setState(() => _width = w),
                          icon: Container(
                            width: 8 + w * 700,
                            height: 8 + w * 700,
                            decoration: BoxDecoration(
                              color: _width == w
                                  ? Colors.white
                                  : Colors.white38,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ] else if (widget.caption != null)
            Expanded(child: EditorCaptionField(controller: widget.caption!))
          else
            Expanded(
              child: Text(
                l10n.editPhotoHint,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
          const SizedBox(width: 12),
          FloatingActionButton(
            key: const ValueKey('edit-send'),
            heroTag: null,
            tooltip: widget.doneInsteadOfSend ? l10n.done : l10n.send,
            backgroundColor: NexusPalette.light.primary,
            foregroundColor: Colors.white,
            shape: const CircleBorder(),
            onPressed: _exporting ? null : _send,
            child: _exporting
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    widget.doneInsteadOfSend
                        ? Icons.check_rounded
                        : Icons.send_rounded,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Owns its controller so it lives until the dialog has fully closed.
class _TextDialog extends StatefulWidget {
  const _TextDialog({this.initial});
  final String? initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial ?? '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.initial == null ? l10n.addText : l10n.editText),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        decoration: InputDecoration(hintText: l10n.typeSomething),
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(l10n.delete),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}

Uint8List _encodeJpeg((Uint8List, int, int) a) {
  final (rgba, w, h) = a;
  final image = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: rgba.buffer,
    numChannels: 4,
  );
  return img.encodeJpg(image, quality: 88);
}

/// Draws [region] (normalised, in the rotated image) of the rotated photo
/// with its strokes and texts into the given size. Used both on screen and
/// to render the file that is sent, so what you see is what is sent.
class _EditPainter extends CustomPainter {
  _EditPainter({
    required this.image,
    required this.turns,
    required this.region,
    required this.strokes,
    required this.texts,
    required this.cropOverlay,
    this.cropGrid = false,
  });

  final ui.Image image;
  final int turns;
  final Rect region;
  final List<_Stroke> strokes;
  final List<_TextItem> texts;
  final Rect? cropOverlay;
  final bool cropGrid;

  @override
  void paint(Canvas canvas, Size size) {
    final iw = image.width.toDouble(), ih = image.height.toDouble();
    final rw = turns.isOdd ? ih : iw, rh = turns.isOdd ? iw : ih;
    final short = math.min(rw, rh);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(
      size.width / (region.width * rw),
      size.height / (region.height * rh),
    );
    canvas.translate(-region.left * rw, -region.top * rh);

    canvas.save();
    switch (turns % 4) {
      case 1:
        canvas.translate(rw, 0);
        canvas.rotate(math.pi / 2);
      case 2:
        canvas.translate(rw, rh);
        canvas.rotate(math.pi);
      case 3:
        canvas.translate(0, rh);
        canvas.rotate(3 * math.pi / 2);
    }
    canvas.drawImage(
      image,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width * short
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (s.points.length == 1) {
        canvas.drawPoints(ui.PointMode.points, [
          Offset(s.points.first.dx * rw, s.points.first.dy * rh),
        ], paint);
        continue;
      }
      final path = Path()
        ..moveTo(s.points.first.dx * rw, s.points.first.dy * rh);
      for (final pt in s.points.skip(1)) {
        path.lineTo(pt.dx * rw, pt.dy * rh);
      }
      canvas.drawPath(path, paint);
    }

    for (final t in texts) {
      final light = t.color.computeLuminance() > .5;
      final tp = TextPainter(
        text: TextSpan(
          text: t.text,
          style: TextStyle(
            fontFamily: AppTypography.sansFamily,
            color: t.color,
            fontSize: t.size * short,
            fontWeight: FontWeight.w700,
            shadows: [
              Shadow(
                color: light ? Colors.black54 : Colors.white54,
                blurRadius: t.size * short * .15,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: rw);
      tp.paint(
        canvas,
        Offset(
          t.center.dx * rw - tp.width / 2,
          t.center.dy * rh - tp.height / 2,
        ),
      );
    }
    canvas.restore();

    final crop = cropOverlay;
    if (crop != null) {
      // region is the whole image in crop mode.
      final r = Rect.fromLTRB(
        crop.left * size.width,
        crop.top * size.height,
        crop.right * size.width,
        crop.bottom * size.height,
      );
      final shade = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(r);
      canvas.drawPath(shade, Paint()..color = Colors.black.withValues(alpha: .62));
      final line = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawRect(r, line);
      // Thirds, to help framing: shown while dragging, as in WhatsApp.
      if (cropGrid) {
        final thin = Paint()
          ..color = Colors.white54
          ..strokeWidth = 1;
        for (var i = 1; i < 3; i++) {
          final x = r.left + r.width * i / 3, y = r.top + r.height * i / 3;
          canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), thin);
          canvas.drawLine(Offset(r.left, y), Offset(r.right, y), thin);
        }
      }
      final handle = Paint()
        ..color = Colors.white
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.square;
      // Corner brackets, just outside the frame.
      const l = 22.0, o = 2.0;
      for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        final sx = c.dx == r.left ? 1.0 : -1.0, sy = c.dy == r.top ? 1.0 : -1.0;
        final p = c - Offset(o * sx, o * sy);
        canvas.drawLine(p, p + Offset(l * sx, 0), handle);
        canvas.drawLine(p, p + Offset(0, l * sy), handle);
      }
      // Short bars at the middle of each side: the sides can be dragged.
      const m = 11.0;
      final cx = r.center.dx, cy = r.center.dy;
      if (r.width > 4 * m) {
        canvas.drawLine(Offset(cx - m, r.top - o), Offset(cx + m, r.top - o), handle);
        canvas.drawLine(
            Offset(cx - m, r.bottom + o), Offset(cx + m, r.bottom + o), handle);
      }
      if (r.height > 4 * m) {
        canvas.drawLine(Offset(r.left - o, cy - m), Offset(r.left - o, cy + m), handle);
        canvas.drawLine(
            Offset(r.right + o, cy - m), Offset(r.right + o, cy + m), handle);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EditPainter old) => true;
}

/// The caption box at the bottom of the photo editor and the review (as in
/// WhatsApp): dark, rounded, up to a few lines.
class EditorCaptionField extends StatelessWidget {
  const EditorCaptionField({super.key, required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('caption-field'),
      controller: controller,
      minLines: 1,
      maxLines: 4,
      maxLength: 1000,
      textCapitalization: TextCapitalization.sentences,
      style: const TextStyle(color: Colors.white, fontSize: 15),
      cursorColor: Colors.white,
      decoration: InputDecoration(
        hintText: context.l10n.addACaption,
        hintStyle: const TextStyle(color: Colors.white54),
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: Colors.white.withValues(alpha: .12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
