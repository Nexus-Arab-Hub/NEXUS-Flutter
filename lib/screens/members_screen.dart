import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

/// Workspace Members page.
///
/// Role-aware (per the Workspace Service documentation):
///   - ADMIN: can add members (Invite), change roles, and remove members.
///   - MODERATOR / MEMBER: can view the member list, share the invite code,
///     and leave. They have NO member-management controls and see no
///     three-dot menu.
///   - Everyone can see the workspace code (Code) and Leave.
///
/// This is Flutter-only (no backend): members come from a local mock list.
/// @note There is no `WorkspaceMember` model in workspace_model.dart and the
/// API's members response carries no name/email/avatar, so a small private
/// representation is defined here purely for local/mock display.
class MembersScreen extends StatefulWidget {
  /// The workspace this member page belongs to (title + invite code + role).
  final WorkspaceModel workspace;

  const MembersScreen({
    super.key,
    required this.workspace,
  });

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  late final List<_Member> _members;

  bool _hasMore = true;

  // Role helpers (reused from the existing model extension).
  WorkspaceRole get _role => widget.workspace.myRole;

  bool get _isAdmin => _role.isAdmin;

  bool get _isStaff => _role.isStaff;

  @override
  void initState() {
    super.initState();
    _members = _mockMembers();
  }

  // ---------------------------------------------------------------------------
  // Mock data (Flutter-only, no backend)
  // ---------------------------------------------------------------------------

  List<_Member> _mockMembers() {
    return [
      // You / current user (avatar.jpg) — Manal Mahmoud.
      _Member(
        id: 'u-1',
        name: 'Manal Mahmoud',
        email: 'manal.mahmoud@nexus.edu',
        role: WorkspaceRole.admin,
        isYou: true,
        avatarAsset: 'assets/images/avatar.jpg',
      ),
      // sandy.jpeg — Sandy Feras
      const _Member(
        id: 'u-2',
        name: 'Sandy Feras',
        email: 'sandy.feras@nexus.edu',
        role: WorkspaceRole.moderator,
        avatarAsset: 'assets/images/sandy.jpeg',
      ),
      // shahd.jpeg — Shahd Ibrahim
      const _Member(
        id: 'u-3',
        name: 'Shahd Ibrahim',
        email: 'shahd.ibrahim@nexus.edu',
        role: WorkspaceRole.member,
        avatarAsset: 'assets/images/shahd.jpeg',
      ),
      const _Member(
        id: 'u-4',
        name: 'James Chen',
        email: 'j.chen@nexus.edu',
        role: WorkspaceRole.member,
      ),
      // monay.jpeg — Monay Gad
      const _Member(
        id: 'u-5',
        name: 'Monay Gad',
        email: 'monay.gad@nexus.edu',
        role: WorkspaceRole.member,
        avatarAsset: 'assets/images/monay.jpeg',
      ),
      const _Member(
        id: 'u-6',
        name: 'Omar Hassan',
        email: 'omar.h@nexus.edu',
        role: WorkspaceRole.moderator,
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Add member — ADMIN only per documentation (2.1).
  void _onInvite() {
    if (!_isAdmin) return;
    _showMessage('Invite member — share the workspace code.');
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
        content: const Text(
          'You will lose access until you join again with the invite code.',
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
    if (ok == true && mounted) {
      _showMessage('You left the workspace.');
    }
  }

  /// Remove member — ADMIN only per documentation (2.4).
  void _removeMember(_Member member) {
    if (!_isAdmin) return;
    setState(() {
      _members.removeWhere((m) => m.id == member.id);
    });
    _showMessage('${member.name} removed.');
  }

  /// Change role — ADMIN only per documentation (2.3).
  void _changeRole(_Member member, WorkspaceRole role) {
    if (!_isAdmin) return;
    setState(() {
      final index = _members.indexWhere((m) => m.id == member.id);
      if (index != -1) {
        _members[index] = member.copyWith(role: role);
      }
    });
    _showMessage('${member.name} is now a ${role.apiValue}.');
  }

  void _loadMore() {
    setState(() {
      _hasMore = false;
    });
    _showMessage('You\'ve reached the end — no more members.');
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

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
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ClipOval(
              child: InkWell(
                onTap: () {},
                child: const CircleAvatar(
                  radius: 16,
                  backgroundImage: AssetImage('assets/images/avatar.jpg'),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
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
            style: const TextStyle(fontSize: 13, color: Color(0xFF838786)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              // Invite (add member) is ADMIN only (2.1).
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
              // Code is available to everyone.
              _actionButton(
                label: 'Code',
                icon: Icons.key_rounded,
                background: const Color(0xFFEEEDEF),
                foreground: const Color(0xFF1A1C1E),
                onTap: _openCodeDialog,
              ),
              const Spacer(),
              // Leave is available to everyone (2.5).
              _actionButton(
                label: 'Leave',
                icon: Icons.logout_rounded,
                background: const Color(0xFFE9E8EB),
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
    if (_members.isEmpty) {
      return const Center(
        child: Text('No members yet', style: TextStyle(color: Color(0xFF838786))),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        for (final member in _members)
          _MemberCard(
            member: member,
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
        onPressed: _loadMore,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF7D0418),
          side: const BorderSide(color: Color(0xFFC9CDD1)),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        child: const Text('Load More'),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private local member representation (mock, no backend model exists)
// ---------------------------------------------------------------------------

class _Member {
  final String id;
  final String name;
  final String email;
  final WorkspaceRole role;
  final bool isYou;

  /// Optional local avatar asset. When null, an initials circle is shown.
  final String? avatarAsset;

  const _Member({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.isYou = false,
    this.avatarAsset,
  });

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  _Member copyWith({WorkspaceRole? role}) {
    return _Member(
      id: id,
      name: name,
      email: email,
      role: role ?? this.role,
      isYou: isYou,
      avatarAsset: avatarAsset,
    );
  }
}

// ---------------------------------------------------------------------------
// Member card
// ---------------------------------------------------------------------------

class _MemberCard extends StatelessWidget {
  final _Member member;

  /// Whether the viewer is ADMIN — governs the role-change/remove menu.
  final bool isAdmin;

  final VoidCallback onRemove;
  final void Function(WorkspaceRole) onChangeRole;

  const _MemberCard({
    required this.member,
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
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _avatar(),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.name,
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
                          color: const Color(0xFFE9E8EB),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'You',
                          style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  member.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF838786)),
                ),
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

  Widget _avatar() {
    final asset = member.avatarAsset;
    final size = 44.0;

    if (asset != null && asset.isNotEmpty) {
      return ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: Image.asset(
            asset,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _initialsCircle(size),
          ),
        ),
      );
    }

    return _initialsCircle(size);
  }

  Widget _initialsCircle(double size) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE3E2E5),
        shape: BoxShape.circle,
      ),
      child: Text(
        member.initials,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: Color(0xFF55575C),
        ),
      ),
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

  /// Only ADMIN can change roles / remove members (2.3, 2.4). For everyone
  /// else the three-dot menu is entirely hidden (no actions available).
  Widget _menu() {
    if (!isAdmin) {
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

// ---------------------------------------------------------------------------
// Workspace Code dialog
// ---------------------------------------------------------------------------

class _WorkspaceCodeDialog extends StatelessWidget {
  final String code;

  const _WorkspaceCodeDialog({required this.code});

  String get _displayCode {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return 'NX-872K9';
    // Pretty format 8-char code as XXXX-XXXX.
    if (trimmed.length == 8) {
      return '${trimmed.substring(0, 4)}-${trimmed.substring(4)}';
    }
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
                      onPressed: () {
                        // Mock copy — no Clipboard dependency needed.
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