import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workspace_model.dart';
import '../navigation/direct_chat_navigation.dart';
import '../services/chat_service.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
import '../utils/bounded_concurrency.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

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

  /// For tests; the screen makes its own otherwise.
  final WorkspaceService? service;

  /// Shown as a section inside the workspace screen: no page chrome, and
  /// no "Leave" button (Leave lives in the workspace's More menu).
  final bool embedded;

  const MembersScreen({
    super.key,
    required this.workspace,
    this.service,
    this.embedded = false,
  });

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final CoalescedUpdate _photoRefresh = CoalescedUpdate();
  late final WorkspaceService _service;
  final List<WorkspaceMember> _members = [];
  final Map<String, Uint8List> _photos = {};

  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _currentUserId;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  WorkspaceRole get _role => widget.workspace.myRole;

  bool get _isAdmin => _role.isAdmin;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
    PrivacySettingsStore.ensureLoaded();
    PrivacySettingsStore.notifier.addListener(_onPrivacyChanged);
    _load();
  }

  void _onPrivacyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _search.dispose();
    PrivacySettingsStore.notifier.removeListener(_onPrivacyChanged);
    _photoRefresh.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<List<WorkspaceMember>> _enrich(List<WorkspaceMember> members) async {
    final me = _currentUserId ?? await _service.getCurrentUserId();
    _currentUserId = me;

    // At most a few profile requests at once, not one per member at once.
    return mapWithConcurrency(members, (WorkspaceMember member) async {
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
    });
  }

  Future<void> _loadPhotos(List<WorkspaceMember> members) async {
    final ids = members
        .map((m) => m.userId.trim())
        .where((id) => id.isNotEmpty && !_photos.containsKey(id))
        .toSet();
    if (ids.isEmpty) return;

    await mapWithConcurrency(ids, (String id) async {
      try {
        final bytes = await _service.fetchUserAvatarBytes(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        _photos[id] = bytes;
        // Photos arriving together cause one rebuild, not one each.
        _photoRefresh.schedule(() {
          if (mounted) setState(() {});
        });
      } catch (_) {}
    });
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
    showNexusSnack(context, message);
  }

  Future<void> _onInvite() async {
    if (!_isAdmin) return;

    final created = await showDialog<WorkspaceMember>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) =>
          AddMemberDialog(workspaceId: widget.workspace.id, service: _service),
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

  /// The only admin can't leave (the server refuses, and the workspace
  /// would have nobody to run it). With every member loaded the screen can
  /// tell, so it explains what to do instead of offering Leave.
  bool get _isLastAdmin =>
      _isAdmin && !_hasMore && !_members.any((m) => !m.isYou && m.role.isAdmin);

  Future<void> _onLeave() async {
    final l10n = context.l10n;
    if (_isLastAdmin) {
      final others = _members.where((m) => !m.isYou).length;
      await showNexusConfirmDialog(
        context,
        title: l10n.promoteAdminFirstTitle,
        message: others > 0
            ? l10n.promoteAdminFirst
            : l10n.onlyMemberCannotLeave,
        confirmLabel: l10n.ok,
        icon: Icons.admin_panel_settings_outlined,
      );
      return;
    }
    final ok = await showNexusConfirmDialog(
      context,
      title: l10n.leaveWorkspace,
      message: _isAdmin ? l10n.leaveWorkspaceAdmin : l10n.leaveWorkspaceMember,
      confirmLabel: l10n.leave,
      icon: Icons.logout_rounded,
      danger: true,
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

    final ok = await showNexusConfirmDialog(
      context,
      title: context.l10n.removeMember2,
      message: context.l10n.removeFromWorkspace(member.displayName),
      confirmLabel: context.l10n.remove,
      icon: Icons.person_remove_outlined,
      danger: true,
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
    if (widget.embedded) return _buildEmbedded(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(
            builder: (context) {
              final p = NexusScope.of(context);
              return RefreshIndicator(
                color: p.primary,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                  children: [
                    RiseIn(
                      offsetY: 8,
                      child: NexusTopRow(
                        title: context.l10n.workspaceMembers,
                        onBack: () => Navigator.pop(context),
                        trailing: const [CurrentUserAvatar(radius: 20)],
                      ),
                    ),
                    const SizedBox(height: 22),
                    RiseIn(
                      delay: const Duration(milliseconds: 60),
                      child: NexusDisplayHeader(
                        title: context.l10n.members,
                        subtitle:
                            '${context.l10n.membersTotal(_members.length)} · '
                            '${widget.workspace.title}',
                      ),
                    ),
                    const SizedBox(height: 16),
                    RiseIn(
                      delay: const Duration(milliseconds: 120),
                      child: Row(
                        children: [
                          if (_isAdmin) ...[
                            Expanded(
                              child: NexusButton(
                                label: context.l10n.invite,
                                leadingIcon: Icons.person_add_alt_1_rounded,
                                onPressed: _onInvite,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: NexusGlassButton(
                              label: context.l10n.inviteCode,
                              icon: Icons.qr_code_2_rounded,
                              onPressed: _openCodeDialog,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_members.length > 6) ...[
                      _searchField(),
                      const SizedBox(height: 16),
                    ],
                    ..._body(p),
                    const SizedBox(height: 12),
                    NexusButton(
                      label: context.l10n.leaveWorkspace,
                      leadingIcon: Icons.logout_rounded,
                      tone: NexusButtonTone.soft,
                      onPressed: _onLeave,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Section mode: invite actions, search, then instructors and students.
  Widget _buildEmbedded(BuildContext context) {
    final p = NexusScope.of(context);
    return RefreshIndicator(
      color: p.primary,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _loading && _members.isEmpty
                      ? ''
                      : context.l10n.membersTotal(_members.length),
                  style: NexusText.small(p),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('members-invite-code'),
                onPressed: _openCodeDialog,
                style: TextButton.styleFrom(
                  foregroundColor: p.ink2,
                  minimumSize: const Size(48, 44),
                ),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: Text(context.l10n.inviteCode),
              ),
              if (_isAdmin) ...[
                const SizedBox(width: 6),
                NexusButton(
                  key: const ValueKey('members-invite'),
                  label: context.l10n.invite,
                  leadingIcon: Icons.person_add_alt_1_rounded,
                  compact: true,
                  onPressed: _onInvite,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (_members.length > 6) ...[
            _searchField(),
            const SizedBox(height: 16),
          ],
          ..._body(p),
        ],
      ),
    );
  }

  Widget _searchField() {
    return NexusTextField(
      controller: _search,
      icon: Icons.search_rounded,
      hintText: context.l10n.searchMembers,
      textInputAction: TextInputAction.search,
      onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
    );
  }

  Widget _memberRow(WorkspaceMember m, int i) {
    return Padding(
      key: ValueKey('member-${m.id}'),
      padding: const EdgeInsets.only(bottom: NexusSpace.listGap),
      child: _MemberCard(
        member: m,
        photo: _photos[m.userId.trim()],
        isAdmin: _isAdmin,
        onRemove: () => _removeMember(m),
        onChangeRole: (role) => _changeRole(m, role),
        onTap: () => _openMemberOptions(m),
      ),
    );
  }

  List<Widget> _body(NexusPalette p) {
    if (_loading && _members.isEmpty) {
      return const [
        SizedBox(height: 8),
        NexusListSkeleton(count: 6, rowHeight: 64),
      ];
    }

    if (_error != null && _members.isEmpty) {
      return [
        NexusErrorCard(
          title: context.l10n.couldNotLoadMembers,
          message: _error!,
          onRetry: _load,
        ),
      ];
    }

    if (_members.isEmpty) {
      return [
        NexusEmptyCard(
          icon: Icons.group_outlined,
          tone: NexusTone.blue,
          title: context.l10n.noMembersYet,
          text: context.l10n.shareTheWorkspaceCodeSoClassmates,
        ),
      ];
    }

    // Grouped by what people are to the class (W3): instructors first,
    // then students; "You" first within your group.
    final visible = _query.isEmpty
        ? _members
        : _members
              .where(
                (m) =>
                    m.displayName.toLowerCase().contains(_query) ||
                    (m.isYou && m.email.toLowerCase().contains(_query)),
              )
              .toList();
    int byYou(WorkspaceMember a, WorkspaceMember b) =>
        a.isYou == b.isYou ? 0 : (a.isYou ? -1 : 1);
    final staff = visible.where((m) => m.role.isStaff).toList()..sort(byYou);
    final students = visible.where((m) => !m.role.isStaff).toList()
      ..sort(byYou);

    if (visible.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            context.l10n.noMembersMatch(_search.text.trim()),
            textAlign: TextAlign.center,
            style: NexusText.body(p),
          ),
        ),
      ];
    }

    return [
      if (staff.isNotEmpty) ...[
        NexusSectionHeader(
          title: '${context.l10n.instructorsSection} (${staff.length})',
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < staff.length; i++) _memberRow(staff[i], i),
        const SizedBox(height: 16),
      ],
      NexusSectionHeader(
        title: '${context.l10n.studentsSection} (${students.length})',
      ),
      const SizedBox(height: 8),
      if (students.isEmpty && _query.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(context.l10n.noStudentsYet, style: NexusText.body(p)),
        ),
      for (var i = 0; i < students.length; i++) _memberRow(students[i], i),
      if (_hasMore) _loadMoreButton(),
    ];
  }

  /// Tap on a member: "Message [name]" opens your direct chat with them,
  /// or starts one (never a duplicate), then goes there.
  Future<void> _openMemberOptions(WorkspaceMember member) async {
    if (member.isYou || member.userId.trim().isEmpty) return;
    final name = member.displayName.trim().isNotEmpty
        ? member.displayName.trim()
        : context.l10n.member;
    var hasChat = false;
    try {
      hasChat =
          ChatService.findDirectConversationWith(
            await ChatService.shared.getCachedConversations(),
            member.userId,
          ) !=
          null;
    } catch (_) {}
    if (!mounted) return;
    final choice = await showNexusActionSheet<String>(
      context,
      title: name,
      actions: [
        NexusSheetAction(
          value: 'message',
          icon: Icons.chat_bubble_outline_rounded,
          label: context.l10n.messagePerson(name),
          caption: hasChat
              ? context.l10n.openYourChat
              : context.l10n.startPrivateChat,
          tone: NexusTone.maroon,
        ),
      ],
    );
    if (choice != 'message' || !mounted) return;
    await openDirectChat(context, userId: member.userId, name: name);
  }

  Widget _loadMoreButton() {
    return NexusGlassButton(
      label: context.l10n.loadMore,
      loading: _loadingMore,
      onPressed: _loadingMore ? null : () => _load(more: true),
    );
  }
}

class _MemberCard extends StatelessWidget {
  final WorkspaceMember member;
  final Uint8List? photo;
  final bool isAdmin;
  final VoidCallback onRemove;
  final void Function(WorkspaceRole) onChangeRole;

  /// Tap on someone else's card: message them (open / start a direct chat).
  final VoidCallback? onTap;

  const _MemberCard({
    required this.member,
    required this.photo,
    required this.isAdmin,
    required this.onRemove,
    required this.onChangeRole,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final showEmail =
        member.isYou &&
        member.email.trim().isNotEmpty &&
        !PrivacySettingsStore.isEmailNobody;
    return GlassSurface(
      padding: EdgeInsets.zero,
      shadow: false,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('member-card-${member.userId}'),
          onTap: member.isYou ? null : onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 12),
            child: Row(
              children: [
                NexusPersonAvatar(
                  initials: nexusInitials(member.displayName),
                  tone: member.isYou
                      ? NexusTone.maroon
                      : nexusToneFor(member.userId),
                  image: photo != null
                      ? Image.memory(photo!, fit: BoxFit.cover)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: ContentText(
                              member.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.strong(p),
                            ),
                          ),
                          if (member.isYou) ...[
                            const SizedBox(width: 6),
                            NexusToneChip(
                              label: context.l10n.you,
                              tone: NexusTone.neutral,
                              small: true,
                            ),
                          ],
                        ],
                      ),
                      // Only render email for the "You" row. The backend
                      // GET /api/v1/users/{id} returns email unconditionally and
                      // Flutter cannot check another user's email_visibility
                      // setting (privacy-settings is a self-only endpoint).
                      if (showEmail)
                        Text(
                          member.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Students are grouped under "Students"; a "Member" chip on each
                // row repeated the heading. Staff keep Admin / Moderator.
                if (member.role.isStaff) _roleBadge(member.role),
                if (!member.isYou && !(isAdmin && !member.isYou))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 18,
                      color: p.ink3,
                    ),
                  ),
                if (isAdmin && !member.isYou)
                  _menu()
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _roleBadge(WorkspaceRole role) {
    final tone = switch (role) {
      WorkspaceRole.admin => NexusTone.solid,
      WorkspaceRole.moderator => NexusTone.pink,
      WorkspaceRole.member => NexusTone.neutral,
    };
    final label = switch (role) {
      WorkspaceRole.admin => currentL10n().admin,
      WorkspaceRole.moderator => currentL10n().moderator,
      WorkspaceRole.member => currentL10n().member,
    };
    return NexusToneChip(label: label, tone: tone);
  }

  Widget _menu() {
    return NexusMenuButton<String>(
      tooltip: currentL10n().memberActions,
      items: [
        NexusMenuItem(
          value: 'admin',
          icon: Icons.shield_outlined,
          label: currentL10n().makeAdmin,
        ),
        NexusMenuItem(
          value: 'moderator',
          icon: Icons.verified_user_outlined,
          label: currentL10n().makeModerator,
        ),
        NexusMenuItem(
          value: 'member',
          icon: Icons.person_outline_rounded,
          label: currentL10n().makeMember,
        ),
        NexusMenuItem(
          value: 'remove',
          icon: Icons.person_remove_outlined,
          label: currentL10n().remove,
          danger: true,
        ),
      ],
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
    );
  }
}

/// Glass dialog shell used by the members dialogs (same look as sheets).
class _GlassDialog extends StatelessWidget {
  const _GlassDialog({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NexusThemeScope(
      builder: (context, p) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: GlassSurface(
            radius: 30,
            blurSigma: 26,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            tint: p.isDark
                ? const Color(0xEB1C1018)
                : Colors.white.withValues(alpha: .86),
            child: SingleChildScrollView(child: child),
          ),
        ),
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
      final candidates = await widget.service.findUserCandidatesByEmail(email);

      if (candidates.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = context.l10n.noUserWithEmail;
        });
        return;
      }

      if (!mounted) return;
      final picked = await showDialog<UserSearchCandidate>(
        context: context,
        builder: (context) =>
            MemberCandidatePicker(email: email, candidates: candidates),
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
    return _GlassDialog(
      child: Builder(
        builder: (context) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NexusSheetHeader(
                title: context.l10n.addMember,
                onClose: _isLoading ? null : () => Navigator.pop(context),
              ),
              const SizedBox(height: 18),
              NexusField(
                label: context.l10n.email,
                error: _errorMessage,
                child: NexusInput(
                  controller: _controller,
                  hintText: context.l10n.nameUniversityEdu,
                  icon: Icons.mail_outline_rounded,
                  enabled: !_isLoading,
                  error: _errorMessage != null,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) {
                    if (_errorMessage != null) {
                      setState(() => _errorMessage = null);
                    }
                  },
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(height: 16),
              NexusField(
                label: context.l10n.role,
                child: NexusSegmentedTabs(
                  labels: [
                    context.l10n.member,
                    context.l10n.moderator,
                    context.l10n.admin,
                  ],
                  selected: switch (_role) {
                    WorkspaceRole.member => 0,
                    WorkspaceRole.moderator => 1,
                    WorkspaceRole.admin => 2,
                  },
                  onChanged: (i) {
                    if (_isLoading) return;
                    setState(() {
                      _role = const [
                        WorkspaceRole.member,
                        WorkspaceRole.moderator,
                        WorkspaceRole.admin,
                      ][i];
                    });
                  },
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.cancel,
                      tone: NexusButtonTone.soft,
                      onPressed: _isLoading
                          ? null
                          : () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.add,
                      leadingIcon: Icons.person_add_alt_1_rounded,
                      loading: _isLoading,
                      onPressed: _isLoading ? null : _submit,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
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
    final chars = _displayCode.split('');
    return _GlassDialog(
      child: Builder(
        builder: (context) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NexusSheetHeader(
                title: context.l10n.workspaceCode,
                onClose: () => Navigator.pop(context),
              ),
              const SizedBox(height: 16),
              NexusHeroCard(
                child: Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .2),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.vpn_key_outlined,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < chars.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            RiseIn(
                              delay: Duration(milliseconds: 50 * (i + 1)),
                              offsetY: 8,
                              child: Container(
                                width: 32,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .16),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: .3),
                                  ),
                                ),
                                child: Text(
                                  chars[i],
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      context.l10n.shareThisCodeSoClassmatesCan,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: nexusOnHero,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.close,
                      tone: NexusButtonTone.soft,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.copyCode,
                      leadingIcon: Icons.copy_rounded,
                      onPressed: () async {
                        final raw = code.trim().isEmpty
                            ? _displayCode
                            : code.trim();
                        await Clipboard.setData(ClipboardData(text: raw));
                        if (!context.mounted) return;
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        Navigator.pop(context);
                        messenger
                          ?..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              behavior: SnackBarBehavior.floating,
                              content: Text(context.l10n.codeCopied),
                            ),
                          );
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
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
  late UserSearchCandidate? _selected = widget.candidates.length == 1
      ? widget.candidates.first
      : null;

  @override
  Widget build(BuildContext context) {
    final multiple = widget.candidates.length > 1;

    return _GlassDialog(
      child: Builder(
        builder: (context) {
          final p = NexusScope.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NexusSheetHeader(
                title: context.l10n.confirmMember,
                onClose: () => Navigator.pop(context),
              ),
              const SizedBox(height: 8),
              Text(
                multiple
                    ? '${widget.candidates.length} users match '
                          '“${widget.email}”. Select the person to add:'
                    : context.l10n.confirmAddMemberBody(widget.email),
                style: NexusText.small(p),
              ),
              const SizedBox(height: 12),
              for (final candidate in widget.candidates) ...[
                NexusPickRow(
                  key: ValueKey('candidate-${candidate.id}'),
                  selected: identical(candidate, _selected),
                  title: candidate.title,
                  caption: candidate.subtitle,
                  leading: NexusPersonAvatar(
                    initials: nexusInitials(candidate.title),
                    tone: nexusToneFor(candidate.id),
                  ),
                  onTap: () => setState(() => _selected = candidate),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.cancel,
                      tone: NexusButtonTone.soft,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusButton(
                      label: context.l10n.add,
                      leadingIcon: Icons.check_rounded,
                      onPressed: _selected == null
                          ? null
                          : () => Navigator.pop(context, _selected),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
