import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'chat_image_editor.dart';

/// Opens the review for several picked photos / videos (as WhatsApp does):
/// swipe through them, edit any photo with the same editor as a single
/// photo, drop the ones you don't want, then send them all.
///
/// Returns the items to send, in order (edited photos replaced by their
/// edited copy, each with its caption), or null when the user backs out.
Future<List<ReviewedAttachment>?> openChatPhotoReview(
  BuildContext context,
  List<PlatformFile> files, {
  Future<File?> Function(BuildContext context, File source)? editPhoto,
}) {
  return Navigator.of(context).push<List<ReviewedAttachment>>(
    PageRouteBuilder<List<ReviewedAttachment>>(
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) =>
          ChatPhotoReviewScreen(files: files, editPhoto: editPhoto),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    ),
  );
}

/// One item to send from the review: the file and its caption ('' = none).
class ReviewedAttachment {
  const ReviewedAttachment(this.file, this.caption);
  final PlatformFile file;
  final String caption;
}

/// Whether [file] is a still photo the editor can change (not a video or
/// a GIF, which are sent as they are).
bool reviewCanEdit(PlatformFile file) {
  final path = file.path;
  if (path == null || path.isEmpty) return false;
  final name = file.name.toLowerCase();
  return const ['.jpg', '.jpeg', '.png', '.webp', '.heic', '.heif', '.bmp']
      .any(name.endsWith);
}

class ChatPhotoReviewScreen extends StatefulWidget {
  const ChatPhotoReviewScreen({super.key, required this.files, this.editPhoto});

  final List<PlatformFile> files;

  /// The editor; defaults to the chat's photo editor in "Done" mode.
  final Future<File?> Function(BuildContext context, File source)? editPhoto;

  @override
  State<ChatPhotoReviewScreen> createState() => _ChatPhotoReviewScreenState();
}

class _ChatPhotoReviewScreenState extends State<ChatPhotoReviewScreen> {
  late final List<PlatformFile> _files = List.of(widget.files);
  // Each item's own caption (as in WhatsApp); the box shows the current one.
  late final List<String> _captions = List.filled(
    widget.files.length,
    '',
    growable: true,
  );
  final _caption = TextEditingController();
  final _pages = PageController();
  int _index = 0;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _caption.addListener(() {
      if (_index < _captions.length) _captions[_index] = _caption.text;
    });
  }

  @override
  void dispose() {
    _caption.dispose();
    _pages.dispose();
    super.dispose();
  }

  /// Moves to item [index]: its caption goes into the box.
  void _show(int index) {
    _index = index;
    _caption.value = TextEditingValue(
      text: _captions[index],
      selection: TextSelection.collapsed(offset: _captions[index].length),
    );
  }

  List<ReviewedAttachment> get _result => [
    for (var i = 0; i < _files.length; i++)
      ReviewedAttachment(_files[i], _captions[i].trim()),
  ];

  PlatformFile get _current => _files[_index];

  void _go(int index) {
    setState(() => _show(index));
    if (_pages.hasClients) {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _edit() async {
    final file = _current;
    if (_editing || !reviewCanEdit(file)) return;
    _editing = true;
    try {
      final source = File(file.path!);
      final edited = widget.editPhoto != null
          ? await widget.editPhoto!(context, source)
          : await openChatImageEditor(context, source, doneInsteadOfSend: true);
      if (!mounted || edited == null || edited.path == source.path) return;
      final base = file.name.contains('.')
          ? file.name.substring(0, file.name.lastIndexOf('.'))
          : file.name;
      final size = await edited.length();
      if (!mounted) return;
      setState(() {
        _files[_index] = PlatformFile(
          name: '$base.jpg',
          path: edited.path,
          size: size,
        );
      });
      // A new file path: let Image.file read the edited copy.
      imageCache.evict(FileImage(edited));
    } finally {
      _editing = false;
    }
  }

  void _remove() {
    if (_files.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _files.removeAt(_index);
      _captions.removeAt(_index);
      _show(_index >= _files.length ? _files.length - 1 : _index);
    });
    if (_pages.hasClients) _pages.jumpToPage(_index);
  }

  Widget _preview(PlatformFile file, {required bool thumb}) {
    final path = file.path;
    if (reviewCanEdit(file) || file.name.toLowerCase().endsWith('.gif')) {
      if (path != null && path.isNotEmpty) {
        return Image.file(
          File(path),
          key: ValueKey('review-image-${file.path}'),
          fit: thumb ? BoxFit.cover : BoxFit.contain,
          cacheWidth: thumb ? 160 : null,
          errorBuilder: (_, _, _) => _placeholder(Icons.broken_image_outlined),
        );
      }
    }
    return _placeholder(Icons.videocam_rounded, label: thumb ? null : file.name);
  }

  Widget _placeholder(IconData icon, {String? label}) {
    return Container(
      color: Colors.white10,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white70, size: label == null ? 26 : 64),
          if (label != null) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.videoCannotBeEdited,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canEdit = reviewCanEdit(_current);
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('review-close'),
                    tooltip: l10n.cancel,
                    color: Colors.white,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    child: Text(
                      l10n.reviewCountOf(_index + 1, _files.length),
                      key: const ValueKey('review-counter'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('review-remove'),
                    tooltip: l10n.remove,
                    color: Colors.white,
                    onPressed: _remove,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                  IconButton(
                    key: const ValueKey('review-edit'),
                    tooltip: l10n.editThisPhoto,
                    color: Colors.white,
                    disabledColor: Colors.white30,
                    onPressed: canEdit ? _edit : null,
                    icon: const Icon(Icons.edit_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                key: const ValueKey('review-pages'),
                controller: _pages,
                itemCount: _files.length,
                onPageChanged: (i) => setState(() => _show(i)),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: reviewCanEdit(_files[i]) ? _edit : null,
                  child: Center(child: _preview(_files[i], thumb: false)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
              child: EditorCaptionField(controller: _caption),
            ),
            SizedBox(
              height: 64,
              child: ListView.separated(
                key: const ValueKey('review-strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                itemCount: _files.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) => GestureDetector(
                  key: ValueKey('review-thumb-$i'),
                  onTap: () => _go(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 52,
                    // Black between the frame and the photo: a white photo
                    // shows it is the chosen one too.
                    padding: EdgeInsets.all(i == _index ? 2 : 0),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(NexusRadius.sm),
                      border: Border.all(
                        color: i == _index
                            ? Colors.white
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(NexusRadius.sm),
                      child: _preview(_files[i], thumb: true),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  const Spacer(),
                  FloatingActionButton.extended(
                    key: const ValueKey('review-send'),
                    heroTag: null,
                    backgroundColor: NexusPalette.light.primary,
                    foregroundColor: Colors.white,
                    onPressed: () => Navigator.of(context).pop(_result),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(l10n.sendNCount(_files.length)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
