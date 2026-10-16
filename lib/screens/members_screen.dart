
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workspace_model.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
import '../widgets/current_user_avatar.dart';

/// Workspace Members page — wired to:
///   GET    /api/v1/workspaces/{id}/members
///   POST   /api/v1/workspaces/{id}/members     ADMIN  { user_id, role }
///   PUT    /api/v1/workspaces/{id}/members/{userId}   ADMIN  { role }
///   DELETE /api/v1/workspaces/{id}/members/{userId}   ADMIN
///   POST   /api/v1/workspaces/{id}/leave
///
/// Invite types an email; Flutter lists the matching users via
/// WorkspaceService.findUserCandidatesByEmail (POST /api/v1/users/search),
/// the admin confirms which one is meant, then add-member is sent with
/// that user's id. Nothing is added without that confirmation.
/// List payload has no name/email. Names come from GET /api/v1/users/{id}.
class MembersScreen extends StatefulWidget {
  final WorkspaceModel workspace;

  const MembersScreen({
    super.key,
    required this.workspace,
  });

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  late final WorkspaceService _service;
  final List<WorkspaceMember> _members = [];
  final Map<String, Uint8List> _photos = {};

  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _currentUserId;

  WorkspaceRole get _role => widget.workspace.myRole;

  bool get _isAdmin => _role.isAdmin;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    PrivacySettingsStore.ensureLoaded();
    PrivacySettingsStore.notifier.addListener(_onPrivacyChanged);
    _load();
  }

  void _onPrivacyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    PrivacySettingsStore.notifier.removeListener(_onPrivacyChanged);
    _service.dispose();
    super.dispose();
  }

  Future<List<WorkspaceMember>> _enrich(List<WorkspaceMember> members) async {
    final me = _currentUserId ?? await _service.getCurrentUserId();
    _currentUserId = me;

    return Future.wait(members.map((member) async {
      var name = member.name.trim();
      var email = member.email.trim();
      if (name.isEmpty || email.isEmpty) {
        final info = await _service.getUserPublicInfo(member.userId);
        name = name.isEmpty ? (info.name ?? '') : name;
        email = email.isEmpty ? (info.email ?? '') : email;
      }
      return member.copyWith(
        name: name,
        email: email,
        isYou: me != null && me == member.userId,
      );
    }));
  }

  Future<void> _loadPhotos(List<WorkspaceMember> members) async {
    final ids = members
        .map((m) => m.userId.trim())
        .where((id) => id.isNotEmpty && !_photos.containsKey(id))
        .toSet();
    if (ids.isEmpty) return;

    await Future.wait(ids.map((id) async {
      try {
        final bytes = await _service.fetchUserAvatarBytes(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        setState(() => _photos[id] = bytes);
      } catch (_) {}
    }));
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    }

    try {
      final page = more ? _page + 1 : 1;
      final result = await _service.listMembers(
        widget.workspace.id,
        page: page,
      );
      final enriched = await _enrich(result.members);

      if (!mounted) return;

      setState(() {
        if (more) {
          _members.addAll(enriched);
        } else {
          _members
            ..clear()
            ..addAll(enriched);
        }
        _page = page;
        _hasMore = result.hasMore;
        _loading = false;
        _loadingMore = false;
      });
      _loadPhotos(enriched);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (!more) _error = e.message;
      });
      if (more) _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (!more) _error = 'Could not load members.';
      });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onInvite() async {
    if (!_isAdmin) return;

    final created = await showDialog<WorkspaceMember>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) => AddMemberDialog(
        workspaceId: widget.workspace.id,
        service: _service,
      ),
    );
    if (created == null || !mounted) return;

    try {
      final enriched = (await _enrich([created])).first;
      if (!mounted) return;
      setState(() {
        final index = _members.indexWhere((m) => m.id == enriched.id);
        if (index == -1) {
          _members.add(enriched);
        } else {
          _members[index] = enriched;
        }
      });
      _loadPhotos([enriched]);
      _showMessage('${enriched.displayName} added.');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        final index = _members.indexWhere((m) => m.id == created.id);
        if (index == -1) {
          _members.add(created);
        } else {
          _members[index] = created;
        }
      });
      _showMessage('${created.displayName} added.');
    }
  }

  Future<void> _openCodeDialog() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) => _WorkspaceCodeDialog(code: widget.workspace.code),
    );
  }

  Future<void> _onLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave Workspace'),
        content: Text(
          _isAdmin
              ? 'If you are the last admin you must promote someone else before leaving.'
              : 'You will lose access until you join again with the invite code.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Leave',
              style: TextStyle(
                color: Color(0xFFB42335),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await _service.leaveWorkspace(widget.workspace.id);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _removeMember(WorkspaceMember member) async {
    if (!_isAdmin || member.isYou) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Member'),
        content: Text('Remove ${member.displayName} from this workspace?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Remove',
              style: TextStyle(
                color: Color(0xFFB42335),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await _service.removeMember(
        workspaceId: widget.workspace.id,
        memberId: member.id,
        userId: member.userId,
      );
      if (!mounted) return;
      setState(() {
        _members.removeWhere((m) => m.id == member.id);
      });
      _showMessage('${member.displayName} removed.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _changeRole(WorkspaceMember member, WorkspaceRole role) async {
    if (!_isAdmin || member.isYou || member.role == role) return;

    try {
      final updated = await _service.updateMemberRole(
        workspaceId: widget.workspace.id,
        memberId: member.id,
        userId: member.userId,
        role: role,
      );
      if (!mounted) return;
      setState(() {
        final index = _members.indexWhere(
          (m) => m.id == member.id || m.userId == member.userId,
        );
        if (index != -1) {
          _members[index] = _members[index].copyWith(role: updated.role);
        }
      });
      _showMessage('${member.displayName} is now a ${updated.role.apiValue}.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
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
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/images/logo.jpeg',
                height: 30,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const Text(
              'Workspace Members',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
        actions: [
          const Padding(
            padding: EdgeInsets.only(right: 16),
            child: CurrentUserAvatar(radius: 16),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Color(0xFF7D0418),
              backgroundColor: Color(0x00000000),
            ),
          _headerBlock(),
          const SizedBox(height: 2),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _headerBlock() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Members',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${_members.length} members in ${widget.workspace.title}',
            style: const TextStyle(fontSize: 13, color: Color(0xFF737776)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (_isAdmin) ...[
                _actionButton(
                  label: 'Invite',
                  icon: Icons.person_add_alt_1_rounded,
                  background: const Color(0xFF7D0418),
                  foreground: Colors.white,
                  onTap: _onInvite,
                ),
                const SizedBox(width: 10),
              ],
              _actionButton(
                label: 'Code',
                icon: Icons.key_rounded,
                background: const Color(0xFFE5E7EB),
                foreground: const Color(0xFF1A1C1E),
                onTap: _openCodeDialog,
              ),
              const Spacer(),
              _actionButton(
                label: 'Leave',
                icon: Icons.logout_rounded,
                background: const Color(0xFFE5E7EB),
                foreground: const Color(0xFF1A1C1E),
                onTap: _onLeave,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required String label,
    required IconData icon,
    required Color background,
    required Color foreground,
    required VoidCallback onTap,
  }) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: foreground),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _members.isEmpty) {
      return const SizedBox.shrink();
    }

    if (_error != null && _members.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF737776)),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_members.isEmpty) {
      return const Center(
        child: Text(
          'No members yet',
          style: TextStyle(color: Color(0xFF737776)),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        for (final member in _members)
          _MemberCard(
            member: member,
            photo: _photos[member.userId.trim()],
            isAdmin: _isAdmin,
            onRemove: () => _removeMember(member),
            onChangeRole: (role) => _changeRole(member, role),
          ),
        const SizedBox(height: 18),
        if (_hasMore) _loadMoreButton(),
      ],
    );
  }

  Widget _loadMoreButton() {
    return Center(
      child: OutlinedButton(
        onPressed: _loadingMore ? null : () => _load(more: true),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF7D0418),
          side: const BorderSide(color: Color(0xFFC9CDD1)),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        child: Text(_loadingMore ? 'Loading…' : 'Load More'),
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  final WorkspaceMember member;
  final Uint8List? photo;
  final bool isAdmin;
  final VoidCallback onRemove;
  final void Function(WorkspaceRole) onChangeRole;

  const _MemberCard({
    required this.member,
    required this.photo,
    required this.isAdmin,
    required this.onRemove,
    required this.onChangeRole,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _photoCircle(),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                    ),
                    if (member.isYou) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'You',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                // Only render email for the "You" row.  The backend
                // GET /api/v1/users/{id} returns email unconditionally and
                // Flutter cannot check another user's email_visibility setting
                // (privacy-settings is a self-only endpoint).
                if (member.isYou &&
                    member.email.trim().isNotEmpty &&
                    !PrivacySettingsStore.isEmailNobody) ...[
                  const SizedBox(height: 2),
                  Text(
                    member.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF737776),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _roleBadge(member.role),
          const SizedBox(width: 4),
          _menu(),
        ],
      ),
    );
  }

  Widget _photoCircle() {
    return CircleAvatar(
      radius: 22,
      backgroundColor: const Color(0xFFE3E2E5),
      backgroundImage: photo != null ? MemoryImage(photo!) : null,
      child: photo == null
          ? const Icon(
              Icons.person_rounded,
              color: Color(0xFF7D0418),
              size: 22,
            )
          : null,
    );
  }

  Widget _roleBadge(WorkspaceRole role) {
    final (bg, fg) = switch (role) {
      WorkspaceRole.admin => (const Color(0xFF7D0418), Colors.white),
      WorkspaceRole.moderator => (
          const Color(0xFFD8E4EB),
          const Color(0xFF556066)
        ),
      WorkspaceRole.member => (const Color(0xFF4B545D), Colors.white),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        role.apiValue,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _menu() {
    if (!isAdmin || member.isYou) {
      return const SizedBox.shrink();
    }

    return PopupMenuButton<String>(
      tooltip: 'More',
      padding: EdgeInsets.zero,
      offset: const Offset(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.white,
      onSelected: (value) {
        switch (value) {
          case 'admin':
            onChangeRole(WorkspaceRole.admin);
          case 'moderator':
            onChangeRole(WorkspaceRole.moderator);
          case 'member':
            onChangeRole(WorkspaceRole.member);
          case 'remove':
            onRemove();
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'admin',
          child: Text('Make Admin'),
        ),
        const PopupMenuItem(
          value: 'moderator',
          child: Text('Make Moderator'),
        ),
        const PopupMenuItem(
          value: 'member',
          child: Text('Make Member'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'remove',
          child: Text(
            'Remove',
            style: TextStyle(color: Color(0xFFB42335)),
          ),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.more_vert, size: 20, color: Color(0xFF1A1C1E)),
      ),
    );
  }
}

class AddMemberDialog extends StatefulWidget {
  final String workspaceId;
  final WorkspaceService service;

  const AddMemberDialog({
    super.key,
    required this.workspaceId,
    required this.service,
  });

  @override
  State<AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<AddMemberDialog> {
  final _controller = TextEditingController();
  WorkspaceRole _role = WorkspaceRole.member;
  bool _isLoading = false;
  String? _errorMessage;

  static final RegExp _emailRegExp = RegExp(
    r'^[a-zA-Z0-9.!#$%&’*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isLoading) return;

    final email = _controller.text.trim();
    if (email.isEmpty) {
      setState(() => _errorMessage = 'Email address is required.');
      return;
    }

    if (!_emailRegExp.hasMatch(email)) {
      setState(() => _errorMessage = 'Please enter a valid email address.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // The search is fuzzy, so every match is shown for confirmation.
      final candidates =
          await widget.service.findUserCandidatesByEmail(email);

      if (candidates.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'No user found with that email address.';
        });
        return;
      }

      if (!mounted) return;
      final picked = await showDialog<UserSearchCandidate>(
        context: context,
        builder: (context) => MemberCandidatePicker(
          email: email,
          candidates: candidates,
        ),
      );

      if (picked == null) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        return;
      }

      final member = await widget.service.addMember(
        workspaceId: widget.workspaceId,
        userId: picked.id,
        role: _role,
      );

      if (!mounted) return;
      Navigator.pop(context, member);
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
        _errorMessage = 'Could not add member. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFFFAF9FC),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: Text(
                'Add Member',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1C1E),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              keyboardType: TextInputType.emailAddress,
              enabled: !_isLoading,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorMessage != null) {
                  setState(() => _errorMessage = null);
                }
              },
              decoration: InputDecoration(
                hintText: 'Email',
                filled: true,
                fillColor: const Color(0xFFF4F3F6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<WorkspaceRole>(
              initialValue: _role,
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFFF4F3F6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              items: WorkspaceRole.values
                  .map(
                    (role) => DropdownMenuItem(
                      value: role,
                      child: Text(role.apiValue),
                    ),
                  )
                  .toList(),
              onChanged: _isLoading
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _role = value);
                    },
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: const TextStyle(
                  color: Color(0xFFB42335),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7D0418),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor:
                            const Color(0xFF7D0418).withValues(alpha: 0.6),
                        disabledForegroundColor: Colors.white70,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Text(
                              'Add',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed:
                          _isLoading ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1A1C1E),
                        side: const BorderSide(color: Color(0xFFC9CDD1)),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceCodeDialog extends StatelessWidget {
  final String code;

  const _WorkspaceCodeDialog({required this.code});

  String get _displayCode {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return '—';
    return trimmed.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: Text(
                'Workspace Code',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1C1E),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF4F3F6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _displayCode,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF7D0418),
                  letterSpacing: 1,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () async {
                        final raw =
                            code.trim().isEmpty ? _displayCode : code.trim();
                        await Clipboard.setData(ClipboardData(text: raw));
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(content: Text('Code copied')),
                          );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7D0418),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text(
                        'Copy Code',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1A1C1E),
                        side: const BorderSide(color: Color(0xFFC9CDD1)),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Close'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the admin confirm which user an email search actually meant. The
/// search is fuzzy, so nothing is added until a candidate is explicitly
/// selected and confirmed; a single match is preselected but still needs
/// the confirmation tap.
class MemberCandidatePicker extends StatefulWidget {
  final String email;
  final List<UserSearchCandidate> candidates;

  const MemberCandidatePicker({
    super.key,
    required this.email,
    required this.candidates,
  });

  @override
  State<MemberCandidatePicker> createState() => _MemberCandidatePickerState();
}

class _MemberCandidatePickerState extends State<MemberCandidatePicker> {
  late UserSearchCandidate? _selected =
      widget.candidates.length == 1 ? widget.candidates.first : null;

  @override
  Widget build(BuildContext context) {
    final multiple = widget.candidates.length > 1;

    return AlertDialog(
      backgroundColor: const Color(0xFFFAF9FC),
      title: const Text('Confirm member'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              multiple
                  ? '${widget.candidates.length} users match '
                      '"${widget.email}". Select the person to add:'
                  : 'Is this the person you want to add for '
                      '"${widget.email}"?',
              style: const TextStyle(fontSize: 13, color: Color(0xFF44474E)),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final candidate in widget.candidates)
                    ListTile(
                      key: ValueKey('candidate-${candidate.id}'),
                      contentPadding: EdgeInsets.zero,
                      selected: identical(candidate, _selected),
                      selectedColor: const Color(0xFF7D0418),
                      leading: Icon(
                        identical(candidate, _selected)
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(candidate.title),
                      subtitle: candidate.subtitle.isEmpty
                          ? null
                          : Text(candidate.subtitle),
                      onTap: () => setState(() => _selected = candidate),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF7D0418),
          ),
          onPressed: _selected == null
              ? null
              : () => Navigator.pop(context, _selected),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
