import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../screens/sticker_creator_screen.dart';
import '../services/sticker_store.dart';
import 'nexus_ui/nexus_ui.dart';

/// Opens the sticker panel. Resolves with the sticker to send (or null).
Future<StickerItem?> showStickerPicker(BuildContext context) {
  return showModalBottomSheet<StickerItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _StickerPickerSheet(),
  );
}

class _StickerPickerSheet extends StatefulWidget {
  const _StickerPickerSheet();

  @override
  State<_StickerPickerSheet> createState() => _StickerPickerSheetState();
}

class _StickerPickerSheetState extends State<_StickerPickerSheet> {
  final StickerStore _store = StickerStore.instance;
  List<StickerPack> _packs = const [];
  List<StickerItem> _recents = const [];
  bool _loading = true;

  /// -1 = Recent, otherwise index into [_packs].
  String? _selectedPackId;
  int _reloadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _store.version.addListener(_reload);
    _reload(first: true);
  }

  @override
  void dispose() {
    _store.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload({bool first = false}) async {
    final generation = ++_reloadGeneration;
    final packs = await _store.loadPacks();
    final recents = await _store.recents();
    if (!mounted || generation != _reloadGeneration) return;
    setState(() {
      if ((first || _loading) && _selectedPackId == null && recents.isEmpty) {
        final firstBundled = packs.indexWhere((pack) => pack.builtIn);
        _selectedPackId = packs.isEmpty
            ? null
            : packs[firstBundled < 0 ? 0 : firstBundled].id;
      }
      if (_selectedPackId != null &&
          !packs.any((pack) => pack.id == _selectedPackId)) {
        _selectedPackId = packs.firstOrNull?.id;
      }
      _packs = packs;
      _recents = recents;
      _loading = false;
    });
  }

  void _send(StickerItem item) {
    _store.markUsed(item);
    Navigator.of(context).pop(item);
  }

  Future<void> _create() async {
    final result = await StickerCreatorScreen.open(context);
    if (result == null || !mounted) return;
    if (result.send) {
      _send(result.item);
      return;
    }
    await _reload();
    if (mounted) setState(() => _selectedPackId = 'mine');
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg', 'gif'],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;

    final name = await _askPackName();
    if (name == null || !mounted) return;

    final images = <Uint8List>[
      for (final f in picked.files)
        if (f.bytes != null && f.bytes!.isNotEmpty) f.bytes!,
    ];
    final count = await _store.importPack(name, images);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          count == 0
              ? 'Those files could not be used as stickers.'
              : 'Imported $count sticker${count == 1 ? '' : 's'}.',
        ),
      ),
    );
    await _reload();
    if (!mounted) return;
    setState(() => _selectedPackId = _packs.lastOrNull?.id);
  }

  Future<String?> _askPackName() {
    final controller = TextEditingController(text: 'My pack');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Name this pack'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(hintText: 'Pack name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(StickerItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete sticker?'),
        content: const Text('It will be removed from this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await _store.delete(item);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final height = MediaQuery.sizeOf(context).height * .56;
    final pack = _packs.where((pack) => pack.id == _selectedPackId).firstOrNull;
    final items = _selectedPackId == null
        ? _recents
        : (pack?.stickers ?? const []);
    final isMine = pack?.id == 'mine';

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: GlassSurface(
          radius: 28,
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.ink3.withValues(alpha: .4),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 10),
                // Tabs: Recent · packs · actions
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      if (_recents.isNotEmpty)
                        _TabChip(
                          selected: _selectedPackId == null,
                          tooltip: 'Recent',
                          onTap: () => setState(() => _selectedPackId = null),
                          child: Icon(Icons.history_rounded, color: p.ink2),
                        ),
                      for (var i = 0; i < _packs.length; i++)
                        _TabChip(
                          selected: _selectedPackId == _packs[i].id,
                          tooltip: _packs[i].name,
                          onTap: () =>
                              setState(() => _selectedPackId = _packs[i].id),
                          child: _packs[i].id == 'mine'
                              ? Icon(
                                  Icons.face_retouching_natural_rounded,
                                  color: p.ink2,
                                )
                              : _packs[i].stickers.isEmpty
                              ? Icon(Icons.collections_outlined, color: p.ink2)
                              : _StickerImage(item: _packs[i].stickers.first),
                        ),
                      _TabChip(
                        selected: false,
                        tooltip: 'Import pack',
                        onTap: _import,
                        child: Icon(
                          Icons.file_download_outlined,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _selectedPackId == null
                              ? 'Recent'
                              : (pack?.name ?? ''),
                          style: NexusText.strong(p),
                        ),
                      ),
                      if (pack != null && pack.id.startsWith('pack:'))
                        IconButton(
                          tooltip: 'Delete pack',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: p.ink3,
                          ),
                          onPressed: () => _store.deletePack(pack),
                        ),
                      TextButton.icon(
                        onPressed: _create,
                        icon: Icon(Icons.add_rounded, color: p.primary),
                        label: Text(
                          'Create',
                          style: TextStyle(
                            color: p.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: NexusLoader())
                      : items.isEmpty && !isMine
                      ? Center(
                          child: Text(
                            'No stickers here yet.',
                            style: NexusText.small(p),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                              ),
                          itemCount: items.length + (isMine ? 1 : 0),
                          itemBuilder: (context, i) {
                            if (isMine && i == 0) {
                              return _CreateTile(onTap: _create);
                            }
                            final item = items[isMine ? i - 1 : i];
                            return PressScale(
                              pressedScale: .88,
                              child: GestureDetector(
                                onTap: () => _send(item),
                                onLongPress: item.isFile
                                    ? () => _confirmDelete(item)
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: _StickerImage(item: item),
                                ),
                              ),
                            );
                          },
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

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.selected,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: selected
                  ? p.primary.withValues(alpha: p.isDark ? .35 : .14)
                  : Colors.transparent,
              border: Border.all(
                color: selected
                    ? p.primary.withValues(alpha: .6)
                    : Colors.transparent,
              ),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _CreateTile extends StatelessWidget {
  const _CreateTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: p.primary.withValues(alpha: .5),
            width: 1.5,
          ),
          color: p.primary.withValues(alpha: .08),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_photo_alternate_outlined, color: p.primary),
            const SizedBox(height: 4),
            Text(
              'Create',
              style: TextStyle(
                color: p.primary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StickerImage extends StatelessWidget {
  const _StickerImage({required this.item});
  final StickerItem item;

  @override
  Widget build(BuildContext context) {
    if (item.assetPath != null) {
      return Image.asset(
        item.assetPath!,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
      );
    }
    return FutureBuilder<Uint8List>(
      future: item.loadBytes(),
      builder: (context, snap) => snap.hasData
          ? Image.memory(
              snap.data!,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            )
          : const SizedBox.shrink(),
    );
  }
}
