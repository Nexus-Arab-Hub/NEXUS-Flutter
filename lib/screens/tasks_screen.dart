import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../navigation/task_navigation.dart';
import '../services/workspace_service.dart';
import '../services/offline_api_cache.dart';
import '../utils/bounded_concurrency.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/edit_task_sheet.dart';
import '../widgets/new_task_sheet.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'member_edit_submission_screen.dart';
import 'submission_management_screen.dart';
import 'task_details_screen.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../utils/date_formatting.dart';
import '../utils/text_direction.dart';

/// Filter tabs for the Tasks page. Each is mutually exclusive (a single
/// active chip at a time), local UI state only — no API request.
enum _TasksTab { all, todo, delivered }

/// Workspace Tasks page.
///
/// Role-aware (per the Workspace Service documentation):
///   - ADMIN / MODERATOR (staff): see ALL tasks incl. drafts; can create,
///     deliver, edit, and delete tasks.
///   - MEMBER: only sees PUBLISHED/delivered tasks (drafts are hidden);
///     has no create/deliver/delete controls, BUT once the member has
///     submitted a delivered task they can edit their own SUBMISSION
///     (resubmit) via the member submission flow — never via the staff
///     `PUT /tasks/{id}` endpoint.
///
/// API:
///   GET    /api/v1/workspaces/{id}/tasks
///   POST   /api/v1/workspaces/{id}/tasks     create (starts as draft)
///   POST   /api/v1/tasks/{id}                publish / deliver
///   PUT    /api/v1/tasks/{taskId}            update title/description/deadline/points/visibility/materials (staff)
///   DELETE /api/v1/tasks/{id}
///   GET/POST /api/v1/tasks/{id}/comments
///   DELETE /api/v1/task-comments/{id}
///   Member submission edit: GET /api/v1/tasks/{id}/submissions/me,
///                           PUT /api/v1/submissions/{id}  (on TaskDetailsScreen)
class TasksScreen extends StatefulWidget {
  final WorkspaceModel workspace;

  /// Shown as a section inside the workspace screen: no page chrome
  /// (background, back button, page title); the workspace provides it.
  final bool embedded;

  const TasksScreen({
    super.key,
    required this.workspace,
    this.embedded = false,
  });

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const List<_TasksTab> _tabs = [
    _TasksTab.all,
    _TasksTab.todo,
    _TasksTab.delivered,
  ];

  _TasksTab _tab = _TasksTab.all;

  late final WorkspaceService _service;
  List<WorkspaceTask> _tasks = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorMessage;
  bool _hasMore = false;
  int _page = 1;
  String? _currentUserId;

  /// Comment counts shown on each card. Filled after the comments sheet opens.
  final Map<String, int> _commentCounts = {};

  final ScrollController _scrollController = ScrollController();

  WorkspaceRole get _role => widget.workspace.myRole;

  bool get _isStaff => _role.isStaff;

  bool get _isMember => !_isStaff;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    if (widget.embedded) _tasks = List.of(widget.workspace.tasks);
    _load();
    _service.getCurrentUserId().then((id) {
      if (mounted) setState(() => _currentUserId = id);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _hydrationRefresh.dispose();
    _service.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // API
  // ---------------------------------------------------------------------------

  Future<({List<WorkspaceTask> tasks, bool hasMore})> _readPage(int page) async {
    final result = await OfflineApiCache.track(
      () => _service.listTasksPage(widget.workspace.id, page: page),
    );
    final tasks = result.value.tasks;
    return (
      tasks: _isStaff
          ? tasks
          : tasks.where((task) =>
              task.visibleToMember(saved: result.savedAt != null)).toList(),
      hasMore: result.value.hasMore,
    );
  }

  Future<void> _load() async {
    if (mounted && !_isLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final data = await _readPage(1);
      if (!mounted) return;
      final existingDeadlines = <String, DateTime>{
        for (final t in _tasks)
          if (t.deadline != null) t.id: t.deadline!,
      };
      final mergedTasks = data.tasks.map((task) {
        if (task.deadline != null) {
          WorkspaceTask.cacheDeadline(task.id, task.deadline);
          return task;
        }
        final cached = existingDeadlines[task.id] ??
            WorkspaceTask.getCachedDeadline(task.id);
        if (cached != null) {
          return task.copyWith(deadline: cached);
        }
        return task;
      }).toList();

      setState(() {
        _tasks = mergedTasks;
        _hasMore = data.hasMore;
        _page = 1;
        _isLoading = false;
        _errorMessage = null;
        for (final task in mergedTasks) {
          if (task.commentsCount > 0) {
            _commentCounts[task.id] = task.commentsCount;
          }
        }
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _hydrateCommentCounts(mergedTasks);
      _hydrateSubmissionStates(mergedTasks);
      _hydrateDeadlines(mergedTasks);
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
        _errorMessage = 'Could not load tasks.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);

    try {
      final data = await _readPage(_page + 1);
      if (!mounted) return;
      setState(() {
        _page += 1;
        _hasMore = data.hasMore;
        _isLoadingMore = false;
        final existing = _tasks.map((t) => t.id).toSet();
        final newTasks = data.tasks
            .where((t) => !existing.contains(t.id))
            .map((task) {
              if (task.deadline != null) {
                WorkspaceTask.cacheDeadline(task.id, task.deadline);
                return task;
              }
              final cached = WorkspaceTask.getCachedDeadline(task.id);
              if (cached != null) {
                return task.copyWith(deadline: cached);
              }
              return task;
            })
            .toList();
        _tasks = [
          ..._tasks,
          ...newTasks,
        ];
        for (final task in newTasks) {
          if (task.commentsCount > 0) {
            _commentCounts[task.id] = task.commentsCount;
          }
        }
      });
      _hydrateCommentCounts(data.tasks);
      _hydrateSubmissionStates(data.tasks);
      _hydrateDeadlines(data.tasks);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  /// MEMBER-BADGE TRUTH: the tasks list endpoint may omit each task's
  /// submission state, so after every load we ask the submission endpoint
  /// for each delivered task (GET /api/v1/tasks/{id}/submissions/me, in
  /// parallel, best-effort). This keeps the card badges — and the To Do /
  /// Submitted filter — correct without having to open every task.
  Future<void> _hydrateSubmissionStates(List<WorkspaceTask> tasks) async {
    if (_isStaff) return;
    await mapWithConcurrency(tasks, (WorkspaceTask task) async {
      if (task.id.isEmpty || !task.isDelivered) return;
      try {
        final mine = await _service.getMySubmission(task.id);
        if (!mounted || mine == null) return;
        final status = mine.status.trim();
        if (status.isEmpty) return;
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index == -1) return;
        _tasks[index] = _tasks[index].copyWith(
          submitted: mine.isSubmitted || mine.isGraded || mine.isReturned,
          submissionStatus: status,
        );
        _refreshSoon();
      } catch (_) {
        // Best effort — the badge stays as the list reported it.
      }
    });
  }

  /// DEADLINE TRUTH: the tasks list endpoint may omit each task's `deadline`,
  /// so after every load we backfill the deadline for any card that came back
  /// without one (GET /tasks/{id}, best-effort). Both staff and members need
  /// deadlines, and delivered tasks must retain their deadlines.
  Future<void> _hydrateDeadlines(List<WorkspaceTask> tasks) async {
    await mapWithConcurrency(tasks, (WorkspaceTask task) async {
      if (task.id.isEmpty) return;
      if (task.deadline != null) {
        WorkspaceTask.cacheDeadline(task.id, task.deadline);
        return;
      }
      try {
        final fresh = await _service.getTask(task.id);
        if (!mounted || fresh.deadline == null) return;
        WorkspaceTask.cacheDeadline(task.id, fresh.deadline);
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index == -1) return;
        if (_tasks[index].deadline != null) return;
        _tasks[index] = _tasks[index].copyWith(deadline: fresh.deadline);
        _refreshSoon();
      } catch (_) {}
    });
  }

  // ---------------------------------------------------------------------------
  // Filtering (local only) + role visibility
  // ---------------------------------------------------------------------------

  List<WorkspaceTask> get _visibleTasks => _tasksFor(_tab);

  List<WorkspaceTask> _tasksFor(_TasksTab tab) {
    // A regular MEMBER never sees drafts — only published/delivered tasks.
    final source = _isMember
        ? _tasks.where((t) => t.isDelivered).toList()
        : List<WorkspaceTask>.from(_tasks);

    switch (tab) {
      case _TasksTab.all:
        return source;
      case _TasksTab.todo:
        // Staff: drafts (not delivered). Members: NOT submitted yet (To Do).
        if (_isStaff) {
          return source.where((t) => !t.isDelivered).toList();
        }
        return source.where((t) => !t.isDone).toList();
      case _TasksTab.delivered:
        // Staff: everything delivered. Members ("Submit"): only tasks the
        // member has ALREADY submitted (SUBMITTED / GRADED / RETURNED) —
        // a task that is not submitted yet lives in "To Do".
        if (_isStaff) {
          return source.where((t) => t.isDelivered).toList();
        }
        return source.where((t) => t.isDone).toList();
    }
  }

  // ---------------------------------------------------------------------------
  // Actions (role-aware: staff vs member)
  // ---------------------------------------------------------------------------

  Future<void> _openNewTask() async {
    if (!_isStaff) return;

    final result = await showModalBottomSheet<NewTaskResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => NewTaskSheet(workspaceId: widget.workspace.id),
    );

    if (result == null || !mounted) return;

    try {
      final created = await _service.createTask(
        workspaceId: widget.workspace.id,
        title: result.title,
        description: result.description,
        deadline: result.deadline,
        points: result.points,
        visibility: result.visibility,
        materials: result.materials,
      );
      if (!mounted) return;

      if (created.id.isEmpty) {
        await _load();
        _showMessage(currentL10n().taskSavedAsDraft);
        return;
      }

      setState(() {
        _tasks.insert(
          0,
          created.copyWith(
            isDelivered: false,
            title: created.title.isEmpty ? result.title : created.title,
            description: created.description.isEmpty
                ? result.description
                : created.description,
            deadline: created.deadline ?? result.deadline,
            points: created.points == 0 ? result.points : created.points,
            visibility: created.visibility.isEmpty
                ? result.visibility
                : created.visibility,
            materials: created.materials.isEmpty
                ? result.materials
                : created.materials,
          ),
        );
        _tab = _TasksTab.all;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      if (result.publish) {
        await _publish(
          created.id,
          failureMessage: context.l10n.taskSavedButNotPublished,
        );
      } else {
        _showMessage(context.l10n.taskSavedAsDraft);
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.l10n.couldNotCreateTheTask);
    }
  }

  /// Publishes a draft to members and updates its card. [failureMessage]
  /// replaces the server's message when the task itself was saved fine.
  Future<void> _publish(String taskId, {String? failureMessage}) async {
    try {
      final published = await _service.publishTask(taskId);
      if (!mounted) return;
      setState(() {
        final index = _tasks.indexWhere((t) => t.id == taskId);
        if (index != -1) {
          _tasks[index] = _tasks[index].copyWith(
            isDelivered: true,
            deliveredAt: published.deliveredAt ?? DateTime.now(),
            deadline: published.deadline ?? _tasks[index].deadline,
          );
        }
      });
      _showMessage(context.l10n.taskDeliveredToMembers);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(failureMessage ?? e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage(failureMessage ?? context.l10n.couldNotDeliverTheTask);
    }
  }

  Future<void> _handleAction(_TaskCardAction action, WorkspaceTask task) async {
    // ---------------------------------------------------------------------
    // MEMBER action: edit their own submission (resubmit).
    // This is the ONLY action a member may trigger from the card menu, and
    // it goes through the member flow (GET /submissions/me + PUT /submissions/{id})
    // on the task-details screen — NOT the staff PUT /tasks/{id}.
    // ---------------------------------------------------------------------
    if (action == _TaskCardAction.editSubmission) {
      if (_isStaff) return; // staff never get this menu item
      await _editSubmission(task);
      return;
    }

    // ---------------------------------------------------------------------
    // STAFF actions (edit / deliver / delete). Members never reach these.
    // ---------------------------------------------------------------------
    if (!_isStaff) return;

    switch (action) {
      case _TaskCardAction.edit:
        _editTask(task);
        break;
      case _TaskCardAction.deliver:
        await _publish(task.id);
        break;
      case _TaskCardAction.delete:
        final ok = await _showDeleteConfirmDialog(
          context,
          title: context.l10n.deleteTask2,
          body:
              context.l10n.deleteTaskBody,
        );
        if (ok != true || !mounted) return;

        try {
          await _service.deleteTask(task.id);
          if (!mounted) return;
          setState(() {
            _tasks.removeWhere((t) => t.id == task.id);
            _commentCounts.remove(task.id);
          });
          _showMessage(context.l10n.taskDeleted);
        } on WorkspaceServiceException catch (e) {
          if (!mounted) return;
          _showMessage(e.message);
        } catch (_) {
          if (!mounted) return;
          _showMessage(context.l10n.couldNotDeleteTheTask);
        }
        break;
      case _TaskCardAction.viewSubmissions:
        if (!task.isDelivered) return;
        await Navigator.push<void>(
          context,
          nexusPushRoute(
            (context) => SubmissionManagementScreen(
              workspace: widget.workspace,
              task: task,
            ),
          ),
        );
        break;
      case _TaskCardAction.editSubmission:
        // Unreachable for staff (handled above).
        break;
    }
  }

  /// Staff edit of a task (ADMIN / MODERATOR), available both before and
  /// after delivery. Maps to `PUT /api/v1/tasks/{taskId}`. **Staff only.**
  ///
  /// Editing updates only title / description / deadline / points / visibility
  /// / materials. It NEVER changes the delivery status: an undelivered task
  /// stays undelivered and a delivered task stays delivered.
  Future<void> _editTask(WorkspaceTask task) async {
    if (!_isStaff) return;

    final result = await showModalBottomSheet<EditTaskResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => EditTaskSheet(
        task: task,
        workspaceId: widget.workspace.id,
      ),
    );

    if (result == null || !mounted) return;

    try {
      final updated = await _service.updateTask(
        taskId: task.id,
        title: result.title,
        description: result.description,
        deadline: result.deadline,
        points: result.points,
        visibility: result.visibility,
        materials: result.materials,
      );
      if (!mounted) return;

      setState(() {
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index != -1) {
          _tasks[index] = _tasks[index].copyWith(
            title: updated.title.isEmpty ? result.title : updated.title,
            description: updated.description.isEmpty
                ? result.description
                : updated.description,
            deadline: updated.deadline ?? result.deadline,
            points: updated.points == 0 ? result.points : updated.points,
            visibility: updated.visibility.isEmpty
                ? result.visibility
                : updated.visibility,
            materials: updated.materials.isEmpty
                ? result.materials
                : updated.materials,
          );
        }
      });
      _showMessage(context.l10n.taskUpdated);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.l10n.couldNotUpdateTheTask);
    }
  }

  /// Member edit of their own SUBMISSION after they have submitted.
  ///
  /// Opens the dedicated member editor (MemberEditSubmissionScreen), where
  /// the member's existing submission is editable and can be re-sent via
  /// `PUT /api/v1/submissions/{id}` — allowed while the deadline is still
  /// open and the submission is not graded (the backend is the final judge).
  ///
  /// Restricted to: task already delivered AND member has submitted AND the
  /// submission is not graded AND the deadline has not passed.
  Future<void> _editSubmission(WorkspaceTask task) async {
    if (_isStaff) return;
    if (!task.isDelivered) return;
    if (!_memberHasSubmitted(task)) return;
    if (_memberSubmissionGraded(task)) return;
    if (_deadlinePassed(task)) return;

    final result = await Navigator.push<MemberEditSubmissionResult>(
      context,
      nexusPushRoute((context) => MemberEditSubmissionScreen(
          workspace: widget.workspace,
          task: task,
        ),
      ),
    );

    if (!mounted) return;
    await _refreshTaskState(task.id, fallbackStatus: result?.status);
  }

  bool _memberHasSubmitted(WorkspaceTask task) =>
      task.submitted ||
      task.submissionStatus.toUpperCase() == 'SUBMITTED' ||
      task.submissionStatus.toUpperCase() == 'GRADED' ||
      task.submissionStatus.toUpperCase() == 'RETURNED';

  bool _memberSubmissionGraded(WorkspaceTask task) =>
      task.submissionStatus.toUpperCase() == 'GRADED';

  bool _deadlinePassed(WorkspaceTask task) =>
      task.deadline != null &&
      task.deadline!.toLocal().isBefore(DateTime.now());

  void _showMessage(String message) {
    if (!mounted) return;
    showNexusSnack(context, message);
  }

  // ---------------------------------------------------------------------------
  // Task navigation (details vs submission management)
  // ---------------------------------------------------------------------------

  Future<void> _openTask(WorkspaceTask task) async {
    final destination = taskDestinationFor(
      role: _role,
      isDelivered: task.isDelivered,
    );
    if (destination == TaskDestination.submissionManagement) {
      await Navigator.push<void>(
        context,
        nexusPushRoute((context) => SubmissionManagementScreen(
            workspace: widget.workspace,
            task: task,
          ),
        ),
      );
      return;
    }
    await _openTaskDetails(task);
  }

  Future<void> _openTaskDetails(WorkspaceTask task) async {
    final result = await Navigator.push<TaskDetailsResult>(
      context,
      nexusPushRoute((context) => TaskDetailsScreen(
          workspace: widget.workspace,
          task: task,
          isStaff: _isStaff,
        ),
      ),
    );

    if (!mounted) return;

    // ---------------------------------------------------------------------
    // Submission state change: whatever happened on the details screen
    // (member submitted / resubmitted, staff delivered), re-fetch the task
    // from the server so the card badge shows the BACKEND's truth
    // (SUBMITTED / GRADED / RETURNED / DRAFT) — not only what the pop
    // result carried. Falls back to the pop result if the fetch fails.
    // ---------------------------------------------------------------------
    await _refreshTaskState(
      task.id,
      fallbackStatus: result?.status,
      fallbackDeadline: result?.deadline,
    );
    if (!mounted) return;

    if (result != null && result.delivered) {
      _showMessage(context.l10n.taskDeliveredToMembers);
      return;
    }
  }

  /// Re-fetches one task (GET /api/v1/tasks/{id}) after the details page
  /// pops, and applies the fresh submission state to its card. Uses
  /// [fallbackStatus] (the status the details screen popped) only when the
  /// fetch fails or the backend returned no submission status.
  Future<void> _refreshTaskState(
    String taskId, {
    String? fallbackStatus,
    DateTime? fallbackDeadline,
  }) async {
    String? resolvedStatus =
        (fallbackStatus ?? '').trim().isEmpty ? null : fallbackStatus!.trim();

    // ---------------------------------------------------------------------
    // GROUND TRUTH — MEMBER. Every time the details page pops, ask the
    // submission endpoint directly (GET /api/v1/tasks/{id}/submissions/me).
    // GET /tasks/{id} does NOT reliably include my_submission, so this
    // call is what guarantees the badge always shows the true state
    // (SUBMITTED / GRADED / RETURNED / DRAFT) — no matter how you entered
    // or left the task. A non-null submission wins over everything.
    // ---------------------------------------------------------------------
    if (!_isStaff) {
      try {
        final mine = await _service.getMySubmission(taskId);
        if (mine != null && mine.status.trim().isNotEmpty) {
          resolvedStatus = mine.status.trim();
        }
      } catch (_) {
        // Not fatal — fall through to task details / pop status below.
      }
    }

    try {
      final fresh = await _service.getTask(taskId);
      if (!mounted) return;
      if (resolvedStatus == null && fresh.submissionStatus.trim().isNotEmpty) {
        resolvedStatus = fresh.submissionStatus.trim();
      }
      setState(() {
        final index = _tasks.indexWhere((t) => t.id == taskId);
        if (index == -1) {
          _tasks.insert(0, fresh);
          return;
        }
        final status = resolvedStatus?.toUpperCase() ?? '';
        final submittedNow = fresh.submitted ||
            status == 'SUBMITTED' ||
            status == 'GRADED' ||
            status == 'RETURNED';
        final resolvedDeadline = fresh.deadline ??
            fallbackDeadline ??
            _tasks[index].deadline ??
            WorkspaceTask.getCachedDeadline(taskId);
        if (resolvedDeadline != null) {
          WorkspaceTask.cacheDeadline(taskId, resolvedDeadline);
        }
        _tasks[index] = _tasks[index].copyWith(
          isDelivered: fresh.isDelivered,
          submitted: submittedNow,
          submissionStatus: resolvedStatus ?? '',
          deadline: resolvedDeadline,
          points: fresh.points != 0 ? fresh.points : _tasks[index].points,
          visibility: fresh.visibility.isEmpty
              ? _tasks[index].visibility
              : fresh.visibility,
          commentsCount: fresh.commentsCount,
          materials: fresh.materials.isEmpty
              ? _tasks[index].materials
              : fresh.materials,
          deliveredAt: fresh.isDelivered
              ? (fresh.deliveredAt ?? _tasks[index].deliveredAt)
              : _tasks[index].deliveredAt,
        );
      });
    } catch (_) {
      // Server unreachable / task endpoint failed — fall back to the
      // status the details screen returned on pop.
      if (!mounted) return;
      final status = resolvedStatus?.toUpperCase() ?? '';
      if (status.isEmpty) return;
      setState(() {
        final index = _tasks.indexWhere((t) => t.id == taskId);
        if (index == -1) return;
        final resolvedDeadline = fallbackDeadline ??
            _tasks[index].deadline ??
            WorkspaceTask.getCachedDeadline(taskId);
        if (resolvedDeadline != null) {
          WorkspaceTask.cacheDeadline(taskId, resolvedDeadline);
        }
        _tasks[index] = _tasks[index].copyWith(
          submitted: status == 'SUBMITTED' ||
              status == 'GRADED' ||
              status == 'RETURNED',
          submissionStatus: resolvedStatus!,
          deadline: resolvedDeadline,
        );
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Comments
  // ---------------------------------------------------------------------------

  int _commentsFor(WorkspaceTask task) =>
      _commentCounts[task.id] ?? task.commentsCount;

  Future<void> _hydrateCommentCounts(List<WorkspaceTask> tasks) async {
    await mapWithConcurrency(tasks, (WorkspaceTask task) async {
      if (task.id.isEmpty) return;
      try {
        final items = await _service.listTaskComments(task.id);
        if (!mounted) return;
        final count = items.length;
        _commentCounts[task.id] = count;
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index != -1) {
          _tasks[index] = _tasks[index].copyWith(commentsCount: count);
        }
        _refreshSoon();
      } catch (_) {}
    });
  }

  /// Per-task results (badges, deadlines, comment counts) arrive one by
  /// one: they are redrawn together, not one full rebuild each.
  final CoalescedUpdate _hydrationRefresh = CoalescedUpdate();

  void _refreshSoon() {
    _hydrationRefresh.schedule(() {
      if (mounted) setState(() {});
    });
  }

  Future<void> _openComments(WorkspaceTask task) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: NexusScope.of(context).isDark ? .5 : .22,
      ),
      builder: (context) => _CommentsSheet(
        service: _service,
        task: task,
        isStaff: _isStaff,
        currentUserId: _currentUserId,
        onCount: (count) {
          if (!mounted) return;
          setState(() => _commentCounts[task.id] = count);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  List<String> get _tabLabels => _isStaff
      ? [context.l10n.tabAllTasks, context.l10n.stageDraft, context.l10n.stagePublished]
      : [context.l10n.tabAllTasks, context.l10n.stageTodo, context.l10n.stageSubmitted];

  /// Section mode: the tabs and the list, with staff's "New task" on the
  /// same row as the tabs' title.
  Widget _buildEmbedded(BuildContext context) {
    final p = NexusScope.of(context);
    return RefreshIndicator(
      color: p.accent,
      onRefresh: _load,
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          if (_isStaff) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: NexusButton(
                key: const ValueKey('tasks-new-task'),
                label: context.l10n.newTask,
                leadingIcon: Icons.add_rounded,
                compact: true,
                onPressed: _openNewTask,
              ),
            ),
            const SizedBox(height: 14),
          ],
          NexusSegmentedTabs(
            labels: _tabLabels,
            selected: _tabs.indexOf(_tab),
            counts: _isLoading || _errorMessage != null
                ? null
                : [for (final t in _tabs) _tasksFor(t).length],
            onChanged: (i) => setState(() => _tab = _tabs[i]),
          ),
          const SizedBox(height: 16),
          ..._content(context),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbedded(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return RefreshIndicator(
              color: p.accent,
              onRefresh: _load,
              child: ListView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  RiseIn(
                    offsetY: 8,
                    child: NexusTopRow(
                      title: widget.workspace.title,
                      subtitle: context.l10n.workspaceTasks,
                      onBack: () => Navigator.pop(context),
                      trailing: const [CurrentUserAvatar(radius: 20)],
                    ),
                  ),
                  const SizedBox(height: 22),
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: NexusDisplayHeader(
                      title: context.l10n.tasks,
                      subtitle: _isStaff
                          ? context.l10n.manageWorkspaceDeliverables
                          : context.l10n.viewAndSubmitYourDeliverables,
                      action: _isStaff
                          ? NexusButton(
                              label: context.l10n.newTask,
                              leadingIcon: Icons.add_rounded,
                              compact: true,
                              onPressed: _openNewTask,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 18),
                  RiseIn(
                    delay: const Duration(milliseconds: 120),
                    child: NexusSegmentedTabs(
                      labels: _tabLabels,
                      selected: _tabs.indexOf(_tab),
                      counts: _isLoading || _errorMessage != null
                          ? null
                          : [for (final t in _tabs) _tasksFor(t).length],
                      onChanged: (i) => setState(() => _tab = _tabs[i]),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ..._content(context),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    if (_isLoading && _tasks.isEmpty) {
      return const [
        SizedBox(height: 80),
        NexusLoader(),
      ];
    }

    if (_errorMessage != null) {
      return [
        RiseIn(
          child: NexusErrorCard(
            title: context.l10n.couldNotLoadTasks,
            message: _errorMessage!,
            onRetry: _load,
          ),
        ),
      ];
    }

    final tasks = _visibleTasks;

    if (tasks.isEmpty) {
      return [RiseIn(child: _emptyState(_tab))];
    }

    Widget card(WorkspaceTask task, int i) => Padding(
      key: ValueKey('task-${task.id}'),
      padding: const EdgeInsets.only(bottom: NexusSpace.listGap),
      child: RiseIn(
        delay: Duration(milliseconds: (150 + i * 70).clamp(0, 600)),
        offsetY: 14,
        child: _TaskCard(
          task: task,
          isStaff: _isStaff,
          commentCount: _commentsFor(task),
          onOpen: () => _openTask(task),
          onComment: () => _openComments(task),
          onAction: (action) => _handleAction(action, task),
        ),
      ),
    );

    // Members get Classroom's to-do sections (Overdue, Next 7 days, Later,
    // No due date, Done). The "Submit" tab is all Done, so it stays one
    // list; staff keep theirs, ordered as the server sends it.
    final grouped = !_isStaff && _tab != _TasksTab.delivered;
    if (!grouped) {
      return [
        for (var i = 0; i < tasks.length; i++) card(tasks[i], i),
        const SizedBox(height: 4),
        _loadMoreButton(),
      ];
    }

    var i = 0;
    final groups = groupMemberTasks(tasks);
    return [
      for (final (group, list) in groups) ...[
        _TaskGroupHeader(
          key: ValueKey('task-group-${group.name}'),
          label: _groupLabel(group),
          count: list.length,
          danger: group == TaskGroup.overdue,
          first: identical(group, groups.first.$1),
        ),
        for (final task in list) card(task, i++),
      ],
      const SizedBox(height: 4),
      _loadMoreButton(),
    ];
  }

  String _groupLabel(TaskGroup group) {
    final l10n = context.l10n;
    return switch (group) {
      TaskGroup.overdue => l10n.taskGroupOverdue,
      TaskGroup.next7Days => l10n.taskGroupNext7Days,
      TaskGroup.later => l10n.taskGroupLater,
      TaskGroup.noDueDate => l10n.taskGroupNoDueDate,
      TaskGroup.done => l10n.taskGroupDone,
    };
  }

  Widget _loadMoreButton() {
    if (!_hasMore) return const SizedBox.shrink();

    return NexusGlassButton(
      label: context.l10n.loadMoreTasks,
      icon: Icons.refresh_rounded,
      loading: _isLoadingMore,
      onPressed: _isLoadingMore ? null : _loadMore,
    );
  }

  Widget _emptyState(_TasksTab tab) {
    final String heading;
    final String copy;
    switch (tab) {
      case _TasksTab.todo:
        heading = _isStaff ? context.l10n.noDrafts : context.l10n.allCaughtUp2;
        copy = _isStaff
            ? context.l10n.newTasksStayHereUntilYou
            : context.l10n.noPendingTasksForYouRight;
        break;
      case _TasksTab.delivered:
        heading = _isStaff ? context.l10n.noTasksYet : context.l10n.nothingHereYet;
        copy = _isStaff
            ? context.l10n.createYourFirstTaskToGet
            : context.l10n.tasksYouHaveSubmittedWillAppear;
        break;
      case _TasksTab.all:
        heading = _isStaff ? context.l10n.noTasksYet : context.l10n.nothingHereYet;
        copy = _isStaff
            ? context.l10n.createYourFirstTaskToGet
            : context.l10n.tasksYourInstructorPublishesWillAppear;
        break;
    }

    return NexusEmptyCard(
      icon: Icons.check_circle_outline_rounded,
      tone: NexusTone.mint,
      title: heading,
      text: copy,
      action: _isStaff
          ? NexusButton(
              label: context.l10n.createFirstTask,
              leadingIcon: Icons.add_rounded,
              compact: true,
              onPressed: _openNewTask,
            )
          : null,
    );
  }
}

/// A section title over a member's tasks: "Overdue  2", "Next 7 days  3".
class _TaskGroupHeader extends StatelessWidget {
  const _TaskGroupHeader({
    super.key,
    required this.label,
    required this.count,
    this.danger = false,
    this.first = false,
  });

  final String label;
  final int count;
  final bool danger;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    // "Overdue · 1" (round 7 group title): sentence case, the count in a
    // lighter weight, red only for Overdue.
    final color = danger ? p.danger : p.ink;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: 4,
        top: first ? 4 : 16,
        bottom: 10,
      ),
      child: Semantics(
        header: true,
        child: Text.rich(
          TextSpan(
            text: label,
            children: [
              TextSpan(
                text: ' · $count',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NexusText.titleS(p).copyWith(color: color),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Task card
// ---------------------------------------------------------------------------

enum _TaskCardAction { edit, deliver, viewSubmissions, delete, editSubmission }

class _TaskCard extends StatelessWidget {
  final WorkspaceTask task;
  final bool isStaff;
  final int commentCount;
  final VoidCallback onOpen;
  final VoidCallback onComment;

  /// Handles a card-menu action. Staff get edit / deliver / delete; members
  /// get ONLY the member `editSubmission` action.
  final void Function(_TaskCardAction) onAction;

  const _TaskCard({
    required this.task,
    required this.isStaff,
    required this.commentCount,
    required this.onOpen,
    required this.onComment,
    required this.onAction,
  });

  bool get _isDelivered => task.isDelivered;

  bool get _deadlinePassed =>
      task.deadline != null &&
      task.deadline!.toLocal().isBefore(DateTime.now());

  bool get _memberMissed => !isStaff && !_memberHasSubmitted && _deadlinePassed;

  String get _status => task.submissionStatus.toUpperCase();

  bool get _memberHasSubmitted =>
      task.submitted ||
      _status == 'SUBMITTED' ||
      _status == 'GRADED' ||
      _status == 'RETURNED';

  /// Whether the MEMBER can edit their submission from the card menu.
  /// Requires: delivered, member has submitted, not graded, deadline open.
  bool get _memberCanEditSubmission {
    if (isStaff) return false;
    if (!_isDelivered) return false;
    final status = _status;
    final hasSubmitted = status == 'SUBMITTED' ||
        status == 'GRADED' ||
        status == 'RETURNED' ||
        task.submitted;
    if (!hasSubmitted) return false;
    if (status == 'GRADED') return false; // locked once graded
    if (task.deadline != null &&
        task.deadline!.toLocal().isBefore(DateTime.now())) {
      return false; // locked once the deadline has passed
    }
    return true;
  }

  bool get _hasMenu => isStaff || _memberCanEditSubmission;

  // ---- colours / labels ----------------------------------------------------

  /// This card's status in the shared vocabulary (TaskStage), the same as
  /// Home, Notifications and the overview. The card used to show
  /// "Delivered" and a "Published" banner for the same thing.
  TaskStage get _stage => taskStage(task, manager: isStaff);

  NexusToneChip _stageChip(BuildContext context) {
    final l10n = context.l10n;
    switch (_stage) {
      case TaskStage.draft:
        // A draft whose deadline already passed was never published.
        return NexusToneChip(
          label: l10n.stageDraft,
          tone: _deadlinePassed ? NexusTone.danger : NexusTone.amber,
          icon: _deadlinePassed ? Icons.timer_off_outlined : null,
        );
      case TaskStage.published:
        return NexusToneChip(label: l10n.stagePublished, tone: NexusTone.mint);
      case TaskStage.closed:
        return NexusToneChip(label: l10n.stageClosed, tone: NexusTone.neutral);
      case TaskStage.todo:
        return NexusToneChip(label: l10n.stageTodo, tone: NexusTone.neutral);
      case TaskStage.dueSoon:
        return NexusToneChip(label: l10n.stageDueSoon, tone: NexusTone.amber);
      case TaskStage.overdue:
        return NexusToneChip(
          label: l10n.stageOverdue,
          tone: NexusTone.danger,
          icon: Icons.timer_off_outlined,
        );
      case TaskStage.submitted:
        return NexusToneChip(label: l10n.stageSubmitted, tone: NexusTone.blue);
      case TaskStage.graded:
        return NexusToneChip(
          label: l10n.stageGraded,
          tone: NexusTone.gold,
          icon: Icons.workspace_premium_outlined,
        );
      case TaskStage.returned:
        return NexusToneChip(label: l10n.stageReturned, tone: NexusTone.amber);
    }
  }

  List<Widget> _chips(BuildContext context) {
    final l10n = context.l10n;
    final isPrivate = task.visibility.toUpperCase() == 'PRIVATE';
    // Visibility matters to the person who sets it; members only need to
    // know when a task is private (C3: fewer chips per card).
    final chips = <Widget>[
      if (isStaff || isPrivate)
        NexusToneChip(
          label: isPrivate ? l10n.visibilityPrivate : l10n.visibilityPublic,
          tone: NexusTone.neutral,
          icon: isPrivate ? Icons.lock_outline_rounded : Icons.public_rounded,
        ),
      _stageChip(context),
    ];

    return chips;
  }

  /// Urgency of the deadline for this card: red once missed, amber today
  /// or tomorrow, blue while open this week or later, grey once it no
  /// longer needs anyone (submitted, reviewed, closed).
  NexusTone get _deadlineTone {
    final deadline = task.deadline;
    if (deadline == null) return NexusTone.neutral;
    if (_memberMissed) return NexusTone.danger;
    final open = isStaff ? _isDelivered : !_memberHasSubmitted;
    if (!open || _deadlinePassed) return NexusTone.neutral;
    final day = dueDay(deadline.toLocal());
    // Urgency only, the same rule as Home and the overview: amber within
    // two days, otherwise neutral (no extra "this week" colour).
    return day == DueDay.today || day == DueDay.tomorrow
        ? NexusTone.amber
        : NexusTone.neutral;
  }

  /// Guidance under a member's description (null = none). Instructors get
  /// none: their chip already says Draft / Published / Closed.
  ({String text, NexusTone tone, IconData icon})? _statusStrip(
    BuildContext context,
  ) {
    if (isStaff) return null;
    final l10n = context.l10n;
    switch (_stage) {
      case TaskStage.overdue:
        // The red date stamp and the "Overdue" chip already say it; a third
        // red line repeated the same fact (B5).
        return null;
      case TaskStage.graded:
        return (
          text: l10n.stripGraded,
          tone: NexusTone.gold,
          icon: Icons.verified_outlined,
        );
      case TaskStage.returned:
        return (
          text: l10n.stripReturned,
          tone: NexusTone.amber,
          icon: Icons.undo_rounded,
        );
      case TaskStage.submitted:
        return (
          text: l10n.stripSubmitted,
          tone: NexusTone.blue,
          icon: Icons.check_circle_outline_rounded,
        );
      default:
        // To do / due soon: the stage chip already says so; a strip on
        // every open card was noise.
        return null;
    }
  }

  Future<void> _openMenu(BuildContext context) async {
    final actions = <NexusSheetAction<_TaskCardAction>>[];
    if (isStaff) {
      final l10n = context.l10n;
      actions.add(NexusSheetAction(
        value: _TaskCardAction.edit,
        icon: Icons.edit_outlined,
        label: l10n.editTask,
        caption: l10n.editTaskCaption,
        tone: NexusTone.neutral,
      ));
      if (!_isDelivered) {
        actions.add(NexusSheetAction(
          value: _TaskCardAction.deliver,
          icon: Icons.send_rounded,
          label: l10n.publishTask,
          caption: l10n.publishTaskCaption,
          tone: NexusTone.mint,
        ));
      } else {
        actions.add(NexusSheetAction(
          value: _TaskCardAction.viewSubmissions,
          icon: Icons.inbox_outlined,
          label: l10n.viewSubmissions,
          caption: l10n.viewSubmissionsCaption,
          tone: NexusTone.amber,
        ));
      }
      actions.add(NexusSheetAction(
        value: _TaskCardAction.delete,
        icon: Icons.delete_outline_rounded,
        label: l10n.deleteTask,
        caption: l10n.deleteTaskCaption,
        danger: true,
      ));
    } else if (_memberCanEditSubmission) {
      actions.add(NexusSheetAction(
        value: _TaskCardAction.editSubmission,
        icon: Icons.edit_note_rounded,
        label: context.l10n.editSubmission,
        caption: context.l10n.updateYourFilesBeforeTheDeadline,
        tone: NexusTone.maroon,
      ));
    }
    if (actions.isEmpty) return;

    final picked = await showNexusActionSheet<_TaskCardAction>(
      context,
      title: task.title.isEmpty ? context.l10n.task : task.title,
      subtitle: context.l10n.taskActions,
      banner: isStaff && _isDelivered
          ? NexusStatusStrip(
              text: context.l10n.taskDeliveredToMembers,
              tone: NexusTone.mint,
              icon: Icons.check_circle_outline_rounded,
            )
          : null,
      actions: actions,
    );
    if (picked != null) onAction(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final strip = _statusStrip(context);
    final deadline = task.deadline?.toLocal();

    return Semantics(
      button: true,
      label: task.title,
      child: PressScale(
        pressedScale: .98,
        child: GestureDetector(
          onTap: onOpen,
          behavior: HitTestBehavior.opaque,
          // Round 7 task card: a date stamp in front (urgency colour), the
          // title, its status and one quiet meta line; actions below.
          child: GlassSurface(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 8, 12),
            interactive: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (deadline != null)
                      NexusDateStamp(date: deadline, tone: _deadlineTone)
                    else
                      NexusIconTile(
                        icon: Icons.assignment_outlined,
                        background: p.inputFill,
                        foreground: p.ink2,
                        size: 52,
                        radius: 12,
                        iconSize: 22,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ContentText(
                            task.title,
                            style: NexusText.titleM(p),
                          ),
                          if (deadline != null) ...[
                            const SizedBox(height: 2),
                            // "Today · 11:59 PM" in Classroom's words.
                            Text(
                              key: const ValueKey('task-deadline-chip'),
                              formatRelativeDeadline(deadline, l10n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.labelM(p).copyWith(
                                color: _deadlineTone == NexusTone.danger
                                    ? p.danger
                                    : p.ink3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _chips(context),
                          ),
                        ],
                      ),
                    ),
                    if (_hasMenu)
                      NexusSmallIconButton(
                        icon: Icons.more_vert_rounded,
                        tooltip: l10n.taskActions,
                        ghost: true,
                        onPressed: () => _openMenu(context),
                      )
                    else
                      const SizedBox(width: 8),
                  ],
                ),
                if (task.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ContentText(
                      task.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NexusText.bodyM(p),
                    ),
                  ),
                ],
                if (strip != null) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: NexusStatusStrip(
                      text: strip.text,
                      tone: strip.tone,
                      icon: strip.icon,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    // Large text: the comment link shrinks (ellipsis) so the
                    // points chip always fits beside it.
                    Flexible(
                      child: InkWell(
                      onTap: onComment,
                      borderRadius: BorderRadius.circular(NexusRadius.full),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(minHeight: NexusSize.target),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 18,
                                color: p.ink3,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  commentCount > 0
                                      ? l10n.commentsCount(commentCount)
                                      : l10n.addComment,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NexusText.labelM(p),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ),
                    const SizedBox(width: 8),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: NexusPointsChip(points: task.points),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Comments (main Tasks page, under each task)
// ---------------------------------------------------------------------------

class _CommentsSheet extends StatefulWidget {
  final WorkspaceService service;
  final WorkspaceTask task;
  final bool isStaff;
  final String? currentUserId;
  final void Function(int count) onCount;

  const _CommentsSheet({
    required this.service,
    required this.task,
    required this.isStaff,
    required this.onCount,
    this.currentUserId,
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  /// Photos arriving together cause one rebuild.
  final CoalescedUpdate _photoRefresh = CoalescedUpdate();
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _editController = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _editingId;
  List<WorkspaceTaskComment> _comments = [];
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
    _photoRefresh.dispose();
    super.dispose();
  }

  bool _isMine(WorkspaceTaskComment comment) {
    final id = widget.currentUserId;
    if (id == null || id.isEmpty || comment.userId.isEmpty) return false;
    return comment.userId == id;
  }

  bool _canEdit(WorkspaceTaskComment comment) => _isMine(comment);

  bool _canDelete(WorkspaceTaskComment comment) =>
      _isMine(comment) || widget.isStaff;

  List<WorkspaceTaskComment> get _visible {
    final items = _comments.toList();
    items.sort((a, b) {
      final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return aDate.compareTo(bDate);
    });
    return items;
  }

  String _nameFor(WorkspaceTaskComment comment) {
    if (comment.userName.trim().isNotEmpty) return comment.userName.trim();
    final cached = _names[comment.userId];
    if (cached != null && cached.trim().isNotEmpty) return cached.trim();
    if (_isMine(comment)) return context.l10n.you;
    return context.l10n.member;
  }

  Future<void> _resolveNames(List<WorkspaceTaskComment> items) async {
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

  Future<void> _resolvePhotos(List<WorkspaceTaskComment> items) async {
    final ids = <String>{};
    for (final comment in items) {
      final id = comment.userId.trim();
      if (id.isEmpty || _photos.containsKey(id)) continue;
      ids.add(id);
    }
    await mapWithConcurrency(ids, (String id) async {
      try {
        final bytes = await widget.service.fetchUserAvatarBytes(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        _photos[id] = bytes;
        _photoRefresh.schedule(() {
          if (mounted) setState(() {});
        });
      } catch (_) {}
    });
  }

  Future<void> _load() async {
    try {
      final items = await widget.service.listTaskComments(widget.task.id);
      if (!mounted) return;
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

  Future<void> _add() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);

    try {
      var created = await widget.service.addTaskComment(
        taskId: widget.task.id,
        content: text,
      );
      created = created.copyWith(createdAt: created.createdAt ?? DateTime.now());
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

  void _startEdit(WorkspaceTaskComment comment) {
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

  Future<void> _saveEdit(WorkspaceTaskComment comment) async {
    final text = _editController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);

    try {
      final updated = await widget.service.updateTaskComment(
        commentId: comment.id,
        content: text,
        taskId: widget.task.id,
      );
      if (!mounted) return;
      setState(() {
        _comments = _comments
            .map(
              (c) => c.id == comment.id
                  ? c.copyWith(
                      content:
                          updated.content.isEmpty ? text : updated.content,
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

  Future<void> _delete(WorkspaceTaskComment comment) async {
    final ok = await _showDeleteConfirmDialog(
      context,
      title: context.l10n.deleteComment,
      body: context.l10n.thisActionCannotBeUndone,
    );
    if (ok != true || !mounted) return;

    try {
      if (comment.id.isNotEmpty) {
        await widget.service.deleteTaskComment(comment.id);
      }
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

  @override
  Widget build(BuildContext context) {
    final visible = _visible;

    return NexusSheetPanel(
      heightFactor: .82,
      child: Builder(builder: (context) {
        final p = NexusScope.of(context);
        final Widget list;
        if (_loading) {
          list = const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: NexusLoader(),
          );
        } else if (_error != null) {
          list = Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: NexusText.body(p),
            ),
          );
        } else if (visible.isEmpty) {
          list = _emptyComments(p);
        } else {
          list = ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: NexusSpace.listGap),
            itemBuilder: (context, index) => RiseIn(
              delay: Duration(milliseconds: (index * 40).clamp(0, 280)),
              offsetY: 10,
              child: _commentTile(visible[index]),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NexusSheetHeader(
              title: context.l10n.comments,
              subtitle: widget.task.title,
              badge: NexusToneChip(
                label: '${visible.length}',
                tone: NexusTone.maroon,
              ),
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 16),
            Flexible(child: list),
            const SizedBox(height: 8),
            NexusComposer(
              controller: _controller,
              sending: _sending && _editingId == null,
              onSend: _sending ? null : _add,
              onSubmitted: (_) => _add(),
            ),
          ],
        );
      }),
    );
  }

  Widget _emptyComments(NexusPalette p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.l10n.noCommentsYet, style: NexusText.title(p)),
          const SizedBox(height: 6),
          Text(
            context.l10n.beTheFirstToStartThe,
            textAlign: TextAlign.center,
            style: NexusText.small(p),
          ),
        ],
      ),
    );
  }

  /// "Just now", "5 min ago", "Yesterday", then the date, in the app's
  /// language (it used to be English-only "5m ago" / "Dec 3 • 4:12 PM").
  String _commentTime(WorkspaceTaskComment comment) {
    final date = comment.createdAt;
    if (date == null) return '';
    return formatActivityTime(date, context.l10n);
  }

  Widget _commentTile(WorkspaceTaskComment comment) {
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
      text: editing ? null : comment.content,
      mine: mine,
      highlighted: editing,
      onEdit: !editing && _canEdit(comment) ? () => _startEdit(comment) : null,
      onDelete:
          !editing && _canDelete(comment) ? () => _delete(comment) : null,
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
                      label: context.l10n.cancel,
                      tone: NexusButtonTone.soft,
                      compact: true,
                      onPressed: _cancelEdit,
                    ),
                    const SizedBox(width: 8),
                    NexusButton(
                      label: context.l10n.save,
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

Future<bool?> _showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
}) {
  return showNexusDeleteDialog(context, title: title, message: body);
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------


