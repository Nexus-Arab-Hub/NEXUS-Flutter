import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/announcement_model.dart';
import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/create_announcement_sheet.dart';
import '../widgets/current_user_avatar.dart';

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

  const AnnouncementsScreen({
    super.key,
    required this.workspaceId,
    required this.role,
  });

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

  bool get _canManage => widget.role.isStaff;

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
    _service = WorkspaceService();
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
    _service.dispose();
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _CommentsSheet(
        service: _service,
        announcement: item,
        currentUserId: _currentUserId,
        canManage: _canManage,
        onCount: (count) {
          if (!mounted) return;
          _setCommentCount(item.id, count);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Workspace Announcements',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        actions: [
          const Padding(
            padding: EdgeInsets.only(right: 16),
            child: CurrentUserAvatar(radius: 16),
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildBody(),
          if (_isPosting || _openingAsset)
            const ColoredBox(
              color: Color(0x66FFFFFF),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF7D0418)),
              ),
            ),
        ],
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton(
              onPressed: _openCreate,
              backgroundColor: const Color(0xFF7D0418),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.add_rounded,
                color: Colors.white,
                size: 28,
              ),
            )
          : null,
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF7D0418)),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF556066)),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _load,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7D0418),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final pinned = _pinned;
    final recent = _recent;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        const Row(
          children: [
            Expanded(
              child: Text(
                'Pinned',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1C1E),
                ),
              ),
            ),
            Icon(
              Icons.push_pin_rounded,
              color: Color(0xFFE0BFBD),
              size: 20,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (pinned != null)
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
          )
        else
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'No pinned announcement',
              style: TextStyle(color: Color(0xFF838786), fontSize: 13),
            ),
          ),
        const SizedBox(height: 22),
        const Text(
          'Recent Announcements',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                'No announcements yet',
                style: TextStyle(color: Color(0xFF556066)),
              ),
            ),
          )
        else
          ...[
            for (final item in recent) ...[
              AnnouncementCard(
                announcement: item,
                pinnedStyle: false,
                canEdit: _canEdit(item),
                canDelete: _canDelete(item),
                canPin: _canPin(item),
                authorName: _authorName(item),
                onEdit: () => _openEdit(item),
                onPin: () => _pin(item),
                onDelete: () => _delete(item),
                onComments: () => _openComments(item),
                onOpenAttachment: _openAsset,
              ),
              const SizedBox(height: 12),
            ],
          ],
        if (_hasMore) ...[
          const SizedBox(height: 8),
          Center(
            child: Material(
              color: const Color(0xFFD8E4EB),
              borderRadius: BorderRadius.circular(24),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: _isLoadingMore ? null : _loadMore,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                  child: _isLoadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF556066),
                          ),
                        )
                      : const Text(
                          'Load More',
                          style: TextStyle(
                            color: Color(0xFF556066),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

Future<bool?> _showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
}) {
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    builder: (context) {
      return Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFDAD6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.delete_forever_rounded,
                  color: Color(0xFF93000A),
                  size: 24,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF556066),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1A1C1E),
                        side: const BorderSide(color: Color(0xFFDDDCE0)),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFBA1A1A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Delete',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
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

  @override
  Widget build(BuildContext context) {
    final onMaroon = pinnedStyle;
    final titleColor = onMaroon ? Colors.white : const Color(0xFF1A1C1E);
    final metaColor =
        onMaroon ? Colors.white.withValues(alpha: 0.85) : const Color(0xFF6B7280);
    final bodyColor =
        onMaroon ? Colors.white : const Color(0xFF1A1C1E);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
      decoration: BoxDecoration(
        color: onMaroon ? const Color(0xFFB42335) : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: onMaroon
                    ? Colors.white.withValues(alpha: 0.22)
                    : const Color(0xFFD8E4EB),
                child: Text(
                  _initials(authorName),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: onMaroon ? Colors.white : const Color(0xFF1A1C1E),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      announcement.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _metaLine(announcement),
                      style: TextStyle(fontSize: 13, color: metaColor),
                    ),
                  ],
                ),
              ),
              if (canEdit || canDelete || canPin)
                PopupMenuButton<_AnnouncementMenu>(
                  tooltip: 'More',
                  padding: EdgeInsets.zero,
                  offset: const Offset(0, 40),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  icon: Icon(
                    Icons.more_vert,
                    color: onMaroon ? Colors.white : const Color(0xFF1A1C1E),
                  ),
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
                  itemBuilder: (context) => [
                    if (canEdit)
                      const PopupMenuItem(
                        value: _AnnouncementMenu.edit,
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 20),
                            SizedBox(width: 12),
                            Text('Edit'),
                          ],
                        ),
                      ),
                    // No Unpin: the backend has no unpin endpoint.
                    if (canPin)
                      const PopupMenuItem(
                        value: _AnnouncementMenu.pin,
                        child: Row(
                          children: [
                            Icon(Icons.push_pin_outlined, size: 20),
                            SizedBox(width: 12),
                            Text('Pin'),
                          ],
                        ),
                      ),
                    if (canDelete)
                      const PopupMenuItem(
                        value: _AnnouncementMenu.delete,
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              size: 20,
                              color: Color(0xFFB42335),
                            ),
                            SizedBox(width: 12),
                            Text(
                              'Delete',
                              style: TextStyle(color: Color(0xFFB42335)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text(
              announcement.content,
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w400,
                color: bodyColor,
              ),
            ),
          ),
          if (announcement.materials.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final material in announcement.materials)
                    GestureDetector(
                      onTap: material.assetId.trim().isEmpty
                          ? null
                          : () => onOpenAttachment(material),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 220),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: onMaroon
                              ? Colors.white.withValues(alpha: 0.18)
                              : const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.attach_file_rounded,
                              size: 14,
                              color: onMaroon
                                  ? Colors.white
                                  : const Color(0xFF4B5563),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                material.fileName.trim().isEmpty
                                    ? 'File'
                                    : material.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: onMaroon
                                      ? Colors.white
                                      : const Color(0xFF4B5563),
                                ),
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
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: GestureDetector(
              onTap: onComments,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 16,
                    color: onMaroon
                        ? Colors.white.withValues(alpha: 0.9)
                        : const Color(0xFF6B7280),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    announcement.commentsCount > 0
                        ? '${announcement.commentsCount} Comments'
                        : 'Add Comment',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: onMaroon
                          ? Colors.white.withValues(alpha: 0.9)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final text = name.trim();
    if (text.isEmpty) return 'S';
    final parts = text.split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return (parts[0][0] + parts[1][0]).toUpperCase();
    }
    return text.substring(0, text.length >= 2 ? 2 : 1).toUpperCase();
  }

  String _metaLine(AnnouncementModel item) {
    final date = item.createdAt == null ? '' : _formatDateTime(item.createdAt!);
    final author = authorName.trim().isEmpty ? 'Staff' : authorName.trim();
    if (date.isEmpty) return author;
    return '$author • $date';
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

  const _CommentsSheet({
    required this.service,
    required this.announcement,
    required this.onCount,
    this.currentUserId,
    this.canManage = false,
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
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
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final visible = _visibleComments;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Comments (${visible.length})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Color(0xFF1A1C1E)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE9E8EB)),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: Color(0xFF7D0418)),
                    )
                  : _error != null
                      ? Center(child: Text(_error!))
                      : visible.isEmpty
                          ? const Center(
                              child: Text(
                                'No comments yet',
                                style: TextStyle(color: Color(0xFF6B7280)),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                return _buildCommentRow(visible[index]);
                              },
                            ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFE9E8EB))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'Add a comment',
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFF7D0418),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCommentRow(AnnouncementComment comment) {
    final editing = _editingId == comment.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFD8E4EB),
            backgroundImage: _photos[comment.userId.trim()] != null
                ? MemoryImage(_photos[comment.userId.trim()]!)
                : null,
            child: _photos[comment.userId.trim()] == null
                ? const Icon(
                    Icons.person_rounded,
                    color: Color(0xFF556066),
                    size: 16,
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
              decoration: const BoxDecoration(
                color: Color(0xFFF4F3F6),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          _nameFor(comment),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                            color: Color(0xFF1A1C1E),
                          ),
                        ),
                      ),
                      Text(
                        _commentTime(comment),
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          color: Color(0xFF838786),
                        ),
                      ),
                      if (_canEdit(comment) || _canDelete(comment))
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: PopupMenuButton<String>(
                            padding: EdgeInsets.zero,
                            splashRadius: 16,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            iconSize: 18,
                            icon: const Icon(
                              Icons.more_vert,
                              size: 18,
                              color: Color(0xFF556066),
                            ),
                            onSelected: (value) {
                              if (value == 'edit') {
                                _startEdit(comment);
                              } else if (value == 'delete') {
                                _deleteComment(comment);
                              }
                            },
                            itemBuilder: (context) => [
                              if (_canEdit(comment))
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                              if (_canDelete(comment))
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    'Delete',
                                    style: TextStyle(color: Color(0xFFB42335)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (editing)
                    Column(
                      children: [
                        TextField(
                          controller: _editController,
                          minLines: 1,
                          maxLines: 4,
                          autofocus: true,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.all(10),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: _cancelEdit,
                              child: const Text('Cancel'),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed:
                                  _sending ? null : () => _saveEdit(comment),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF7D0418),
                                foregroundColor: Colors.white,
                                elevation: 0,
                              ),
                              child: const Text('Save'),
                            ),
                          ],
                        ),
                      ],
                    )
                  else
                    Text(
                      comment.content,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF1A1C1E),
                        height: 1.35,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
