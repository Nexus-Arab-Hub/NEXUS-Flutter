import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/sticker_store.dart';
import '../widgets/image_framing.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

class StickerPackImportScreen extends StatefulWidget {
  const StickerPackImportScreen({super.key, required this.files});

  final List<PlatformFile> files;

  @override
  State<StickerPackImportScreen> createState() =>
      _StickerPackImportScreenState();
}

class _PackImage {
  _PackImage(this.file);

  final PlatformFile file;
  ImageFraming framing = const ImageFraming();
  Uint8List? thumbnail;
}

class _StickerPackImportScreenState extends State<StickerPackImportScreen> {
  static const _fit = BoxFit.contain;
  final _name = TextEditingController(text: currentL10n().myPack);
  late final _images = widget.files.map(_PackImage.new).toList();
  bool _loading = true;
  bool _opening = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _makeThumbnails();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _makeThumbnails() async {
    for (final entry in _images) {
      try {
        final image = await decodeFramingImage(
          await entry.file.xFile.readAsBytes(),
        );
        try {
          entry.thumbnail = await entry.framing.exportPng(
            image,
            _fit,
            side: 128,
          );
        } finally {
          image.dispose();
        }
      } catch (_) {
        // An empty thumbnail marks an unreadable file in the review grid.
      }
      if (!mounted) return;
    }
    setState(() => _loading = false);
  }

  Future<void> _adjust(_PackImage entry) async {
    if (_opening || _saving) return;
    setState(() => _opening = true);
    try {
      final image = await decodeFramingImage(
        await entry.file.xFile.readAsBytes(),
      );
      try {
        if (!mounted) return;
        final framing = await Navigator.of(context).push<ImageFraming>(
          MaterialPageRoute(
            builder: (_) => ImageFramingScreen(
              title: context.l10n.frameSticker,
              saveLabel: context.l10n.applyFraming,
              image: image,
              fit: _fit,
              initialFraming: entry.framing,
            ),
          ),
        );
        if (framing == null || !mounted) return;
        final thumbnail = await framing.exportPng(image, _fit, side: 128);
        if (!mounted) return;
        setState(() {
          entry.framing = framing;
          entry.thumbnail = thumbnail;
          _error = null;
        });
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          entry.thumbnail = null;
          _error = 'Could not open ${entry.file.name}. Remove it to continue.';
        });
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Stream<Uint8List> _exportImages() async* {
    for (final entry in _images) {
      try {
        final image = await decodeFramingImage(
          await entry.file.xFile.readAsBytes(),
        );
        try {
          yield await entry.framing.exportPng(image, _fit);
        } finally {
          image.dispose();
        }
      } catch (_) {
        entry.thumbnail = null;
        throw FormatException(
          'Could not read ${entry.file.name}. Remove it to continue.',
        );
      }
    }
  }

  Future<void> _save() async {
    if (_saving ||
        _opening ||
        _loading ||
        _images.isEmpty ||
        _images.any((image) => image.thumbnail == null)) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await StickerStore.instance.importPack(
        _name.text,
        _exportImages(),
      );
      if (mounted) Navigator.of(context).pop(id);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is FormatException
            ? error.message
            : context.l10n.couldNotSaveThePackTry;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave =
        !_loading &&
        !_opening &&
        !_saving &&
        _images.isNotEmpty &&
        _images.every((entry) => entry.thumbnail != null);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        body: NexusBackdrop(
          child: SafeArea(
            child: Builder(
              builder: (context) {
                final p = NexusScope.of(context);
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NexusTopRow(
                        title: context.l10n.reviewStickerPack,
                        onBack: () => Navigator.maybePop(context),
                      ),
                      const SizedBox(height: 12),
                      TypingDirection(
                        controller: _name,
                        builder: (_, typingDirection) => TextField(
                          textDirection: typingDirection,
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 30,
                        style: TextStyle(color: p.ink),
                        cursorColor: p.primary,
                        decoration: InputDecoration(
                          labelText: context.l10n.packName,
                          labelStyle: TextStyle(color: p.ink2),
                          counterStyle: TextStyle(color: p.ink2),
                          enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: p.ink3),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: p.primary, width: 2),
                          ),
                        ),
                      )),
                      if (_loading || _saving || _opening)
                        const LinearProgressIndicator(),
                      Expanded(
                        child: _loading
                            ? Center(
                                child: Text(
                                  context.l10n.preparingPreviews,
                                  style: TextStyle(color: p.ink),
                                ),
                              )
                            : _images.isEmpty
                            ? Center(
                                child: Text(
                                  context.l10n.noImagesToImport,
                                  style: TextStyle(color: p.ink),
                                ),
                              )
                            : GridView.builder(
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 166,
                                      mainAxisSpacing: 10,
                                      crossAxisSpacing: 10,
                                    ),
                                itemCount: _images.length,
                                itemBuilder: (context, index) {
                                  final entry = _images[index];
                                  final bytes = entry.thumbnail;
                                  return Material(
                                    color: p.soft,
                                    borderRadius: BorderRadius.circular(NexusRadius.md),
                                    clipBehavior: Clip.antiAlias,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (bytes != null)
                                          InkWell(
                                            onTap: _saving || _opening
                                                ? null
                                                : () => _adjust(entry),
                                            child: Image.memory(
                                              bytes,
                                              fit: BoxFit.contain,
                                              semanticLabel:
                                                  'Adjust framing for ${entry.file.name}',
                                            ),
                                          )
                                        else
                                          Tooltip(
                                            message:
                                                '${entry.file.name} could not be read',
                                            child: Center(
                                              child: Icon(
                                                Icons.broken_image_outlined,
                                                color: p.danger,
                                                semanticLabel:
                                                    context.l10n.unreadableImage,
                                              ),
                                            ),
                                          ),
                                        Align(
                                          alignment:
                                              AlignmentDirectional.topEnd,
                                          child: IconButton.filledTonal(
                                            tooltip:
                                                'Remove ${entry.file.name}',
                                            onPressed: _saving || _opening
                                                ? null
                                                : () => setState(() {
                                                    _images.removeAt(index);
                                                    _error = null;
                                                  }),
                                            icon: const Icon(Icons.close),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(color: p.danger),
                          ),
                        ),
                      Wrap(
                        spacing: 12,
                        alignment: WrapAlignment.end,
                        children: [
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => Navigator.pop(context),
                            style: TextButton.styleFrom(foregroundColor: p.ink),
                            child: Text(context.l10n.cancel),
                          ),
                          FilledButton(
                            onPressed: canSave ? _save : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: p.primary,
                              foregroundColor: Colors.white,
                            ),
                            child: Text(context.l10n.savePack),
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
