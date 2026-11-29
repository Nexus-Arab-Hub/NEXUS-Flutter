import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/edit_workspace_sheet.dart';
import '../widgets/workspace_cover_image.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'announcements_screen.dart';
import 'members_screen.dart';
import 'tasks_screen.dart';
import '../services/app_data_events.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../core/theme/app_typography.dart';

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
/// Role comes from GET /workspaces/{id}/role — every user sees the page for
/// their own role (admin / moderator / member); there is no role switcher.
class WorkspaceOverviewScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final EditWorkspaceResult? initialEdit;

  const WorkspaceOverviewScreen({
    super.key,
    required this.workspace,
    this.initialEdit,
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
  bool _savingEdit = false;
  int _editRevision = 0;
  EditWorkspaceResult? _pendingEdit;
  String? _uploadedCoverId;
  String? _currentUserId;


  /// Only the owner may delete (backend checks owner_id, not the role).
  bool get _isOwner => _workspace.isOwnedBy(_currentUserId);

  /// Something this app changed (a task, an announcement, a member, the
  /// workspace) since the overview last loaded. Coming back from Tasks or
  /// Members reloads only then; it used to reload four requests every time.
  bool _changedSinceLoad = false;
  StreamSubscription<AppDataChange>? _changes;

  @override
  void initState() {
    super.initState();
    _workspace = widget.workspace;
    _service = WorkspaceService();
    _changes = AppDataEvents.changes.listen((_) => _changedSinceLoad = true);
    _loadCurrentUserId();
    _loadFromApi();
    final initialEdit = widget.initialEdit;
    if (initialEdit != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_submitEdit(initialEdit));
      });
    }
  }

  Future<void> _loadCurrentUserId() async {
    final id = await _service.getCurrentUserId();
    if (!mounted) return;
    setState(() => _currentUserId = id);
  }

  @override
  void dispose() {
    _changes?.cancel();
    _service.dispose();
    super.dispose();
  }

  void _reloadIfChanged() {
    if (!mounted || !_changedSinceLoad) return;
    _loadFromApi();
  }

  Future<void> _loadFromApi() async {
    _changedSinceLoad = false;
    final editRevision = _editRevision;
    try {
      final detailed = await _service.getWorkspace(_workspace.id);
      final role = await _service.getMyRole(_workspace.id);
      List<WorkspaceTask> tasks = const [];
      try {
        tasks = await _service.listAllTasks(_workspace.id);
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
        // The page always follows the role the backend gives this user.
        final editedSinceLoad = editRevision != _editRevision;
        _workspace = detailed.copyWith(
          title: editedSinceLoad ? _workspace.title : null,
          description: editedSinceLoad ? _workspace.description : null,
          imageUrl: editedSinceLoad ? _workspace.imageUrl : null,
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

  /// Published tasks whose deadline hasn't passed (TaskStage.published).
  int get _openPublishedCount => _tasks
      .where((t) => taskStage(t, manager: true) == TaskStage.published)
      .length;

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
    if (!_isAdmin || _savingEdit) return;

    final result = await showModalBottomSheet<EditWorkspaceResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (context) => EditWorkspaceSheet(workspace: _workspace),
    );

    if (result == null || !mounted) return;
    await _submitEdit(result);
  }

  Future<void> _submitEdit(EditWorkspaceResult result) async {
    if (_savingEdit) return;
    if (!identical(_pendingEdit, result)) {
      _pendingEdit = result;
      _uploadedCoverId = null;
    }
    setState(() => _savingEdit = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    try {
      final cover = result.coverFile;
      if (cover != null && _uploadedCoverId == null) {
        final mime = cover.mimeType ?? WorkspaceService.mimeFor(cover.name, null);
        if (!mime.startsWith('image/') ||
            !WorkspaceService.allowedWorkspaceMimeTypes.contains(mime)) {
          throw WorkspaceServiceException('Choose a JPEG, PNG, GIF or WebP image.');
        }
        if (await cover.length() > 50 * 1024 * 1024) {
          throw WorkspaceServiceException('Cover images must be 50MB or smaller.');
        }
        final uploaded = await _service.uploadWorkspaceAsset(
          workspaceId: _workspace.id,
          fileName: cover.name,
          mimeType: mime,
          bytes: await cover.readAsBytes(),
        );
        _uploadedCoverId = uploaded.assetId;
      }

      await _service.updateWorkspace(
        id: _workspace.id,
        name: result.name,
        description: result.description,
        coverImageId: _uploadedCoverId,
      );
      if (!mounted) return;
      setState(() {
        _editRevision++;
        _workspace = _workspace.copyWith(
          title: result.name,
          description: result.description,
          imageUrl: _uploadedCoverId,
        );
        _pendingEdit = null;
        _uploadedCoverId = null;
      });
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(error is WorkspaceServiceException
            ? error.message
            : context.l10n.couldNotSaveTheWorkspaceChanges),
        action: SnackBarAction(
          label: context.l10n.retry,
          onPressed: () {
            if (mounted && identical(_pendingEdit, result)) {
              unawaited(_submitEdit(result));
            }
          },
        ),
      ));
    } finally {
      if (mounted) setState(() => _savingEdit = false);
    }
  }

  Future<void> _confirmArchive() async {
    final archived = _workspace.status == TaskStatus.archived;
    final ok = await _confirm(
      title: archived ? context.l10n.restoreWorkspace : context.l10n.archiveWorkspace,
      body: archived
          ? context.l10n.restoreThisWorkspaceSoMembersCan
          : context.l10n.archivedWorkspacesAreHiddenFromThe,
      confirmLabel: archived ? context.l10n.restore : context.l10n.archive,
      icon: archived ? Icons.unarchive_outlined : Icons.archive_outlined,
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
    if (!_isOwner) return;
    final ok = await _confirm(
      title: context.l10n.deleteWorkspace,
      body:
          context.l10n.thisPermanentlyDeletesTheWorkspaceMembers,
      confirmLabel: context.l10n.delete,
      destructive: true,
      icon: Icons.delete_outline_rounded,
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
      title: context.l10n.leaveWorkspace2,
      body: _isAdmin
          ? context.l10n.ifYouAreTheLastAdmin
          : context.l10n.leaveWorkspaceMember,
      confirmLabel: context.l10n.leave,
      destructive: true,
      icon: Icons.logout_rounded,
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
    IconData icon = Icons.warning_amber_rounded,
  }) {
    return showNexusConfirmDialog(
      context,
      title: title,
      message: body,
      confirmLabel: confirmLabel,
      icon: icon,
      danger: destructive,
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
          nexusPushRoute((context) => TasksScreen(workspace: _workspace)),
        );
        // Coming back from Tasks: re-fetch when something changed in there
        // (a submission, a publish, a new task), so the counters follow.
        _reloadIfChanged();
      case _ExploreItem.announcements:
        await Navigator.push(
          context,
          nexusPushRoute((context) => AnnouncementsScreen(
                workspaceId: _workspace.id,
                role: _role,
                workspaceTitle: _workspace.title,
              )),
        );
      case _ExploreItem.members:
        final left = await Navigator.push<bool>(
          context,
          nexusPushRoute((context) => MembersScreen(workspace: _workspace)),
        );
        if (left == true && mounted) {
          _popWith(left: true);
        } else {
          _reloadIfChanged();
        }
    }
  }

  // ==================== ACTIONS SHEET ====================

  Future<void> _openActions() async {
    final archived = _workspace.status == TaskStatus.archived;
    final action = await showModalBottomSheet<_OverviewMenu>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (sheetContext) => NexusSheetFrame(
        child: Builder(builder: (context) {
          final p = NexusScope.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _workspace.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.asSerif(TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.44,
                            color: p.ink,
                          )),
                        ),
                        const SizedBox(height: 2),
                        Text(context.l10n.workspaceActions, style: NexusText.small(p)),
                      ],
                    ),
                  ),
                  NexusCloseButton(
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_isAdmin) ...[
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.edit,
                  icon: Icons.edit_outlined,
                  accent: const Color(0xFF5B8DEF),
                  title: context.l10n.editWorkspace,
                  subtitle: context.l10n.nameDescriptionAndCover,
                ),
                const SizedBox(height: 8),
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.archive,
                  icon: archived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  accent: const Color(0xFFF2A93B),
                  title: archived ? context.l10n.restoreWorkspace2 : context.l10n.archiveWorkspace2,
                  subtitle: archived
                      ? context.l10n.showItInTheActiveList
                      : context.l10n.hiddenFromActiveRestoreItAny,
                ),
                const SizedBox(height: 8),
              ],
              _actionRow(
                sheetContext,
                value: _OverviewMenu.leave,
                icon: Icons.logout_rounded,
                accent: const Color(0xFF5B8DEF),
                title: context.l10n.leaveWorkspace,
                subtitle: context.l10n.rejoinLaterWithTheInviteCode,
              ),
              if (_isOwner && _isAdmin) ...[
                const SizedBox(height: 8),
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.delete,
                  icon: Icons.delete_outline_rounded,
                  accent: const Color(0xFFB3261E),
                  title: context.l10n.deleteWorkspace2,
                  subtitle: context.l10n.removesMembersTasksAndAnnouncements,
                  danger: true,
                ),
              ],
            ],
          );
        }),
      ),
    );

    if (!mounted || action == null) return;
    switch (action) {
      case _OverviewMenu.edit:
        await _openEdit();
      case _OverviewMenu.archive:
        await _confirmArchive();
      case _OverviewMenu.delete:
        await _confirmDelete();
      case _OverviewMenu.leave:
        await _confirmLeave();
    }
  }

  Widget _actionRow(
    BuildContext sheetContext, {
    required _OverviewMenu value,
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    bool danger = false,
  }) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final tile = nexusChipColors(accent, p);
      return PressScale(
        pressedScale: .97,
        child: Container(
          decoration: BoxDecoration(
            color: danger
                ? p.dangerSoft
                : (p.isDark
                    ? Colors.white.withValues(alpha: .07)
                    : Colors.white.withValues(alpha: .72)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: danger ? p.danger.withValues(alpha: .25) : p.glassBorder,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => Navigator.pop(sheetContext, value),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    NexusIconTile(
                      icon: icon,
                      background: tile.bg,
                      foreground: tile.fg,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: NexusText.strong(p).copyWith(
                              color: danger ? p.danger : p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(subtitle, style: NexusText.cap(p)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    return PopScope<WorkspaceOverviewResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _popWith();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: NexusBackdrop(
          child: SafeArea(
            bottom: false,
            child: Builder(builder: (context) {
              final p = NexusScope.of(context);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                    child: RiseIn(child: _buildTopBar(p)),
                  ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 300),
                    opacity: _isRefreshing || _savingEdit ? 1 : 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          color: p.primary,
                          backgroundColor: p.soft,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
                      children: [
                        RiseIn(
                          delay: const Duration(milliseconds: 60),
                          child: _buildHero(p),
                        ),
                        if (_pendingEdit != null && !_savingEdit)
                          TextButton.icon(
                            onPressed: () => _submitEdit(_pendingEdit!),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(context.l10n.retrySavingWorkspaceChanges),
                          ),
                        const SizedBox(height: 16),
                        RiseIn(
                          delay: const Duration(milliseconds: 120),
                          child: _buildStats(p),
                        ),
                        const SizedBox(height: 22),
                        RiseIn(
                          delay: const Duration(milliseconds: 170),
                          child: NexusSectionHeader(title: context.l10n.explore),
                        ),
                        const SizedBox(height: 10),
                        RiseIn(
                          delay: const Duration(milliseconds: 210),
                          child: _exploreTile(
                            p,
                            item: _ExploreItem.tasks,
                            icon: Icons.assignment_turned_in_outlined,
                            title: context.l10n.tasksAndAssignments,
                            subtitle: _role.isStaff
                                ? context.l10n.manageDeadlines
                                : context.l10n.viewDeadlinesSubmit,
                            // Same vocabulary as the task cards: staff see
                            // published tasks still open, members what is
                            // left to hand in.
                            pill: _isStaff
                                ? (_openPublishedCount > 0
                                    ? context.l10n.openTasksCount(_openPublishedCount)
                                    : null)
                                : (_leftStatCount > 0
                                    ? context.l10n.toDoCount(_leftStatCount)
                                    : null),
                          ),
                        ),
                        RiseIn(
                          delay: const Duration(milliseconds: 260),
                          child: _exploreTile(
                            p,
                            item: _ExploreItem.announcements,
                            icon: Icons.volume_up_outlined,
                            title: context.l10n.announcements,
                            subtitle: _role.isStaff
                                ? context.l10n.postUpdates
                                : context.l10n.recentUpdates,
                          ),
                        ),
                        RiseIn(
                          delay: const Duration(milliseconds: 310),
                          child: _exploreTile(
                            p,
                            item: _ExploreItem.members,
                            icon: Icons.group_outlined,
                            title: context.l10n.members,
                            subtitle: _membersSubtitle(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(NexusPalette p) {
    return Row(
      children: [
        NexusBackButton(onPressed: () => _popWith()),
        const SizedBox(width: 12),
        Expanded(
          child: Text(context.l10n.workspaceOverview, style: NexusText.title(p)),
        ),
        GlassIconButton(
          icon: Icon(_isStaff ? Icons.more_vert_rounded : Icons.logout_rounded),
          tooltip: _isStaff
              ? context.l10n.moreActions
              : context.l10n.leaveWorkspace,
          onPressed: _openActions,
        ),
      ],
    );
  }

  String _membersSubtitle() {
    final instructors = _instructorCount;
    final students = (_workspace.studentsCount - instructors).clamp(0, 9999);
    if (_isAdmin) {
      return '${context.l10n.studentsCount(students)} · '
          '${context.l10n.instructorsCount(instructors)} · '
          '${context.l10n.manageRoles}';
    }
    return '${context.l10n.studentsCount(students)} · '
        '${context.l10n.instructorsCount(instructors)}';
  }

  // ==================== HERO ====================

  Widget _buildHero(NexusPalette p) {
    // Repaint once this classroom's saved colour is known.
    return ValueListenableBuilder<int>(
      valueListenable: ClassroomColors.version,
      builder: (context, _, _) => _buildHeroContent(p),
    );
  }

  Widget _buildHeroContent(NexusPalette p) {
    final classTheme = classroomThemeFor(_workspace);
    final accent = classTheme.main;
    final instructors = _instructorCount;
    final students = (_workspace.studentsCount - instructors).clamp(0, 9999);
    final badge = _workspace.badge.text.trim();
    final subline = [
      _workspace.department.trim(),
      _workspace.instructor.name.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    final code = _workspace.code.trim();

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          color: classTheme.deep,
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: .3),
              blurRadius: 40,
              offset: const Offset(0, 20),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ClassroomArt(
                theme: classTheme,
                // No big subject icon: the workspace is identified by the
                // same initials tile as in the lists (below).
                showIcon: false,
                shineDelay: const Duration(milliseconds: 500),
              ),
            ),
            if (_workspace.imageUrl.trim().isNotEmpty)
              Positioned.fill(
                child: Opacity(
                  opacity: .35,
                  child: WorkspaceCoverImage(
                    workspace: _workspace,
                    fallback: const SizedBox.shrink(),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // The workspace's tile from the lists ("TE"), not a
                      // separate subject icon (it was a shield here).
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .6),
                            width: 1.5,
                          ),
                        ),
                        child: ClassroomTile(
                          workspace: _workspace,
                          size: 52,
                          radius: 18,
                        ),
                      ),
                      const Spacer(),
                      if (badge.isNotEmpty)
                        _heroChip(label: badge),
                      if (_workspace.status == TaskStatus.archived) ...[
                        const SizedBox(width: 6),
                        _heroChip(label: context.l10n.archived),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _workspace.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.asSerif(TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.56,
                      height: 1.15,
                      color: Colors.white,
                    )),
                  ),
                  if (subline.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      subline,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFE8EEF8),
                      ),
                    ),
                  ],
                  if (_workspace.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      _workspace.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: Colors.white.withValues(alpha: .8),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: .22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .5),
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(Icons.groups_rounded,
                            size: 17, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${context.l10n.studentsCount(students)} · '
                          '${context.l10n.instructorsCount(instructors)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (_isStaff && code.isNotEmpty)
                        PressScale(
                          pressedScale: .93,
                          child: GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: code));
                              _showMessage(context.l10n.joinCodeCopied);
                            },
                            child: Container(
                              height: 30,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .85),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.key_rounded,
                                      size: 14, color: Color(0xFF374151)),
                                  const SizedBox(width: 5),
                                  Text(
                                    code,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: .6,
                                      color: Color(0xFF1B1D22),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroChip({required String label}) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  // ==================== STATS ====================

  Widget _buildStats(NexusPalette p) {
    final List<(IconData, Color, int, String)> stats;
    if (_isStaff) {
      final draftCount = _tasks.where((task) => !task.isDelivered).length;
      final publishedCount = _tasks.where((task) => task.isDelivered).length;
      stats = [
        (Icons.edit_note_rounded, const Color(0xFFF2A93B), draftCount,
            context.l10n.statDraft.toUpperCase()),
        (Icons.check_circle_outline_rounded, const Color(0xFF2F9E6B),
            publishedCount, context.l10n.statPublished.toUpperCase()),
      ];
    } else {
      stats = [
        (Icons.pending_actions_outlined, const Color(0xFFF2A93B),
            _leftStatCount, context.l10n.statToDo.toUpperCase()),
        (Icons.check_circle_outline_rounded, const Color(0xFF2F9E6B),
            _rightStatCount, context.l10n.statCompleted.toUpperCase()),
      ];
    }

    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: GlassSurface(
              radius: 22,
              padding: const EdgeInsets.all(14),
              sheen: true,
              sheenDelay: Duration(milliseconds: 1400 + i * 900),
              interactive: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NexusIconTile(
                    icon: stats[i].$1,
                    background: stats[i].$2,
                    foreground: Colors.white,
                    size: 34,
                    radius: 11,
                    iconSize: 17,
                  ),
                  const SizedBox(height: 10),
                  CountUpText(
                    value: stats[i].$3,
                    style: AppTypography.asSerif(TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: p.ink,
                    )),
                  ),
                  Text(stats[i].$4, style: NexusText.over(p)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ==================== EXPLORE ====================

  Widget _exploreTile(
    NexusPalette p, {
    required _ExploreItem item,
    required IconData icon,
    required String title,
    required String subtitle,
    String? pill,
  }) {
    final selected = _selectedExplore == item;
    final accent = item.accent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressScale(
        pressedScale: .97,
        child: GlassSurface(
          radius: 22,
          padding: EdgeInsets.zero,
          interactive: true,
          borderColor: selected ? accent.withValues(alpha: .6) : null,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => _onExploreTap(item),
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    NexusIconTile(
                      icon: icon,
                      background: accent,
                      foreground: Colors.white,
                      size: 48,
                      radius: 16,
                      iconSize: 22,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(subtitle, style: NexusText.cap(p)),
                        ],
                      ),
                    ),
                    if (pill != null) ...[
                      const SizedBox(width: 8),
                      NexusChip(label: pill, accent: const Color(0xFFE0466A)),
                    ],
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right_rounded, color: p.ink3, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _OverviewMenu { edit, archive, delete, leave }

enum _ExploreItem { tasks, announcements, members }

extension on _ExploreItem {
  Color get accent {
    switch (this) {
      case _ExploreItem.tasks:
        return const Color(0xFF7A1426);
      case _ExploreItem.announcements:
        return const Color(0xFFFF7A59);
      case _ExploreItem.members:
        return const Color(0xFF5B8DEF);
    }
  }
}
