import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../screens/sticker_creator_screen.dart';
import '../screens/sticker_pack_import_screen.dart';
import '../services/sticker_store.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/attachment_picker.dart' show maxPickedAtOnce;
import 'package:image_picker/image_picker.dart';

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
  List<StickerItem> _favourites = const [];
  bool _loading = true;

  /// Selected tab: null = Recent, [_favouritesId] = Favourites, otherwise
  /// the id of a pack in [_packs].
  String? _selectedPackId;
  int _reloadGeneration = 0;

  static const String _favouritesId = '__favourites__';
  bool get _onFavourites => _selectedPackId == _favouritesId;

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
    final favourites = await _store.favourites();
    if (!mounted || generation != _reloadGeneration) return;
    setState(() {
      if ((first || _loading) && _selectedPackId == null && recents.isEmpty) {
        final firstBundled = packs.indexWhere((pack) => pack.builtIn);
        _selectedPackId = packs.isEmpty
            ? null
            : packs[firstBundled < 0 ? 0 : firstBundled].id;
      }
      if (_selectedPackId != null &&
          _selectedPackId != _favouritesId &&
          !packs.any((pack) => pack.id == _selectedPackId)) {
        _selectedPackId = packs.firstOrNull?.id;
      }
      _packs = packs;
      _recents = recents;
      _favourites = favourites;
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
    try {
      // From the gallery (the phone's photo picker), up to 30 at once.
      final images = await ImagePicker().pickMultiImage(
        limit: maxPickedAtOnce,
      );
      if (images.isEmpty || !mounted) return;
      final files = <PlatformFile>[
        for (final x in images.take(maxPickedAtOnce))
          PlatformFile(
            name: x.name.split(RegExp(r'[/\\]')).last,
            size: await x.length(),
            path: kIsWeb ? null : x.path,
            bytes: kIsWeb ? await x.readAsBytes() : null,
          ),
      ];
      if (!mounted) return;

      final id = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => StickerPackImportScreen(files: files),
        ),
      );
      if (id == null || !mounted) return;
      await _reload();
      if (mounted) setState(() => _selectedPackId = id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpenThoseFiles)),
        );
      }
    }
  }

  /// Long-press menu on a sticker: favourite it, or delete one of yours.
  Future<void> _showStickerActions(StickerItem item) async {
    final p = NexusScope.of(context);
    final isFavourite = _store.isFavourite(item);
    // Copies saved from a chat live only in Favourites: removing the
    // favourite is their delete.
    final canDelete = item.isFile && !_onFavourites;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: GlassSurface(
            radius: 24,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: _StickerImage(item: item),
                  ),
                  ListTile(
                    leading: Icon(
                      isFavourite
                          ? Icons.star_outline_rounded
                          : Icons.star_rounded,
                      color: const Color(0xFFF5B400),
                    ),
                    title: Text(
                      isFavourite
                          ? context.l10n.removeFromFavourites
                          : context.l10n.addToFavourites,
                      style: NexusText.strong(p),
                    ),
                    onTap: () => Navigator.pop(ctx, 'favourite'),
                  ),
                  if (canDelete)
                    ListTile(
                      leading: Icon(Icons.delete_outline_rounded,
                          color: p.danger),
                      title: Text(context.l10n.deleteSticker,
                          style: NexusText.strong(p)),
                      onTap: () => Navigator.pop(ctx, 'delete'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'favourite') {
      final added = await _store.toggleFavourite(item);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(
          added ? context.l10n.addedToFavourites : context.l10n.removedFromFavourites,
        ),
      ));
    } else if (action == 'delete') {
      await _confirmDelete(item);
    }
  }

  Future<void> _confirmDelete(StickerItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.deleteSticker2),
        content: Text(context.l10n.itWillBeRemovedFromThis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l10n.delete),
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
    final items = _onFavourites
        ? _favourites
        : _selectedPackId == null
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
                    borderRadius: BorderRadius.circular(NexusRadius.full),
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
                      _TabChip(
                        selected: _onFavourites,
                        tooltip: context.l10n.favourites,
                        onTap: () =>
                            setState(() => _selectedPackId = _favouritesId),
                        child: const Icon(Icons.star_rounded,
                            color: Color(0xFFF5B400)),
                      ),
                      if (_recents.isNotEmpty)
                        _TabChip(
                          selected: _selectedPackId == null,
                          tooltip: context.l10n.recent,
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
                        tooltip: context.l10n.importPack,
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
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _onFavourites
                              ? context.l10n.favourites
                              : _selectedPackId == null
                                  ? context.l10n.recent
                                  : (pack?.name ?? ''),
                          style: NexusText.strong(p),
                        ),
                      ),
                      if (pack != null && pack.id.startsWith('pack:'))
                        IconButton(
                          tooltip: context.l10n.deletePack,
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
                          context.l10n.create,
                          style: TextStyle(
                            color: p.primary,
                            fontWeight: FontWeight.w700,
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              _onFavourites
                                  ? context.l10n.noFavouritesYet
                                  : context.l10n.noStickersHereYet,
                              textAlign: TextAlign.center,
                              style: NexusText.small(p),
                            ),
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
                                onLongPress: () => _showStickerActions(item),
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
      padding: const EdgeInsetsDirectional.only(end: 6),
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
              borderRadius: BorderRadius.circular(NexusRadius.lg),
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
          borderRadius: BorderRadius.circular(NexusRadius.lg),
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
              context.l10n.create,
              style: TextStyle(
                color: p.primary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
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
