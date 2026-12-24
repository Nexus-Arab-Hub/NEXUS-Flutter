import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../utils/open_file.dart';
import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import '../models/chat_models.dart';
import '../models/download_progress.dart';
import '../services/media_saver.dart';
import '../services/user_service.dart' show PrivacySettingsStore;
import '../widgets/conversation_message_bubble.dart';
import '../widgets/message_status_tick.dart';
import '../widgets/nexus_ui/nexus_tokens.dart';

/// Gets the local file for a media message (cache first, then the same
/// download the chat already uses). Null when it cannot be had.
typedef ChatMediaFileResolver = Future<File?> Function(ChatMessage message);

/// What the chat lets the viewer do with a message, all through the chat's
/// existing flows (no new server calls). Each is optional; a missing one
/// hides its button.
class ChatMediaActions {
  const ChatMediaActions({this.onEdit, this.onForward, this.onDelete});

  /// Edit a copy of the photo and send it to this chat. The viewer closes
  /// first.
  final void Function(ChatMessage message, File file)? onEdit;

  /// Forward the message to other chats. The viewer closes first.
  final void Function(ChatMessage message)? onForward;

  /// Ask how to delete it (sheet shown over the viewer). Call `close` to
  /// leave the viewer once a choice is made.
  final void Function(
    BuildContext viewerContext,
    ChatMessage message,
    VoidCallback close,
  )?
  onDelete;
}

/// Opens [items] (the chat's photos and videos, oldest first) full screen
/// on top of the chat, at [initial]: swipe between them, pinch or
/// double-tap to zoom, drag down to close, save to the phone.
Future<void> openChatMediaViewer(
  BuildContext context, {
  required List<ChatMessage> items,
  required ChatMessage initial,
  required ChatMediaFileResolver resolveFile,
  Uint8List? Function(ChatMessage message)? previewBytes,
  ChatMediaActions actions = const ChatMediaActions(),
  ChatDownloadProgress? downloadProgress,
  bool isGroup = false,
}) {
  final index = items.indexWhere((m) => m.localId == initial.localId);
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => ChatMediaViewer(
        items: index < 0 ? [initial] : items,
        initialIndex: index < 0 ? 0 : index,
        resolveFile: resolveFile,
        previewBytes: previewBytes,
        actions: actions,
        downloadProgress: downloadProgress,
        isGroup: isGroup,
      ),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

class ChatMediaViewer extends StatefulWidget {
  const ChatMediaViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.resolveFile,
    this.previewBytes,
    this.actions = const ChatMediaActions(),
    this.downloadProgress,
    this.isGroup = false,
  });

  /// For the ticks, which follow the same rule as in the chat.
  final bool isGroup;
  final List<ChatMessage> items;
  final int initialIndex;
  final ChatMediaFileResolver resolveFile;
  final Uint8List? Function(ChatMessage message)? previewBytes;
  final ChatMediaActions actions;

  /// The chat's running downloads: a video still downloading shows how
  /// much has arrived instead of a bare spinner.
  final ChatDownloadProgress? downloadProgress;

  @override
  State<ChatMediaViewer> createState() => _ChatMediaViewerState();
}

class _ChatMediaViewerState extends State<ChatMediaViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  /// Resolved files, so swiping back does not download again.
  final Map<String, Future<File?>> _files = {};

  bool _chrome = true;
  bool _zoomed = false;
  bool _saving = false;
  double _drag = 0;

  ChatMessage get _current => widget.items[_index];

  Future<File?> _fileFor(ChatMessage m) =>
      _files.putIfAbsent(m.localId, () => widget.resolveFile(m));

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final file = await _fileFor(_current);
      if (file == null) throw const FileSystemException('missing');
      final where = await MediaSaver.save(
        file,
        isVideo: hasVideoMessageAttachment(_current),
        fileName: _current.attachment?.fileName,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            where == SavedTo.gallery
                ? l10n.savedToGallery
                : l10n.savedToDownloads,
          ),
        ),
      );
    } on MediaSaverDenied {
      messenger.showSnackBar(SnackBar(content: Text(l10n.allowPhotosToSave)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.couldNotSaveMedia)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openWith() async {
    final messenger = ScaffoldMessenger.of(context);
    final file = await _fileFor(_current);
    if (file == null) return;
    final problem = await openFileOrExplain(file.path);
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  /// The phone's own share sheet (WhatsApp, Telegram, Mail, AirDrop, …)
  /// over the viewer; the viewer stays where it is.
  Future<void> _share(BuildContext buttonContext) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    // Where the sheet points from (needed on iPad, harmless elsewhere).
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final file = await _fileFor(_current);
    if (file == null || !mounted) return;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              file.path,
              mimeType: _current.attachment?.mimeType,
              name: _current.attachment?.fileName,
            ),
          ],
          sharePositionOrigin: origin,
        ),
      );
    } catch (e) {
      debugPrint('MEDIA: share sheet failed: ${e.runtimeType}');
      messenger.showSnackBar(SnackBar(content: Text(l10n.couldNotShareMedia)));
    }
  }

  Future<void> _edit() async {
    final onEdit = widget.actions.onEdit;
    final m = _current;
    final file = await _fileFor(m);
    if (onEdit == null || file == null || !mounted) return;
    Navigator.of(context).pop();
    onEdit(m, file);
  }

  void _forward() {
    final onForward = widget.actions.onForward;
    if (onForward == null) return;
    final m = _current;
    Navigator.of(context).pop();
    onForward(m);
  }

  void _delete() {
    final onDelete = widget.actions.onDelete;
    if (onDelete == null) return;
    onDelete(context, _current, () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _jumpTo(int i) {
    if (i == _index) return;
    _pages.jumpToPage(i);
  }

  Future<void> _more(BuildContext buttonContext) async {
    final l10n = context.l10n;
    final box = buttonContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final at = box.localToGlobal(
      Offset(0, box.size.height + 6),
      ancestor: overlay,
    );
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF262626),
      position: RelativeRect.fromRect(
        at & box.size,
        Offset.zero & overlay.size,
      ),
      items: [
        _menuItem('save', Icons.download_rounded, l10n.saveToPhone),
        _menuItem('open', Icons.open_in_new_rounded, l10n.openWith),
      ],
    );
    switch (choice) {
      case 'save':
        await _save();
      case 'open':
        await _openWith();
    }
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) =>
      PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 12),
            Text(label, style: const TextStyle(color: Colors.white)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final m = _current;
    final fade = (1 - (_drag.abs() / 400)).clamp(0.0, 1.0);
    final who = m.isMe
        ? l10n.you
        : (m.senderName.trim().isEmpty ? l10n.conversation : m.senderName);
    final when = latinDigits(
      DateFormat(
        'dd/MM/yyyy, h:mm a',
        Localizations.localeOf(context).toString(),
      ).format(m.createdAt.toLocal()),
    );
    final video = hasVideoMessageAttachment(m);
    final canEdit = !video && widget.actions.onEdit != null;
    final canForward = m.canForward && widget.actions.onForward != null;
    final canDelete = widget.actions.onDelete != null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: fade),
        body: Stack(
          children: [
            // Drag down (or up) to close, when not zoomed in.
            GestureDetector(
              onTap: () => setState(() => _chrome = !_chrome),
              onVerticalDragUpdate: _zoomed
                  ? null
                  : (d) => setState(() => _drag += d.delta.dy),
              onVerticalDragEnd: _zoomed
                  ? null
                  : (d) {
                      if (_drag.abs() > 120 ||
                          (d.primaryVelocity ?? 0).abs() > 900) {
                        Navigator.of(context).maybePop();
                      } else {
                        setState(() => _drag = 0);
                      }
                    },
              child: Transform.translate(
                offset: Offset(0, _drag),
                child: PageView.builder(
                  controller: _pages,
                  physics: _zoomed
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  itemCount: widget.items.length,
                  onPageChanged: (i) => setState(() {
                    _index = i;
                    _zoomed = false;
                  }),
                  itemBuilder: (context, i) {
                    final item = widget.items[i];
                    final video = hasVideoMessageAttachment(item);
                    return FutureBuilder<File?>(
                      future: _fileFor(item),
                      builder: (context, snap) {
                        final file = snap.data;
                        if (video) {
                          if (file == null) {
                            final failed =
                                snap.connectionState == ConnectionState.done;
                            final progress = widget.downloadProgress;
                            if (failed || progress == null) {
                              return _Waiting(failed: failed);
                            }
                            return ListenableBuilder(
                              listenable: progress,
                              builder: (context, _) => _Waiting(
                                failed: false,
                                progress: progress.of(
                                  item.attachment?.assetId ?? '',
                                ),
                              ),
                            );
                          }
                          return _VideoPage(
                            key: ValueKey('video-${item.localId}'),
                            file: file,
                            active: i == _index,
                            showControls: _chrome,
                            bottomInset: widget.items.length > 1 ? 170 : 110,
                          );
                        }
                        final preview = widget.previewBytes?.call(item);
                        final ImageProvider? image = file != null
                            ? FileImage(file)
                            : (preview != null && preview.isNotEmpty
                                  ? MemoryImage(preview)
                                  : null);
                        if (image == null) {
                          return _Waiting(
                            failed:
                                snap.connectionState == ConnectionState.done,
                          );
                        }
                        return _ZoomableImage(
                          key: ValueKey('image-${item.localId}'),
                          image: image,
                          onZoomChanged: (z) {
                            if (z != _zoomed) setState(() => _zoomed = z);
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ),

            // Top: back, who sent it and when, edit + more.
            _Fade(
              visible: _chrome && _drag == 0,
              child: CustomPaint(
                key: const ValueKey('media-top-shade'),
                painter: const _ShadePainter(fromTop: true),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, _shadeFade),
                    child: Row(
                      children: [
                        _GlassCircle(
                          tooltip: l10n.back,
                          icon: Icons.arrow_back_ios_new_rounded,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  who,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  when,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xD9FFFFFF),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _GlassGroup(
                          children: [
                            if (canEdit)
                              _GlassIcon(
                                key: const ValueKey('media-edit'),
                                tooltip: l10n.editAndSendPhoto,
                                icon: Icons.edit_rounded,
                                onPressed: _edit,
                              ),
                            Builder(
                              builder: (buttonContext) => _GlassIcon(
                                key: const ValueKey('media-more'),
                                tooltip: l10n.moreMediaOptions,
                                icon: Icons.more_horiz_rounded,
                                onPressed: () => _more(buttonContext),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom: time + ticks, the strip of all photos and videos,
            // share / forward + save / delete.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _Fade(
                visible: _chrome && _drag == 0,
                child: CustomPaint(
                  key: const ValueKey('media-bottom-shade'),
                  // A video brings its own, which also covers its time bar.
                  painter: video ? null : const _ShadePainter(fromTop: false),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            16,
                            _shadeFade,
                            16,
                            8,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: _TimeAndTicks(
                              message: m,
                              isGroup: widget.isGroup,
                            ),
                          ),
                        ),
                        if (widget.items.length > 1)
                          _Strip(
                            items: widget.items,
                            index: _index,
                            previewBytes: widget.previewBytes,
                            onTap: _jumpTo,
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                          child: Row(
                            children: [
                              Builder(
                                builder: (buttonContext) => _GlassCircle(
                                  key: const ValueKey('media-share'),
                                  tooltip: l10n.shareMedia,
                                  icon: Icons.ios_share_rounded,
                                  onPressed: () => _share(buttonContext),
                                ),
                              ),
                              const Spacer(),
                              _GlassGroup(
                                children: [
                                  if (canForward)
                                    _GlassIcon(
                                      key: const ValueKey('media-forward'),
                                      tooltip: l10n.forwardMedia,
                                      icon: Icons.reply_rounded,
                                      mirror: true,
                                      onPressed: _forward,
                                    ),
                                  _GlassIcon(
                                    key: const ValueKey('media-save'),
                                    tooltip: l10n.saveToPhone,
                                    icon: Icons.download_rounded,
                                    busy: _saving,
                                    onPressed: _saving ? null : _save,
                                  ),
                                ],
                              ),
                              const Spacer(),
                              if (canDelete)
                                _GlassCircle(
                                  key: const ValueKey('media-delete'),
                                  tooltip: l10n.delete,
                                  icon: Icons.delete_outline_rounded,
                                  onPressed: _delete,
                                )
                              else
                                const SizedBox(width: 52),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.failed, this.progress});
  final bool failed;

  /// How much of a downloading video has arrived, shown under the ring.
  final DownloadProgress? progress;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: failed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white70,
                  size: 40,
                ),
                const SizedBox(height: 10),
                Text(
                  context.l10n.couldNotOpenTheFile,
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 32,
                  child: CircularProgressIndicator(
                    value: progress?.fraction,
                    strokeWidth: 2.5,
                    color: Colors.white,
                    backgroundColor: progress?.fraction == null
                        ? null
                        : Colors.white24,
                  ),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    progress!.label,
                    key: const ValueKey('viewer-download-label'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Pinch to zoom, double-tap to zoom in on the tapped spot or back out.
class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({
    super.key,
    required this.image,
    required this.onZoomChanged,
  });

  final ImageProvider image;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _anim =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 220),
      )..addListener(() {
        final a = _animation;
        if (a != null) _transform.value = a.value;
      });
  Animation<Matrix4>? _animation;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transform.addListener(() {
      widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01);
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    const scale = 2.5;
    final end = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              -_tap.dx * (scale - 1),
              -_tap.dy * (scale - 1),
              0,
              1,
            )
            ..scaleByDouble(scale, scale, 1, 1));
    _animation = Matrix4Tween(
      begin: _transform.value,
      end: end,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _tap = d.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        child: SizedBox.expand(
          child: Image(
            image: widget.image,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const _Waiting(failed: true),
          ),
        ),
      ),
    );
  }
}

/// A video inside the viewer: plays when its page is showing, pauses when
/// swiped away; tap the centre button to play or pause, drag the bar to seek.
class _VideoPage extends StatefulWidget {
  const _VideoPage({
    super.key,
    required this.file,
    required this.active,
    required this.showControls,
    this.bottomInset = 8,
  });

  final File file;
  final bool active;
  final bool showControls;
  final double bottomInset;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final VideoPlayerController _c = VideoPlayerController.file(widget.file);
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_tick);
    _c
        .initialize()
        .then((_) {
          if (!mounted) return;
          setState(() => _ready = true);
          if (widget.active) _c.play();
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (old.active && !widget.active) _c.pause();
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    _c.dispose();
    super.dispose();
  }

  void _toggle() {
    final v = _c.value;
    if (v.isPlaying) {
      _c.pause();
    } else {
      if (v.duration > Duration.zero && v.position >= v.duration) {
        _c.seekTo(Duration.zero);
      }
      _c.play();
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const _Waiting(failed: true);
    if (!_ready) return const _Waiting(failed: false);
    final v = _c.value;
    final total = v.duration.inMilliseconds.toDouble();
    final pos = v.position.inMilliseconds.clamp(0, v.duration.inMilliseconds);
    final controls = widget.showControls || !v.isPlaying;
    return Stack(
      alignment: Alignment.center,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: v.aspectRatio == 0 ? 16 / 9 : v.aspectRatio,
            child: VideoPlayer(_c),
          ),
        ),
        AnimatedOpacity(
          opacity: controls ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(
            ignoring: !controls,
            child: Material(
              color: Colors.black45,
              shape: const CircleBorder(),
              child: IconButton(
                key: const ValueKey('media-play'),
                iconSize: 40,
                color: Colors.white,
                tooltip: v.isPlaying ? context.l10n.pause : context.l10n.play,
                onPressed: _toggle,
                icon: Icon(
                  v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedOpacity(
            opacity: controls ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: !controls,
              child: CustomPaint(
                painter: const _ShadePainter(fromTop: false),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    // Sits above the viewer's own bottom bar.
                    padding: EdgeInsets.fromLTRB(
                      16,
                      _shadeFade,
                      16,
                      widget.bottomInset,
                    ),
                    child: Row(
                      children: [
                        Text(
                          _fmt(v.position),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: total <= 0 ? 0 : pos.toDouble(),
                            max: total <= 0 ? 1 : total,
                            activeColor: Colors.white,
                            inactiveColor: Colors.white24,
                            thumbColor: Colors.white,
                            onChanged: total <= 0
                                ? null
                                : (x) => _c.seekTo(
                                    Duration(milliseconds: x.round()),
                                  ),
                          ),
                        ),
                        Text(
                          _fmt(v.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Fade extends StatelessWidget {
  const _Fade({required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration: const Duration(milliseconds: 160),
    child: IgnorePointer(ignoring: !visible, child: child),
  );
}

/// How far the shade behind the bars takes to fade into the photo.
const double _shadeFade = 28;

/// The dark shade behind the white words of the top and bottom bars, so they
/// can be read over a white photo too: even behind the words, then fading
/// out over [_shadeFade].
class _ShadePainter extends CustomPainter {
  const _ShadePainter({required this.fromTop});
  final bool fromTop;

  static const _dark = Color(0xA8000000);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final even = (1 - _shadeFade / size.height).clamp(0.0, 1.0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
          end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
          colors: const [_dark, _dark, Color(0x00000000)],
          stops: [0, even, 1],
        ).createShader(rect),
    );
  }

  /// Taps and drags on the shade still reach the photo under it.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_ShadePainter old) => old.fromTop != fromTop;
}

/// The dark frosted look of the buttons (as on iOS / WhatsApp).
BoxDecoration _glass(BorderRadius radius) => BoxDecoration(
  color: const Color(0xFF242424).withValues(alpha: .92),
  borderRadius: radius,
  border: Border.all(color: const Color(0x24FFFFFF)),
  boxShadow: const [
    BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4)),
  ],
);

class _GlassCircle extends StatelessWidget {
  const _GlassCircle({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: _glass(BorderRadius.circular(NexusRadius.xl)),
    child: _GlassIcon(tooltip: tooltip, icon: icon, onPressed: onPressed),
  );
}

class _GlassGroup extends StatelessWidget {
  const _GlassGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    height: 52,
    padding: EdgeInsets.symmetric(horizontal: children.length > 1 ? 8 : 0),
    decoration: _glass(BorderRadius.circular(NexusRadius.xl)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          SizedBox(width: children.length > 1 ? 44 : 52, child: children[i]),
        ],
      ],
    ),
  );
}

class _GlassIcon extends StatelessWidget {
  const _GlassIcon({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.busy = false,
    this.mirror = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    Widget glyph = busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : Icon(icon, size: 25);
    if (mirror && !busy) {
      // "Forward" is the reply arrow turned around.
      glyph = Transform.flip(flipX: true, child: glyph);
    }
    return IconButton(
      tooltip: tooltip,
      color: Colors.white,
      onPressed: onPressed,
      icon: glyph,
    );
  }
}

class _TimeAndTicks extends StatelessWidget {
  const _TimeAndTicks({required this.message, required this.isGroup});
  final ChatMessage message;
  final bool isGroup;

  @override
  Widget build(BuildContext context) {
    final time = latinDigits(
      DateFormat(
        'h:mm a',
        Localizations.localeOf(context).toString(),
      ).format(message.createdAt.toLocal()),
    );
    const shadow = [Shadow(color: Color(0x99000000), blurRadius: 6)];
    final tick = message.isMe
        ? messageTickFor(
            message.status,
            isGroup: isGroup,
            readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
          )
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          time,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            shadows: shadow,
          ),
        ),
        if (tick != null) ...[
          const SizedBox(width: 6),
          Icon(
            tick.icon,
            size: 17,
            semanticLabel: tick.label,
            color: tick.isRead
                ? kReadTickOnMaroon
                : message.status == ChatMessageStatus.failed
                ? const Color(0xFFFF8A80)
                : Colors.white,
            shadows: shadow,
          ),
        ],
      ],
    );
  }
}

/// Every photo and video of the chat in a row; the open one is bigger and
/// stays in the middle. Tap one to go to it.
class _Strip extends StatefulWidget {
  const _Strip({
    required this.items,
    required this.index,
    required this.previewBytes,
    required this.onTap,
  });
  final List<ChatMessage> items;
  final int index;
  final Uint8List? Function(ChatMessage message)? previewBytes;
  final ValueChanged<int> onTap;

  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  static const _w = 34.0, _gap = 2.0, _active = 46.0;
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.index * (_w + _gap),
  );

  @override
  void didUpdateWidget(_Strip old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && _scroll.hasClients) {
      _scroll.animateTo(
        widget.index * (_w + _gap),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: LayoutBuilder(
        builder: (context, c) {
          // Padding so the first and last can sit in the middle too.
          final side = (c.maxWidth - _active) / 2;
          return ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side),
            itemCount: widget.items.length,
            itemBuilder: (context, i) {
              final m = widget.items[i];
              final on = i == widget.index;
              final bytes = widget.previewBytes?.call(m);
              final video = hasVideoMessageAttachment(m);
              return GestureDetector(
                key: ValueKey('media-thumb-$i'),
                onTap: () => widget.onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: on ? _active : _w,
                  margin: EdgeInsets.symmetric(
                    horizontal: _gap / 2,
                    vertical: on ? 0 : 6,
                  ),
                  // A dark line between the frame and the photo: a white
                  // photo shows it is the open one too.
                  padding: EdgeInsets.all(on ? 2 : 0),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A2A2A),
                    borderRadius: BorderRadius.circular(on ? 6 : 3),
                    border: on
                        ? Border.all(color: Colors.white, width: 2)
                        : null,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (bytes != null && bytes.isNotEmpty)
                        Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          cacheWidth: 120,
                          errorBuilder: (_, _, _) => const SizedBox(),
                        ),
                      if (video)
                        const Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
