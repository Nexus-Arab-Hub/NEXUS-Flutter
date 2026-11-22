import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/announcement_model.dart';
import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/create_announcement_sheet.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

class _AnnouncementCacheEntry {
  final List<AnnouncementModel> announcements;
  final bool hasMore;
  final int page;

  const _AnnouncementCacheEntry({
    required this.announcements,
    required this.hasMore,
    required this.page,
  });
}

final Map<String, _AnnouncementCacheEntry> _announcementCache = {};

/// Announcement actions, mirroring the backend rules in the workspace
/// service (announcement_ops.go): update/delete are allowed for the
/// announcement's creator or a workspace ADMIN; pin is ADMIN-only. There is
/// no unpin endpoint — `POST /announcements/{id}/pin` always pins (and
/// clears any other pin), so the UI never offers an "Unpin" action.
class AnnouncementPermissions {
  const AnnouncementPermissions._();

  static bool canEdit({required WorkspaceRole role, required bool isCreator}) =>
      isCreator || role.isAdmin;

  static bool canDelete({
    required WorkspaceRole role,
    required bool isCreator,
  }) =>
      isCreator || role.isAdmin;

  /// Pinning an already pinned announcement is a no-op on the server.
  static bool canPin({required WorkspaceRole role, required bool isPinned}) =>
      role.isAdmin && !isPinned;
}

class AnnouncementsScreen extends StatefulWidget {
  final String workspaceId;
  final WorkspaceRole role;

  /// Shown under the page title (optional — display only).
  final String workspaceTitle;

  /// Scroll to this announcement once it is loaded and highlight it
  /// briefly (opened from Home). Ignored if it isn't on the loaded page.
  final String? focusAnnouncementId;

  const AnnouncementsScreen({
    super.key,
    required this.workspaceId,
    required this.role,
    this.workspaceTitle = '',
    this.focusAnnouncementId,
    this.service,
  });

  /// Defaults to a [WorkspaceService] owned by the screen (tests pass one).
  final WorkspaceService? service;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  late final WorkspaceService _service;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorMessage;
  List<AnnouncementModel> _announcements = [];
  bool _hasMore = false;
  int _page = 1;
  String? _currentUserId;
  bool _isPosting = false;
  bool _openingAsset = false;
  final Map<String, String> _creatorNames = {};

  /// The announcement opened from Home: scrolled to once, highlighted for a
  /// moment, then shown like the others.
  final GlobalKey _focusKey = GlobalKey();
  final ScrollController _scroll = ScrollController();
  bool _focusRevealed = false;
  bool _focusHighlighted = false;
  Timer? _focusTimer;

  bool get _canManage => widget.role.isStaff;

  bool _isFocus(AnnouncementModel item) =>
      widget.focusAnnouncementId != null &&
      widget.focusAnnouncementId!.isNotEmpty &&
      item.id == widget.focusAnnouncementId;

  /// After a build that shows the focused announcement: bring it into view
  /// and highlight it once.
  void _revealFocusSoon() {
    if (_focusRevealed || widget.focusAnnouncementId == null) return;
    if (!_announcements.any(_isFocus)) return;
    _focusRevealed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealFocus());
  }

  /// The list builds rows lazily, so a card far down has no widget yet:
  /// step down a screen at a time until it is built, then bring it into
  /// view and highlight it.
  Future<void> _revealFocus() async {
    for (var step = 0; step < 30 && mounted; step++) {
      if (_focusKey.currentContext != null || !_scroll.hasClients) break;
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      _scroll.jumpTo(
        (position.pixels + position.viewportDimension * .8)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble(),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    final target = _focusKey.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: .15,
      );
    }
    if (!mounted) return;
    setState(() => _focusHighlighted = true);
    _focusTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _focusHighlighted = false);
    });
  }

  /// [card] marked as the focused one: keyed for scrolling, with a soft glow
  /// while highlighted.
  Widget _focusable(AnnouncementModel item, Widget card, NexusPalette p) {
    if (!_isFocus(item)) return card;
    return AnimatedContainer(
      key: _focusKey,
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          if (_focusHighlighted)
            BoxShadow(
              color: p.primary.withValues(alpha: .35),
              blurRadius: 18,
              spreadRadius: 2,
            ),
        ],
      ),
      child: card,
    );
  }

  bool _isCreator(AnnouncementModel item) {
    final id = _currentUserId;
    if (id == null || id.isEmpty || item.createdBy.isEmpty) return false;
    return item.createdBy == id;
  }

  bool _canEdit(AnnouncementModel item) => AnnouncementPermissions.canEdit(
        role: widget.role,
        isCreator: _isCreator(item),
      );

  bool _canDelete(AnnouncementModel item) =>
      AnnouncementPermissions.canDelete(
        role: widget.role,
        isCreator: _isCreator(item),
      );

  bool _canPin(AnnouncementModel item) => AnnouncementPermissions.canPin(
        role: widget.role,
        isPinned: item.isPinned,
      );

  AnnouncementModel? get _pinned {
    for (final item in _announcements) {
      if (item.isPinned) return item;
    }
    return null;
  }

  List<AnnouncementModel> get _recent {
    final items = _announcements.where((a) => !a.isPinned).toList();
    items.sort((a, b) {
      final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return items;
  }

  void _persistCache() {
    _announcementCache[widget.workspaceId] = _AnnouncementCacheEntry(
      announcements: List<AnnouncementModel>.from(_announcements),
      hasMore: _hasMore,
      page: _page,
    );
  }

  /// List API often omits `materials`. Keep files we already know about
  /// so the chip does not vanish after leaving the page.
  List<AnnouncementModel> _keepLocalFiles(
    List<AnnouncementModel> incoming,
    List<AnnouncementModel> previous,
  ) {
    if (previous.isEmpty) return incoming;
    final prev = {for (final item in previous) item.id: item};
    return incoming.map((item) {
      final old = prev[item.id];
      if (old == null) return item;
      final materials =
          item.materials.isNotEmpty ? item.materials : old.materials;
      final comments = item.commentsCount > 0
          ? item.commentsCount
          : old.commentsCount;
      if (materials == item.materials && comments == item.commentsCount) {
        return item;
      }
      return item.copyWith(materials: materials, commentsCount: comments);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
    final cached = _announcementCache[widget.workspaceId];
    if (cached != null) {
      _announcements = List<AnnouncementModel>.from(cached.announcements);
      _hasMore = cached.hasMore;
      _page = cached.page;
      _isLoading = false;
    }
    _load();
    _service.getCurrentUserId().then((id) {
      if (mounted) setState(() => _currentUserId = id);
    });
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _scroll.dispose();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final showSpinner = _announcements.isEmpty;
    if (mounted && showSpinner) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final data = await _service.listAnnouncements(
        widget.workspaceId,
        page: 1,
      );
      if (!mounted) return;
      final previous = _announcements.isNotEmpty
          ? _announcements
          : (_announcementCache[widget.workspaceId]?.announcements ??
              const <AnnouncementModel>[]);
      setState(() {
        _announcements = _keepLocalFiles(data.announcements, previous);
        _hasMore = data.hasMore;
        _page = 1;
        _isLoading = false;
        _errorMessage = null;
      });
      _persistCache();
      _resolveCreatorNames(data.announcements);
      _hydrateCommentCounts(data.announcements);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load announcements.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);

    try {
      final data = await _service.listAnnouncements(
        widget.workspaceId,
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _page += 1;
        _hasMore = data.hasMore;
        _isLoadingMore = false;
        final existing = _announcements.map((a) => a.id).toSet();
        _announcements = [
          ..._announcements,
          ...data.announcements.where((a) => !existing.contains(a.id)),
        ];
      });
      _persistCache();
      _resolveCreatorNames(data.announcements);
      _hydrateCommentCounts(data.announcements);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  void _setCommentCount(String announcementId, int count) {
    setState(() {
      _announcements = _announcements
          .map(
            (a) => a.id == announcementId
                ? a.copyWith(commentsCount: count)
                : a,
          )
          .toList();
    });
    _persistCache();
  }

  Future<void> _hydrateCommentCounts(List<AnnouncementModel> items) async {
    await Future.wait(items.map((item) async {
      if (item.id.isEmpty) return;
      try {
        final comments = await _service.listAnnouncementComments(item.id);
        if (!mounted) return;
        _setCommentCount(item.id, comments.length);
        _persistCache();
      } catch (_) {}
    }));
  }

  String _authorName(AnnouncementModel item) {
    if (item.createdByName.trim().isNotEmpty) {
      return item.createdByName.trim();
    }
    final cached = _creatorNames[item.createdBy];
    if (cached != null && cached.trim().isNotEmpty) {
      return cached.trim();
    }
    return 'Staff';
  }

  Future<void> _resolveCreatorNames(List<AnnouncementModel> items) async {
    final ids = <String>{};
    for (final item in items) {
      if (item.createdBy.isEmpty) continue;
      if (item.createdByName.trim().isNotEmpty) continue;
      if (_creatorNames.containsKey(item.createdBy)) continue;
      ids.add(item.createdBy);
    }

    for (final id in ids) {
      final name = await _service.getUserDisplayName(id);
      if (!mounted) return;
      if (name == null || name.isEmpty) continue;
      setState(() => _creatorNames[id] = name);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showNexusSnack(context, message);
  }

  Future<void> _openAsset(AnnouncementMaterial material) async {
    final assetId = material.assetId.trim();
    if (assetId.isEmpty || _openingAsset) return;
    setState(() => _openingAsset = true);

    try {
      final info = await _service.getWorkspaceAssetDownload(
        workspaceId: widget.workspaceId,
        assetId: assetId,
      );
      if (!mounted) return;
      if (info == null || info.url.isEmpty) {
        _showMessage('Could not get a download URL.');
        return;
      }

      final bytes = await _service.fetchPresignedBytes(info.url);
      if (!mounted) return;

      var name = info.fileName.trim().isEmpty
          ? (material.fileName.trim().isEmpty
              ? assetId
              : material.fileName.trim())
          : info.fileName.trim();
      name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${Directory.systemTemp.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;

      final result = await OpenFilex.open(file.path);
      if (mounted && result.type != ResultType.done) {
        _showMessage(
          'Downloaded to ${file.path}\n'
          'Could not open it automatically.',
        );
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not open the file.');
    } finally {
      if (mounted) setState(() => _openingAsset = false);
    }
  }

  Future<void> _openCreate() async {
    if (!_canManage || _isPosting) return;

    final result = await showCreateAnnouncementSheet(
      context,
      workspaceId: widget.workspaceId,
    );
    if (result == null || !mounted) return;

    setState(() => _isPosting = true);

    try {
      var created = await _service.createAnnouncement(
        workspaceId: widget.workspaceId,
        title: result.title,
        content: result.content,
        materials: result.materials.map((m) => m.toJson()).toList(),
      );
      if (created.createdAt == null) {
        created = created.copyWith(createdAt: DateTime.now());
      }
      if (created.materials.isEmpty && result.materials.isNotEmpty) {
        created = created.copyWith(materials: result.materials);
      }
      if (!mounted) return;
      setState(() {
        _announcements = [created, ..._announcements];
        _isPosting = false;
      });
      _persistCache();
      _resolveCreatorNames([created]);
      _showMessage('Announcement posted.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _isPosting = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isPosting = false);
      _showMessage('Could not post the announcement.');
    }
  }

  Future<void> _openEdit(AnnouncementModel item) async {
    if (!_canEdit(item)) return;
    final result = await showCreateAnnouncementSheet(
      context,
      workspaceId: widget.workspaceId,
      initialTitle: item.title,
      initialContent: item.content,
      initialMaterials: item.materials,
      isEditing: true,
    );

    if (result == null || !mounted) return;

    try {
      final updated = await _service.updateAnnouncement(
        id: item.id,
        title: result.title,
        content: result.content,
        materials: result.attachmentsChanged
            ? result.materials.map((m) => m.toJson()).toList()
            : null,
      );
      if (!mounted) return;
      setState(() {
        _announcements = _announcements.map((a) {
          if (a.id != item.id) return a;
          return a.copyWith(
            title: updated.title.trim().isEmpty ? result.title : updated.title,
            content: updated.content.trim().isEmpty
                ? result.content
                : updated.content,
            materials: result.attachmentsChanged
                ? result.materials
                : a.materials,
          );
        }).toList();
      });
      _persistCache();
      _showMessage('Announcement updated.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not update the announcement.');
    }
  }

  Future<void> _pin(AnnouncementModel item) async {
    if (!_canPin(item)) return;

    try {
      await _service.pinAnnouncement(item.id);
      if (!mounted) return;
      setState(() {
        _announcements = [
          item.copyWith(isPinned: true),
          ..._announcements
              .where((a) => a.id != item.id)
              .map((a) => a.copyWith(isPinned: false)),
        ];
      });
      _persistCache();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _delete(AnnouncementModel item) async {
    if (!_canDelete(item)) return;
    final ok = await _showDeleteConfirmDialog(
      context,
      title: 'Delete Announcement?',
      body:
          'This action cannot be undone. All comments and '
          'attachments will also be removed.',
    );
    if (ok != true || !mounted) return;

    try {
      await _service.deleteAnnouncement(item.id);
      if (!mounted) return;
      setState(() {
        _announcements = _announcements.where((a) => a.id != item.id).toList();
      });
      _persistCache();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _openComments(AnnouncementModel item) async {
    await Navigator.push<void>(
      context,
      nexusPushRoute((context) => _CommentsSheet(
        service: _service,
        announcement: item,
        currentUserId: _currentUserId,
        canManage: _canManage,
        authorName: _authorName(item),
        onCount: (count) {
          if (!mounted) return;
          _setCommentCount(item.id, count);
        },
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Stack(
              children: [
                RefreshIndicator(
                  color: p.primary,
                  onRefresh: _load,
                  child: ListView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                    children: [
                      RiseIn(
                        offsetY: 8,
                        child: NexusTopRow(
                          title: 'Announcements',
                          subtitle: widget.workspaceTitle.trim().isEmpty
                              ? 'Workspace announcements'
                              : widget.workspaceTitle.trim(),
                          onBack: () => Navigator.pop(context),
                          trailing: [
                            if (_canManage)
                              NexusBrandIconButton(
                                icon: Icons.add_rounded,
                                tooltip: 'Create announcement',
                                onPressed: _isPosting ? null : _openCreate,
                              )
                            else
                              const CurrentUserAvatar(radius: 20),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ..._buildBody(p),
                    ],
                  ),
                ),
                if (_isPosting || _openingAsset)
                  Positioned.fill(
                    child: ColoredBox(
                      color: p.ground.withValues(alpha: .45),
                      child: const NexusLoader(),
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }

  List<Widget> _buildBody(NexusPalette p) {
    if (_isLoading) {
      return const [SizedBox(height: 80), NexusLoader()];
    }

    if (_errorMessage != null) {
      return [
        RiseIn(
          child: NexusErrorCard(
            title: 'Could not load announcements',
            message: _errorMessage!,
            onRetry: _load,
          ),
        ),
      ];
    }

    final pinned = _pinned;
    final recent = _recent;
    final pinInk = p.isDark ? const Color(0xFFF7B6C4) : p.primary;
    _revealFocusSoon();

    return [
      RiseIn(
        delay: const Duration(milliseconds: 60),
        child: Row(
          children: [
            Icon(Icons.push_pin_rounded, size: 16, color: pinInk),
            const SizedBox(width: 6),
            NexusOverLabel('Pinned', color: pinInk),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (pinned != null)
        RiseIn(
          delay: const Duration(milliseconds: 100),
          child: _focusable(
            pinned,
            AnnouncementCard(
              announcement: pinned,
              pinnedStyle: true,
              canEdit: _canEdit(pinned),
              canDelete: _canDelete(pinned),
              canPin: _canPin(pinned),
              authorName: _authorName(pinned),
              onEdit: () => _openEdit(pinned),
              onPin: () => _pin(pinned),
              onDelete: () => _delete(pinned),
              onComments: () => _openComments(pinned),
              onOpenAttachment: _openAsset,
            ),
            p,
          ),
        )
      else
        GlassSurface(
          radius: 22,
          padding: const EdgeInsets.all(16),
          child: Text('No pinned announcement', style: NexusText.small(p)),
        ),
      const SizedBox(height: 22),
      RiseIn(
        delay: const Duration(milliseconds: 140),
        child: Text(
          'Recent announcements',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: p.ink,
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (recent.isEmpty)
        const NexusEmptyCard(
          icon: Icons.campaign_outlined,
          tone: NexusTone.blue,
          title: 'No announcements yet',
          text: 'Updates from your instructors will appear here.',
        )
      else
        for (var i = 0; i < recent.length; i++)
          Padding(
            key: ValueKey('announcement-${recent[i].id}'),
            padding: const EdgeInsets.only(bottom: 10),
            child: RiseIn(
              delay: Duration(milliseconds: (200 + i * 70).clamp(0, 600)),
              offsetY: 12,
              child: _focusable(
                recent[i],
                AnnouncementCard(
                  announcement: recent[i],
                  pinnedStyle: false,
                  canEdit: _canEdit(recent[i]),
                  canDelete: _canDelete(recent[i]),
                  canPin: _canPin(recent[i]),
                  authorName: _authorName(recent[i]),
                  onEdit: () => _openEdit(recent[i]),
                  onPin: () => _pin(recent[i]),
                  onDelete: () => _delete(recent[i]),
                  onComments: () => _openComments(recent[i]),
                  onOpenAttachment: _openAsset,
                ),
                p,
              ),
            ),
          ),
      if (_hasMore) ...[
        const SizedBox(height: 4),
        NexusGlassButton(
          label: 'Load more',
          loading: _isLoadingMore,
          onPressed: _isLoadingMore ? null : _loadMore,
        ),
      ],
    ];
  }
}

Future<bool?> _showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
}) {
  return showNexusDeleteDialog(context, title: title, message: body);
}

class AnnouncementCard extends StatelessWidget {
  final AnnouncementModel announcement;
  final bool pinnedStyle;
  final bool canEdit;
  final bool canDelete;
  final bool canPin;
  final String authorName;
  final VoidCallback onEdit;
  final VoidCallback onPin;
  final VoidCallback onDelete;
  final VoidCallback onComments;
  final void Function(AnnouncementMaterial material) onOpenAttachment;

  const AnnouncementCard({
    super.key,
    required this.announcement,
    required this.pinnedStyle,
    required this.canEdit,
    required this.canDelete,
    required this.canPin,
    required this.authorName,
    required this.onEdit,
    required this.onPin,
    required this.onDelete,
    required this.onComments,
    required this.onOpenAttachment,
  });

  Widget? _menu(NexusPalette p) {
    if (!(canEdit || canDelete || canPin)) return null;
    final menu = NexusMenuButton<_AnnouncementMenu>(
      tooltip: 'More actions',
      iconColor: pinnedStyle ? Colors.white : null,
      items: [
        if (canEdit)
          const NexusMenuItem(
            value: _AnnouncementMenu.edit,
            icon: Icons.edit_outlined,
            label: 'Edit',
          ),
        // No Unpin: the backend has no unpin endpoint.
        if (canPin)
          const NexusMenuItem(
            value: _AnnouncementMenu.pin,
            icon: Icons.push_pin_outlined,
            label: 'Pin',
          ),
        if (canDelete)
          const NexusMenuItem(
            value: _AnnouncementMenu.delete,
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            danger: true,
          ),
      ],
      onSelected: (value) {
        switch (value) {
          case _AnnouncementMenu.edit:
            onEdit();
          case _AnnouncementMenu.pin:
            onPin();
          case _AnnouncementMenu.delete:
            onDelete();
        }
      },
    );
    return menu;
  }

  Widget _materials(NexusPalette p) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final material in announcement.materials)
          GestureDetector(
            onTap: material.assetId.trim().isEmpty
                ? null
                : () => onOpenAttachment(material),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: NexusToneChip(
                label: material.fileName.trim().isEmpty
                    ? 'File'
                    : material.fileName,
                tone: pinnedStyle ? NexusTone.hero : NexusTone.neutral,
                icon: Icons.attach_file_rounded,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final name = authorName.trim().isEmpty ? 'Staff' : authorName.trim();
    final count = announcement.commentsCount;
    final countText = count > 0
        ? '$count ${count == 1 ? 'comment' : 'comments'}'
        : 'No comments yet';

    if (pinnedStyle) {
      return NexusHeroCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF6DCDF),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    nexusInitials(name),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF5C0F1D),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      if (announcement.createdAt != null)
                        Text(
                          _formatDateTime(announcement.createdAt!),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: nexusOnHero,
                          ),
                        ),
                    ],
                  ),
                ),
                const NexusToneChip(
                  label: 'Pinned',
                  tone: NexusTone.hero,
                  icon: Icons.push_pin_rounded,
                ),
                if (_menu(p) != null) _menu(p)!,
              ],
            ),
            const SizedBox(height: 12),
            Text(
              announcement.title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              announcement.content,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.5,
                color: nexusOnHero,
              ),
            ),
            if (announcement.materials.isNotEmpty) ...[
              const SizedBox(height: 12),
              _materials(p),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: .18)),
                ),
              ),
              child: InkWell(
                onTap: onComments,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        countText,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      const Text(
                        'Add comment',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFF6DCDF),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final menu = _menu(p);
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
      interactive: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NexusPersonAvatar(
                initials: nexusInitials(name),
                tone: nexusToneFor(announcement.createdBy.isEmpty
                    ? name
                    : announcement.createdBy),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NexusText.strong(p),
                    ),
                    if (announcement.createdAt != null)
                      Text(
                        _formatDateTime(announcement.createdAt!),
                        style: NexusText.cap(p),
                      ),
                  ],
                ),
              ),
              ?menu,
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(announcement.title, style: NexusText.title(p)),
                const SizedBox(height: 6),
                Text(
                  announcement.content,
                  style: NexusText.body(p).copyWith(fontSize: 13),
                ),
                if (announcement.materials.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _materials(p),
                ],
                const SizedBox(height: 10),
                InkWell(
                  onTap: onComments,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 16,
                          color: p.ink3,
                        ),
                        const SizedBox(width: 6),
                        Text(countText, style: NexusText.cap(p)),
                        const Spacer(),
                        Text(
                          'Add comment',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.isDark
                                ? const Color(0xFFF08AA0)
                                : p.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = date.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${months[local.month - 1]} ${local.day}, ${local.year} • $hour12:$minute $period';
  }
}

enum _AnnouncementMenu { edit, pin, delete }

class _CommentsSheet extends StatefulWidget {
  final WorkspaceService service;
  final AnnouncementModel announcement;
  final String? currentUserId;
  final bool canManage;
  final void Function(int count) onCount;
  final String authorName;

  const _CommentsSheet({
    required this.service,
    required this.announcement,
    required this.onCount,
    this.currentUserId,
    this.canManage = false,
    this.authorName = '',
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _controller = TextEditingController();
  final _editController = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _editingId;
  List<AnnouncementComment> _comments = [];
  final Map<String, String> _names = {};
  final Map<String, Uint8List> _photos = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _editController.dispose();
    super.dispose();
  }

  bool _isMine(AnnouncementComment comment) {
    final id = widget.currentUserId;
    if (id == null || id.isEmpty || comment.userId.isEmpty) return false;
    return comment.userId == id;
  }

  bool _canEdit(AnnouncementComment comment) => _isMine(comment);

  bool _canDelete(AnnouncementComment comment) =>
      _isMine(comment) || widget.canManage;

  List<AnnouncementComment> get _visibleComments {
    final items = [..._comments];
    items.sort(_oldestFirst);
    return items;
  }

  int _oldestFirst(AnnouncementComment a, AnnouncementComment b) {
    final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return aDate.compareTo(bDate);
  }

  String _nameFor(AnnouncementComment comment) {
    if (comment.userName.trim().isNotEmpty) return comment.userName.trim();
    final cached = _names[comment.userId];
    if (cached != null && cached.trim().isNotEmpty) return cached.trim();
    return 'Member';
  }

  Future<void> _resolveNames(List<AnnouncementComment> items) async {
    final ids = <String>{};
    for (final comment in items) {
      if (comment.userId.isEmpty) continue;
      if (comment.userName.trim().isNotEmpty) continue;
      if (_names.containsKey(comment.userId)) continue;
      ids.add(comment.userId);
    }
    for (final id in ids) {
      final name = await widget.service.getUserDisplayName(id);
      if (!mounted) return;
      if (name == null || name.isEmpty) continue;
      setState(() => _names[id] = name);
    }
  }

  Future<void> _resolvePhotos(List<AnnouncementComment> items) async {
    final ids = <String>{};
    for (final comment in items) {
      final id = comment.userId.trim();
      if (id.isEmpty || _photos.containsKey(id)) continue;
      ids.add(id);
    }
    await Future.wait(ids.map((id) async {
      try {
        final bytes = await widget.service.fetchUserAvatarBytes(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        setState(() => _photos[id] = bytes);
      } catch (_) {}
    }));
  }

  Future<void> _load() async {
    try {
      final items =
          await widget.service.listAnnouncementComments(widget.announcement.id);
      if (!mounted) return;
      items.sort(_oldestFirst);
      setState(() {
        _comments = items;
        _loading = false;
      });
      widget.onCount(items.length);
      _resolveNames(items);
      _resolvePhotos(items);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load comments.';
      });
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);

    try {
      var created = await widget.service.addAnnouncementComment(
        announcementId: widget.announcement.id,
        content: text,
      );
      created = created.copyWith(
        createdAt: created.createdAt ?? DateTime.now(),
      );
      if (!mounted) return;
      setState(() {
        _comments = [..._comments, created];
        _controller.clear();
        _sending = false;
      });
      widget.onCount(_comments.length);
      _resolveNames([created]);
      _resolvePhotos([created]);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showNexusSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
    }
  }

  void _startEdit(AnnouncementComment comment) {
    setState(() {
      _editingId = comment.id;
      _editController.text = comment.content;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingId = null;
      _editController.clear();
    });
  }

  Future<void> _saveEdit(AnnouncementComment comment) async {
    final text = _editController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);

    try {
      final updated = await widget.service.updateAnnouncementComment(
        announcementId: widget.announcement.id,
        commentId: comment.id,
        content: text,
      );
      if (!mounted) return;
      setState(() {
        _comments = _comments
            .map(
              (c) => c.id == comment.id
                  ? c.copyWith(
                      content: updated.content.isEmpty ? text : updated.content,
                    )
                  : c,
            )
            .toList();
        _editingId = null;
        _sending = false;
      });
      _editController.clear();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showNexusSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
    }
  }

  Future<void> _deleteComment(AnnouncementComment comment) async {
    final ok = await _showDeleteConfirmDialog(
      context,
      title: 'Delete Comment?',
      body: 'This action cannot be undone.',
    );
    if (ok != true || !mounted) return;

    try {
      await widget.service.deleteAnnouncementComment(
        announcementId: widget.announcement.id,
        commentId: comment.id,
      );
      if (!mounted) return;
      setState(() {
        _comments = _comments.where((c) => c.id != comment.id).toList();
      });
      widget.onCount(_comments.length);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      showNexusSnack(context, e.message, error: true);
    }
  }

  String _formatClock(DateTime date) {
    final local = date.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day} • $hour12:$minute $period';
  }

  String _commentTime(AnnouncementComment comment) {
    final date = comment.createdAt;
    if (date == null) return '';
    final local = date.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return _formatClock(date);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleComments;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            final a = widget.announcement;
            final List<Widget> list;
            if (_loading) {
              list = const [SizedBox(height: 60), NexusLoader()];
            } else if (_error != null) {
              list = [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: NexusText.body(p),
                  ),
                ),
              ];
            } else if (visible.isEmpty) {
              list = [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      Text('No comments yet', style: NexusText.title(p)),
                      const SizedBox(height: 6),
                      Text(
                        'Be the first to start the conversation.',
                        textAlign: TextAlign.center,
                        style: NexusText.small(p),
                      ),
                    ],
                  ),
                ),
              ];
            } else {
              list = [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  RiseIn(
                    key: ValueKey('comment-${visible[i].id}'),
                    delay: Duration(milliseconds: (i * 40).clamp(0, 280)),
                    offsetY: 10,
                    child: _buildCommentRow(visible[i]),
                  ),
                ],
              ];
            }

            final meta = [
              if (_authorLabel.isNotEmpty) _authorLabel,
              if (a.createdAt != null) _formatClock(a.createdAt!),
            ].join(' • ');

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: NexusTopRow(
                    title: 'Comments (${visible.length})',
                    onBack: () => Navigator.pop(context),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    children: [
                      GlassSurface(
                        radius: 22,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (a.isPinned) ...[
                              const NexusToneChip(
                                label: 'Pinned',
                                tone: NexusTone.maroon,
                                icon: Icons.push_pin_rounded,
                              ),
                              const SizedBox(height: 6),
                            ],
                            Text(a.title, style: NexusText.title(p)),
                            if (meta.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(meta, style: NexusText.cap(p)),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      ...list,
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    4,
                    12,
                    12,
                  ),
                  child: NexusComposer(
                    controller: _controller,
                    hintText: 'Add a comment',
                    floating: true,
                    sending: _sending && _editingId == null,
                    onSend: _sending ? null : _send,
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  /// "Dr. Hany Fawzy" line under the announcement title (best effort).
  String get _authorLabel => widget.authorName.trim();

  Widget _buildCommentRow(AnnouncementComment comment) {
    final editing = _editingId == comment.id;
    final name = _nameFor(comment);
    final photo = _photos[comment.userId.trim()];
    final mine = _isMine(comment);

    return NexusCommentBubble(
      initials: nexusInitials(name),
      tone: mine ? NexusTone.maroon : nexusToneFor(comment.userId),
      avatar: photo != null
          ? NexusPersonAvatar(
              initials: '',
              tone: NexusTone.neutral,
              image: Image.memory(photo, fit: BoxFit.cover),
            )
          : null,
      name: name,
      time: _commentTime(comment),
      mine: mine,
      highlighted: editing,
      onEdit: !editing && _canEdit(comment) ? () => _startEdit(comment) : null,
      onDelete: !editing && _canDelete(comment)
          ? () => _deleteComment(comment)
          : null,
      child: editing
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NexusArea(
                  controller: _editController,
                  minLines: 1,
                  maxLines: 4,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    NexusButton(
                      label: 'Cancel',
                      tone: NexusButtonTone.soft,
                      compact: true,
                      onPressed: _cancelEdit,
                    ),
                    const SizedBox(width: 8),
                    NexusButton(
                      label: 'Save',
                      compact: true,
                      loading: _sending,
                      onPressed: _sending ? null : () => _saveEdit(comment),
                    ),
                  ],
                ),
              ],
            )
          : Text(comment.content),
    );
  }
}
