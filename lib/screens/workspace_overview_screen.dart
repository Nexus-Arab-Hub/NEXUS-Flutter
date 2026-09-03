import 'dart:io';

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/edit_workspace_sheet.dart';
import 'announcements_screen.dart';
import 'members_screen.dart';
import 'profile_screen.dart';
import 'tasks_screen.dart';

/// Result popped back to the workspace list.
class WorkspaceOverviewResult {
  final WorkspaceModel workspace;
  final bool deleted;
  final bool left;

  const WorkspaceOverviewResult({
    required this.workspace,
    this.deleted = false,
    this.left = false,
  });
}

/// One overview page for every role. Buttons change; the layout does not.
///
///   ADMIN      — created the workspace
///   MODERATOR  — admin promoted them
///   MEMBER     — joined with the 8-character code
///
/// Role comes from GET /workspaces/{id}/role (no more preview needed —
/// the long-press role preview stays as a dev aid).
class WorkspaceOverviewScreen extends StatefulWidget {
  final WorkspaceModel workspace;

  const WorkspaceOverviewScreen({
    super.key,
    required this.workspace,
  });

  @override
  State<WorkspaceOverviewScreen> createState() =>
      _WorkspaceOverviewScreenState();
}

class _WorkspaceOverviewScreenState extends State<WorkspaceOverviewScreen> {
  late WorkspaceModel _workspace;
  late final WorkspaceService _service;
  _ExploreItem? _selectedExplore;
  bool _isRefreshing = true;
  int _staffCount = 0;

  @override
  void initState() {
    super.initState();
    _workspace = widget.workspace;
    _service = WorkspaceService();
    _loadFromApi();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadFromApi() async {
    try {
      final detailed = await _service.getWorkspace(_workspace.id);
      final role = await _service.getMyRole(_workspace.id);
      List<WorkspaceTask> tasks = const [];
      try {
        tasks = await _service.listTasks(_workspace.id);
      } catch (_) {
        // Tasks are optional for the overview header.
      }

      // MEMBER: the tasks list endpoint may omit each task's submission
      // state (my_submission), so hydrate every delivered task with
      // GET /tasks/{id}/submissions/me — this is what makes the
      // "TO DO" / "COMPLETED" counters reflect the REAL submission state.
      if (role == WorkspaceRole.member && tasks.isNotEmpty) {
        tasks = await _hydrateSubmissionStates(tasks);
      }

      var memberTotal = detailed.studentsCount;
      var staffCount = 0;
      try {
        final listed = await _service.listMembers(_workspace.id, pageSize: 100);
        memberTotal = listed.members.length;
        staffCount = listed.members.where((m) => m.role.isStaff).length;
      } catch (_) {
        // Count is optional if members fail to load.
      }

      if (!mounted) return;

      setState(() {
        _staffCount = staffCount;
        _workspace = detailed.copyWith(
          myRole: role,
          tasks: tasks,
          studentsCount: memberTotal,
        );
        _isRefreshing = false;
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _isRefreshing = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isRefreshing = false);
    }
  }

  /// Parallel, best-effort hydration of each task's submission state.
  /// Only delivered tasks are queried (drafts are staff-only anyway) and
  /// tasks that already carry a submission status are skipped.
  Future<List<WorkspaceTask>> _hydrateSubmissionStates(
    List<WorkspaceTask> tasks,
  ) async {
    final results = await Future.wait(tasks.map((task) async {
      if (task.id.isEmpty || !task.isDelivered) return task;
      if (task.submissionStatus.trim().isNotEmpty || task.submitted) {
        return task; // list already told us — skip the extra call
      }
      try {
        final mine = await _service.getMySubmission(task.id);
        if (!mounted || mine == null) return task;
        return task.copyWith(
          submitted: mine.isSubmitted || mine.isGraded || mine.isReturned,
          submissionStatus: mine.status,
        );
      } catch (_) {
        return task; // best effort — the counter just stays at "to do"
      }
    }));
    return results;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  WorkspaceRole get _role => _workspace.myRole;

  bool get _isAdmin => _role.isAdmin;

  bool get _isStaff => _role.isStaff;

  /// Prefer GET /workspaces/{id}/tasks (`tasks`). Fall back to local JSON
  /// `assignments` / `quizzes` until the API is wired.
  List<WorkspaceTask> get _tasks => _workspace.tasks;

  int get _leftStatCount {
    if (_tasks.isNotEmpty) {
      return _tasks.where((task) => !task.isDone).length;
    }

    final openAssignments =
        _workspace.assignments.where((a) => !a.submitted).length;
    final openQuizzes =
        _workspace.quizzes.where((q) => !q.completed).length;
    return openAssignments + openQuizzes;
  }

  int get _rightStatCount {
    if (_tasks.isNotEmpty) {
      return _tasks.where((task) => task.isDone).length;
    }

    final doneAssignments =
        _workspace.assignments.where((a) => a.submitted).length;
    final doneQuizzes =
        _workspace.quizzes.where((q) => q.completed).length;
    return doneAssignments + doneQuizzes;
  }

  int get _instructorCount => _staffCount;

  void _popWith({bool deleted = false, bool left = false}) {
    Navigator.pop(
      context,
      WorkspaceOverviewResult(
        workspace: _workspace,
        deleted: deleted,
        left: left,
      ),
    );
  }

  Future<void> _openEdit() async {
    if (!_isAdmin) return;

    final result = await showDialog<EditWorkspaceResult>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) => EditWorkspaceSheet(workspace: _workspace),
    );

    if (result == null || !mounted) return;

    try {
      await _service.updateWorkspace(
        id: _workspace.id,
        name: result.name,
        description: result.description,
      );

      if (!mounted) return;

      setState(() {
        _workspace = _workspace.copyWith(
          title: result.name,
          description: result.description,
        );
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _confirmArchive() async {
    final archived = _workspace.status == TaskStatus.archived;
    final ok = await _confirm(
      title: archived ? 'Restore Workspace' : 'Archive Workspace',
      body: archived
          ? 'Restore this workspace so members can see it again?'
          : 'Archived workspaces are hidden from the Active list. You can restore them later.',
      confirmLabel: archived ? 'Restore' : 'Archive',
    );
    if (ok != true || !mounted) return;

    try {
      if (archived) {
        await _service.restoreWorkspace(_workspace.id);
      } else {
        await _service.archiveWorkspace(_workspace.id);
      }

      if (!mounted) return;

      setState(() {
        _workspace = _workspace.copyWith(
          status: archived ? TaskStatus.active : TaskStatus.archived,
        );
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _confirmDelete() async {
    final ok = await _confirm(
      title: 'Delete Workspace',
      body:
          'This permanently deletes the workspace, members, tasks, and announcements. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;

    try {
      await _service.deleteWorkspace(_workspace.id);
      if (!mounted) return;
      _popWith(deleted: true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await _confirm(
      title: 'Leave Workspace',
      body: _isAdmin
          ? 'If you are the last admin you must promote someone else before leaving.'
          : 'You will lose access until you join again with the invite code.',
      confirmLabel: 'Leave',
      destructive: true,
    );
    if (ok != true || !mounted) return;

    try {
      await _service.leaveWorkspace(_workspace.id);
      if (!mounted) return;
      _popWith(left: true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String confirmLabel,
    bool destructive = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              confirmLabel,
              style: TextStyle(
                color: destructive
                    ? const Color(0xFFB42335)
                    : const Color(0xFF7D0418),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _cycleRolePreview() {
    const order = [
      WorkspaceRole.admin,
      WorkspaceRole.moderator,
      WorkspaceRole.member,
    ];
    final next = order[(order.indexOf(_role) + 1) % order.length];
    setState(() {
      _workspace = _workspace.copyWith(myRole: next);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Previewing as ${next.apiValue}')),
      );
  }

  Future<void> _onExploreTap(_ExploreItem item) async {
    setState(() {
      _selectedExplore = item;
    });

    switch (item) {
      case _ExploreItem.tasks:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => TasksScreen(workspace: _workspace),
          ),
        );
        // Coming back from Tasks — re-fetch so the TO DO / COMPLETED
        // counters (and staff DRAFT/DELIVERED counters) reflect the
        // submission / delivery state that just changed in there.
        if (mounted) _loadFromApi();
      case _ExploreItem.announcements:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => AnnouncementsScreen(
              workspaceId: _workspace.id,
              role: _role,
            ),
          ),
        );
      case _ExploreItem.members:
        final left = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (context) => MembersScreen(workspace: _workspace),
          ),
        );
        if (left == true && mounted) {
          _popWith(left: true);
        } else if (mounted) {
          _loadFromApi();
        }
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
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () => _popWith(),
        ),
        title: GestureDetector(
          onLongPress: _cycleRolePreview,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Workspace Overview',
                style: TextStyle(
                  color: Color(0xFF1A1C1E),
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ClipOval(
              child: InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ProfileScreen(),
                    ),
                  );
                },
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
          if (_isRefreshing)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Color(0xFF7D0418),
              backgroundColor: Color(0x00000000),
            ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _buildHero(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildAdminRow(),
                      const SizedBox(height: 16),
                      _buildStats(),
                      const SizedBox(height: 22),
                      const Text(
                        'Explore',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _exploreTile(
                        item: _ExploreItem.tasks,
                        icon: Icons.assignment_outlined,
                        title: 'Tasks & Assignments',
                        subtitle: _role.isStaff
                            ? 'Manage deadlines and deliverables'
                            : 'View deadlines and submit work',
                      ),
                      _exploreTile(
                        item: _ExploreItem.announcements,
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'Announcements',
                        subtitle: _role.isStaff
                            ? 'Post updates for members'
                            : 'Recent updates from instructors',
                      ),
                      _exploreTile(
                        item: _ExploreItem.members,
                        icon: Icons.groups_outlined,
                        title: 'Members',
                        subtitle: _membersSubtitle(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _membersSubtitle() {
    final instructors = _instructorCount;
    final students = (_workspace.studentsCount - instructors).clamp(0, 9999);
    if (_isAdmin) {
      return '$students Students, $instructors Instructors · manage roles';
    }
    return '$students Students, $instructors Instructors';
  }

  Widget _buildHero() {
    return SizedBox(
      height: 196,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _coverImage(),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x66000000),
                  Color(0x99000000),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  _workspace.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                ),
                if (_workspace.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _workspace.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverImage() {
    final url = _workspace.imageUrl.trim();
    const fallback = ColoredBox(color: Color(0xFF4A4A4A));

    if (url.isEmpty) return fallback;

    // API cover_image_id is a UUID, not a file path / URL.
    final looksLikeUuid = RegExp(
      r'^[0-9a-fA-F-]{32,36}$',
    ).hasMatch(url);
    if (looksLikeUuid) return fallback;

    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.file(
      File(url),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _buildAdminRow() {
    return Row(
      children: [
        if (_isAdmin) ...[
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _openEdit,
                icon: const Icon(Icons.edit, size: 18),
                label: const Text(
                  'Edit',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFB42335),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ] else
          const Spacer(),
        _overflowButton(),
      ],
    );
  }

  Widget _overflowButton() {
    return Material(
      color: const Color(0xFFE5E7EB),
      borderRadius: BorderRadius.circular(14),
      child: PopupMenuButton<_OverviewMenu>(
        tooltip: 'More',
        padding: EdgeInsets.zero,
        offset: const Offset(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: Colors.white,
        onSelected: (value) {
          switch (value) {
            case _OverviewMenu.archive:
              _confirmArchive();
            case _OverviewMenu.delete:
              _confirmDelete();
            case _OverviewMenu.leave:
              _confirmLeave();
          }
        },
        itemBuilder: (context) {
          final items = <PopupMenuEntry<_OverviewMenu>>[];

          if (_isAdmin) {
            final archived = _workspace.status == TaskStatus.archived;
            items.add(
              PopupMenuItem(
                value: _OverviewMenu.archive,
                child: Row(
                  children: [
                    Icon(
                      archived
                          ? Icons.unarchive_outlined
                          : Icons.archive_outlined,
                      size: 20,
                      color: const Color(0xFF1A1C1E),
                    ),
                    const SizedBox(width: 12),
                    Text(archived ? 'Restore' : 'Archive'),
                  ],
                ),
              ),
            );
            items.add(
              const PopupMenuItem(
                value: _OverviewMenu.delete,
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
            );
          }

          items.add(
            const PopupMenuItem(
              value: _OverviewMenu.leave,
              child: Row(
                children: [
                  Icon(Icons.logout_rounded, size: 20, color: Color(0xFF1A1C1E)),
                  SizedBox(width: 12),
                  Text('Leave Workspace'),
                ],
              ),
            ),
          );

          return items;
        },
        child: const SizedBox(
          width: 48,
          height: 48,
          child: Icon(Icons.more_vert, color: Color(0xFF1A1C1E)),
        ),
      ),
    );
  }

  Widget _buildStats() {
    if (_isStaff) {
      final draftCount = _tasks.where((task) => !task.isDelivered).length;
      final deliveredCount = _tasks.where((task) => task.isDelivered).length;

      return Row(
        children: [
          Expanded(
            child: _statCard(
              icon: Icons.drafts_outlined,
              badge: draftCount > 0 ? 'Not published' : 'None',
              value: '$draftCount',
              label: 'DRAFT',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _statCard(
              icon: Icons.send_outlined,
              badge: deliveredCount > 0 ? 'Published' : 'None',
              value: '$deliveredCount',
              label: 'DELIVERED',
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: _statCard(
            icon: Icons.pending_actions_outlined,
            badge: _leftStatCount > 0 ? 'Open' : 'Clear',
            value: '$_leftStatCount',
            label: 'TO DO',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            icon: Icons.check_circle_outline,
            badge: _rightStatCount > 0 ? 'Done' : '',
            value: '$_rightStatCount',
            label: 'COMPLETED',
          ),
        ),
      ],
    );
  }

  Widget _statCard({
    required IconData icon,
    required String badge,
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: Color(0xFFE9EAEC),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: const Color(0xFF7D0418)),
              ),
              const Spacer(),
              if (badge.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }

  Widget _exploreTile({
    required _ExploreItem item,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _selectedExplore == item;
    final accent = item.accent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? accent.withValues(alpha: 0.12)
            : const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: () => _onExploreTap(item),
          borderRadius: BorderRadius.circular(18),
          splashColor: accent.withValues(alpha: 0.18),
          highlightColor: accent.withValues(alpha: 0.10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? accent : Colors.transparent,
                width: 1.4,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withValues(alpha: 0.22)
                        : item.iconColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: item.iconColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: selected ? accent : const Color(0xFF1A1C1E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: selected
                              ? accent.withValues(alpha: 0.8)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: selected ? accent : const Color(0xFF9CA3AF),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _OverviewMenu { archive, delete, leave }

enum _ExploreItem { tasks, announcements, members }

extension on _ExploreItem {
  String get title {
    switch (this) {
      case _ExploreItem.tasks:
        return 'Tasks';
      case _ExploreItem.announcements:
        return 'Announcements';
      case _ExploreItem.members:
        return 'Members';
    }
  }

  Color get accent {
    switch (this) {
      case _ExploreItem.tasks:
        return const Color(0xFF7D0418);
      case _ExploreItem.announcements:
        return const Color(0xFF2F6F8F);
      case _ExploreItem.members:
        return const Color(0xFF777A7A);
    }
  }

  Color get iconColor {
    switch (this) {
      case _ExploreItem.tasks:
        return const Color(0xFF7D0418);
      case _ExploreItem.announcements:
        return const Color(0xFF2F6F8F);
      case _ExploreItem.members:
        return const Color(0xFF777A7A);
    }
  }
}
