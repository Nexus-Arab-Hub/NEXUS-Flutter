import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/edit_task_sheet.dart';
import '../widgets/new_task_sheet.dart';
import 'member_edit_submission_screen.dart';
import 'submission_management_screen.dart';
import 'task_details_screen.dart';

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

  const TasksScreen({
    super.key,
    required this.workspace,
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
    _load();
    _service.getCurrentUserId().then((id) {
      if (mounted) setState(() => _currentUserId = id);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _service.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // API
  // ---------------------------------------------------------------------------

  Future<void> _load() async {
    if (mounted && !_isLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final data = await _service.listTasksPage(
        widget.workspace.id,
        page: 1,
      );
      if (!mounted) return;
      setState(() {
        _tasks = data.tasks;
        _hasMore = data.hasMore;
        _page = 1;
        _isLoading = false;
        _errorMessage = null;
        for (final task in data.tasks) {
          if (task.commentsCount > 0) {
            _commentCounts[task.id] = task.commentsCount;
          }
        }
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _hydrateCommentCounts(data.tasks);
      _hydrateSubmissionStates(data.tasks);
      _hydrateDeadlines(data.tasks);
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
      final data = await _service.listTasksPage(
        widget.workspace.id,
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _page += 1;
        _hasMore = data.hasMore;
        _isLoadingMore = false;
        final existing = _tasks.map((t) => t.id).toSet();
        _tasks = [
          ..._tasks,
          ...data.tasks.where((t) => !existing.contains(t.id)),
        ];
        for (final task in data.tasks) {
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
    await Future.wait(tasks.map((task) async {
      if (task.id.isEmpty || !task.isDelivered) return;
      try {
        final mine = await _service.getMySubmission(task.id);
        if (!mounted || mine == null) return;
        final status = mine.status.trim();
        if (status.isEmpty) return;
        setState(() {
          final index = _tasks.indexWhere((t) => t.id == task.id);
          if (index == -1) return;
          _tasks[index] = _tasks[index].copyWith(
            submitted: mine.isSubmitted || mine.isGraded || mine.isReturned,
            submissionStatus: status,
          );
        });
      } catch (_) {
        // Best effort — the badge stays as the list reported it.
      }
    }));
  }

  /// DEADLINE TRUTH (staff): the tasks list endpoint may omit each task's
  /// `deadline`, so an undelivered task whose deadline has passed would never
  /// show "Missed". After every load we backfill the deadline for any
  /// undelivered card that came back without one (GET /tasks/{id}, best-effort).
  Future<void> _hydrateDeadlines(List<WorkspaceTask> tasks) async {
    if (!_isStaff) return; // members only see delivered tasks (never Missed)
    await Future.wait(tasks.map((task) async {
      if (task.id.isEmpty || task.isDelivered) return;
      if (task.deadline != null) return; // already known
      try {
        final fresh = await _service.getTask(task.id);
        if (!mounted || fresh.deadline == null) return;
        setState(() {
          final index = _tasks.indexWhere((t) => t.id == task.id);
          if (index == -1) return;
          if (_tasks[index].deadline != null) return;
          _tasks[index] = _tasks[index].copyWith(deadline: fresh.deadline);
        });
      } catch (_) {
        // Best effort — the card stays as the list reported it.
      }
    }));
  }

  // ---------------------------------------------------------------------------
  // Filtering (local only) + role visibility
  // ---------------------------------------------------------------------------

  List<WorkspaceTask> get _visibleTasks {
    // A regular MEMBER never sees drafts — only published/delivered tasks.
    final source = _isMember
        ? _tasks.where((t) => t.isDelivered).toList()
        : List<WorkspaceTask>.from(_tasks);

    switch (_tab) {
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
        _showMessage('Task created.');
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
      _showMessage('Task created.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not create the task.');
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
        try {
          final published = await _service.publishTask(task.id);
          if (!mounted) return;
          setState(() {
            final index = _tasks.indexWhere((t) => t.id == task.id);
            if (index != -1) {
              // DELIVER PRESERVES EVERY FIELD. Only the delivery flags change.
              // The existing deadline is never cleared, reset, or requeued.
              _tasks[index] = _tasks[index].copyWith(
                isDelivered: true,
                deliveredAt: published.deliveredAt ?? DateTime.now(),
                // Explicitly carry the deadline forward so a delivery
                // response that omits it can never wipe the due date.
                deadline: published.deadline ?? _tasks[index].deadline,
              );
            }
          });
          _showMessage('Task delivered to members.');
        } on WorkspaceServiceException catch (e) {
          if (!mounted) return;
          _showMessage(e.message);
        } catch (_) {
          if (!mounted) return;
          _showMessage('Could not deliver the task.');
        }
        break;
      case _TaskCardAction.delete:
        final ok = await _showDeleteConfirmDialog(
          context,
          title: 'Delete Task?',
          body:
              'This action cannot be undone. The task and its comments '
              'will be removed.',
        );
        if (ok != true || !mounted) return;

        try {
          await _service.deleteTask(task.id);
          if (!mounted) return;
          setState(() {
            _tasks.removeWhere((t) => t.id == task.id);
            _commentCounts.remove(task.id);
          });
          _showMessage('Task deleted.');
        } on WorkspaceServiceException catch (e) {
          if (!mounted) return;
          _showMessage(e.message);
        } catch (_) {
          if (!mounted) return;
          _showMessage('Could not delete the task.');
        }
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
      _showMessage('Task updated.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not update the task.');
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
      MaterialPageRoute(
        builder: (context) => MemberEditSubmissionScreen(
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Task navigation (details vs submission management)
  // ---------------------------------------------------------------------------

  Future<void> _openTask(WorkspaceTask task) async {
    final now = DateTime.now();
    final deadlinePassed =
        task.deadline != null && task.deadline!.toLocal().isBefore(now);

    // STAFF: an undelivered task whose deadline has already passed is
    // "Missed". Tapping it must not silently open it.
    if (_isStaff && !task.isDelivered && deadlinePassed) {
      _showMessage('The deadline for this task has already passed.');
      return;
    }

    // MEMBER: a delivered task whose deadline has passed and which the
    // member hasn't submitted is "Missed" — tapping shows the message too.
    if (_isMember && deadlinePassed && !_memberHasSubmitted(task)) {
      _showMessage('The deadline for this task has already passed. '
          'You can no longer submit.');
      return;
    }

    if (_isStaff && task.isDelivered) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (context) => SubmissionManagementScreen(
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
      MaterialPageRoute(
        builder: (context) => TaskDetailsScreen(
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
    await _refreshTaskState(task.id, fallbackStatus: result?.status);
    if (!mounted) return;

    if (result != null && result.delivered) {
      _showMessage('Task delivered to members.');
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
        _tasks[index] = _tasks[index].copyWith(
          isDelivered: fresh.isDelivered,
          submitted: submittedNow,
          submissionStatus: resolvedStatus ?? '',
          deadline: fresh.deadline ?? _tasks[index].deadline,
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
        _tasks[index] = _tasks[index].copyWith(
          submitted: status == 'SUBMITTED' ||
              status == 'GRADED' ||
              status == 'RETURNED',
          submissionStatus: resolvedStatus!,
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
    await Future.wait(tasks.map((task) async {
      if (task.id.isEmpty) return;
      try {
        final items = await _service.listTaskComments(task.id);
        if (!mounted) return;
        final count = items.length;
        setState(() {
          _commentCounts[task.id] = count;
          final index = _tasks.indexWhere((t) => t.id == task.id);
          if (index != -1) {
            _tasks[index] = _tasks[index].copyWith(commentsCount: count);
          }
        });
      } catch (_) {}
    }));
  }

  Future<void> _openComments(WorkspaceTask task) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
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
            const Text(
              'Workspace Tasks',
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
          const SizedBox(height: 20),
          _headerCard(),
          const SizedBox(height: 18),
          _filterChips(),
          const SizedBox(height: 20),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _headerCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D262E).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tasks',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1C1E),
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _isStaff
                      ? 'Manage workspace deliverables.'
                      : 'View and submit your deliverables.',
                  style: TextStyle(
                    fontSize: 13,
                    color: const Color(0xFF6B7280).withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          if (_isStaff)
            ElevatedButton.icon(
              onPressed: _openNewTask,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'New Task',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7D0418),
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChips() {
    return SizedBox(
      height: 32,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _tabs.length,
        itemBuilder: (context, index) {
          final tab = _tabs[index];
          final isSelected = _tab == tab;
          // Staff:   All Tasks / Draft / Delivered
          // Member:  All Tasks / To Do (NOT submitted yet) /
          //          Submit (ALREADY submitted: SUBMITTED / GRADED / RETURNED)
          final String label;
          if (index == 1) {
            label = _isStaff ? 'Draft' : 'To Do';
          } else if (index == 2) {
            label = _isStaff ? 'Delivered' : 'Submit';
          } else {
            label = 'All Tasks';
          }
          return GestureDetector(
            onTap: () => setState(() => _tab = tab),
            child: Container(
              margin: const EdgeInsets.only(right: 28),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF7D0418)
                    : const Color(0xFFD8E4EB),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.white : const Color(0xFF556066),
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  fontSize: 12,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _body() {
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

    final tasks = _visibleTasks;

    if (tasks.isEmpty) {
      return RefreshIndicator(
        color: const Color(0xFF7D0418),
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.45,
              child: _emptyState(_tab),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: const Color(0xFF7D0418),
      onRefresh: _load,
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          for (final task in tasks)
            _TaskCard(
              task: task,
              isStaff: _isStaff,
              commentCount: _commentsFor(task),
              onOpen: () => _openTask(task),
              onComment: () => _openComments(task),
              onAction: (action) => _handleAction(action, task),
            ),
          const SizedBox(height: 18),
          _loadMoreButton(),
        ],
      ),
    );
  }

  Widget _loadMoreButton() {
    if (!_hasMore) return const SizedBox.shrink();

    return Center(
      child: OutlinedButton(
        onPressed: _isLoadingMore ? null : _loadMore,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF7D0418),
          side: const BorderSide(color: Color(0xFFC9CDD1)),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          shape: const StadiumBorder(),
          textStyle:
              const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        child: _isLoadingMore
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF7D0418),
                ),
              )
            : const Text('Load More Tasks'),
      ),
    );
  }

  Widget _emptyState(_TasksTab tab) {
    final String heading;
    final String copy;
    switch (tab) {
      case _TasksTab.todo:
        heading = _isStaff ? 'No drafts' : 'All caught up';
        copy = _isStaff
            ? 'New tasks stay here until you deliver them.'
            : 'No pending tasks for you right now.';
        break;
      case _TasksTab.delivered:
        heading = _isStaff ? 'No tasks yet' : 'Nothing here yet';
        copy = _isStaff
            ? 'Create your first task to get started.'
            : 'Tasks you have submitted will appear here.';
        break;
      case _TasksTab.all:
        heading = _isStaff ? 'No tasks yet' : 'Nothing here yet';
        copy = _isStaff
            ? 'Create your first task to get started.'
            : 'Tasks your instructor publishes will appear here.';
        break;
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: const BoxDecoration(
                color: Color(0xFFEEEDEF),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.assignment_outlined,
                size: 30,
                color: Color(0xFF7D0418),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              heading,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              copy,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
            if (_isStaff) ...[
              const SizedBox(height: 22),
              ElevatedButton.icon(
                onPressed: _openNewTask,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Create First Task'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7D0418),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 13,
                  ),
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Task card
// ---------------------------------------------------------------------------

enum _TaskCardAction { edit, deliver, delete, editSubmission }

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

  /// Deadline is today (any card type — the red highlight in
  /// [_deadlineBadge] and the left bar on draft cards).
  bool get _isDueToday =>
      task.deadline != null &&
      _isSameDay(task.deadline!.toLocal(), DateTime.now());

  /// MISSED = undelivered task whose deadline has already passed.
  /// Derived purely from the real deadline vs. the current clock — never
  /// a stored flag. A delivered task is never missed.
  /// Deadline is compared in LOCAL time (a UTC-stored deadline is converted
  /// first so it is never wrongly treated as still in the future).
  bool get _isMissed =>
      !_isDelivered &&
      task.deadline != null &&
      task.deadline!.toLocal().isBefore(DateTime.now());

  /// MEMBER-MISSED = a delayed (delivered) task whose deadline has passed
  /// and which the member has NOT yet submitted. Shown to members as
  /// "Missed" instead of "Submit". Still compared in local time.
  bool get _memberMissed =>
      !isStaff &&
      !_memberHasSubmitted &&
      task.deadline != null &&
      task.deadline!.toLocal().isBefore(DateTime.now());

  /// Whether the member has already submitted this task (any of the statuses
  /// that imply work was handed in — submitted / graded / returned).
  bool get _memberHasSubmitted =>
      task.submitted ||
      task.submissionStatus.toUpperCase() == 'SUBMITTED' ||
      task.submissionStatus.toUpperCase() == 'GRADED' ||
      task.submissionStatus.toUpperCase() == 'RETURNED';

  /// Whether the MEMBER can edit their submission from the card menu.
  /// Requires: delivered, member has submitted, not graded, deadline open.
  bool get _memberCanEditSubmission {
    if (isStaff) return false;
    if (!_isDelivered) return false;
    final status = task.submissionStatus.toUpperCase();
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

  @override
  Widget build(BuildContext context) {
    final Widget card = _isDelivered
        ? _deliveredCard()
        : (_isDueToday ? _highlightedCard() : _standardCard());

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: onOpen,
        child: card,
      ),
    );
  }

  Widget _commentBar() {
    return GestureDetector(
      onTap: onComment,
      behavior: HitTestBehavior.opaque,
      child: Row(
        children: [
          const Icon(
            Icons.chat_bubble_outline_rounded,
            size: 16,
            color: Color(0xFF6B7280),
          ),
          const SizedBox(width: 6),
          Text(
            commentCount > 0 ? '$commentCount Comments' : 'Add Comment',
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }

  String _statusText() {
    // Member whose deadline has passed and hasn't submitted → "Missed".
    if (_memberMissed) return 'Missed';
    if (isStaff) return 'Delivered';
    if (task.submissionStatus.toUpperCase() == 'GRADED') return 'Graded';
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return 'Submitted';
    }
    return 'Submit';
  }

  IconData _statusIcon() {
    if (_memberMissed) return Icons.timer_off_outlined;
    if (isStaff) return Icons.check_circle_rounded;
    if (task.submissionStatus.toUpperCase() == 'GRADED') {
      return Icons.check_circle_outline_rounded;
    }
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return Icons.check_circle_rounded;
    }
    return Icons.schedule_rounded;
  }

  Color _statusIconColor() {
    if (_memberMissed) return const Color(0xFF7D0418);
    if (isStaff) return const Color(0xFF7D0418);
    if (task.submissionStatus.toUpperCase() == 'GRADED') {
      return const Color(0xFF2E7D32);
    }
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return const Color(0xFF7D0418);
    }
    return const Color(0xFF7D0418);
  }

  Widget _deliveredCard() {
    return _baseCard(
      color: const Color(0xFFF3F4F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFE9E8EB)),
              const SizedBox(width: 8),
              // Deadline box — shown in EVERY role, right next to the
              // Public/Private box, so the due date is visible at a glance
              // (highlights "Today" when the deadline is today; hidden when
              // the task has no deadline).
              _deadlineBadge(),
              const SizedBox(width: 8),
              _badge(
                text: _statusText(),
                icon: _statusIcon(),
                iconColor: _statusIconColor(),
                foreground: const Color(0xFF556066),
                background: const Color(0xFFE9E8EB),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _title(fontSize: 16),
          const SizedBox(height: 6),
          Text(
            _deliveredText(),
            style: const TextStyle(fontSize: 13, color: Color(0xFF838786)),
          ),
          const SizedBox(height: 12),
          _commentBar(),
        ],
      ),
    );
  }

  String _deliveredText() {
    if (!isStaff) {
      if (_memberMissed) {
        return 'Deadline has passed — no submission.';
      }
      if (task.submissionStatus.toUpperCase() == 'GRADED') {
        return 'Graded — ${task.submitted ? 'view your feedback' : 'feedback available'}';
      }
      if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
        return 'Submitted — ${task.deliveredAt != null ? _formatMonthDay(task.deliveredAt!) : 'awaiting feedback'}';
      }
      return 'Not submitted yet';
    }
    if (task.deliveredAt != null) {
      return 'Published ${_formatMonthDay(task.deliveredAt!)}';
    }
    return 'Published';
  }

  Widget _highlightedCard() {
    return _baseCard(
      color: const Color(0xFFF3F4F6),
      leftBar: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFCDDDE6)),
              const SizedBox(width: 8),
              _milestoneBadge(background: const Color(0xFFCDDDE6)),
              const SizedBox(width: 8),
              _deadlineBadge(),
            ],
          ),
          const SizedBox(height: 12),
          _title(fontSize: 20),
          const SizedBox(height: 8),
          if (task.description.isNotEmpty)
            Text(
              task.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF584140),
                height: 1.4,
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              _avatarStack(count: 2),
              const Spacer(),
              _points(color: const Color(0xFF7D0418)),
            ],
          ),
          const SizedBox(height: 12),
          _commentBar(),
        ],
      ),
    );
  }

  Widget _standardCard() {
    return _baseCard(
      color: const Color(0xFFF3F4F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFE3E2E5)),
              const SizedBox(width: 8),
              _milestoneBadge(background: const Color(0xFFE3E2E5)),
              const SizedBox(width: 8),
              _deadlineBadge(),
            ],
          ),
          const SizedBox(height: 12),
          _title(fontSize: 16),
          const SizedBox(height: 8),
          if (task.description.isNotEmpty)
            Text(
              task.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF584140),
                height: 1.4,
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              _avatarStack(count: 1),
              const Spacer(),
              _points(color: const Color(0xFF838786)),
            ],
          ),
          const SizedBox(height: 12),
          _commentBar(),
        ],
      ),
    );
  }

  Widget _baseCard({
    required Color color,
    bool leftBar = false,
    required Widget child,
  }) {
    final cardBody = Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topRight,
            child: _menuButton(),
          ),
          child,
        ],
      ),
    );

    if (!leftBar) return cardBody;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 4,
            decoration: const BoxDecoration(
              color: Color(0xFF7D0418),
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(12),
              ),
            ),
          ),
          Expanded(child: cardBody),
        ],
      ),
    );
  }

  /// Draft-vs-Missed badge. An undelivered task whose deadline has passed
  /// shows "Missed" (solid red) instead of "Draft".
  Widget _milestoneBadge({required Color background}) {
    if (_isMissed) {
      return _badge(
        text: 'Missed',
        icon: Icons.timer_off_outlined,
        foreground: Colors.white,
        background: const Color(0xFF7D0418),
      );
    }
    return _badge(
      text: 'Draft',
      foreground: const Color(0xFF556066),
      background: background,
    );
  }

  Widget _visibilityBadge({required Color background}) {
    final isPrivate = task.visibility.toUpperCase() == 'PRIVATE';
    return _badge(
      text: isPrivate ? 'Private' : 'Public',
      icon: isPrivate ? Icons.lock_outline_rounded : Icons.public_rounded,
      foreground: const Color(0xFF556066),
      background: background,
    );
  }

  Widget _deadlineBadge() {
    if (task.deadline == null) return const SizedBox.shrink();

    if (_isDueToday) {
      return _badge(
        text: 'Today',
        icon: Icons.schedule_rounded,
        foreground: const Color(0xFF7D0418),
        background: const Color(0xFFFFDAD6),
      );
    }

    return _badge(
      text: _formatMonthDay(task.deadline!),
      foreground: const Color(0xFF343D46),
      background: const Color(0xFFE3E2E5),
    );
  }

  Widget _badge({
    required String text,
    IconData? icon,
    required Color foreground,
    required Color background,
    Color? iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: iconColor ?? foreground),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _title({required double fontSize}) {
    return Text(
      task.title,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF1A1C1E),
        height: 1.2,
      ),
    );
  }

  Widget _avatarStack({required int count}) {
    final size = 26.0;
    return SizedBox(
      height: size,
      width: size + (count - 1) * 14,
      child: Stack(
        children: [
          for (var i = count - 1; i >= 0; i--)
            Positioned(
              left: i * 14.0,
              top: 0,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/avatar.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: Color(0xFFE3E2E5),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _points({required Color color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.25),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          '${task.points}',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  /// Role-aware 3-dot menu.
  ///
  /// - **Staff** (ADMIN / MODERATOR): Edit Task (always) + Mark as Delivered
  ///   (only while undelivered) + Delete.
  /// - **Member**: only an "Edit Submission" item, and only after the member
  ///   has submitted an open (delivered, not graded, within deadline) task.
  ///   Members are never shown Edit/Deliver/Delete — those are staff actions.
  Widget _menuButton() {
    if (!isStaff) {
      // Member path: hide the menu unless the member can edit their submission.
      if (!_memberCanEditSubmission) {
        return const SizedBox.shrink();
      }

      return PopupMenuButton<_TaskCardAction>(
        tooltip: 'More',
        padding: EdgeInsets.zero,
        offset: const Offset(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: Colors.white,
        onSelected: onAction,
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _TaskCardAction.editSubmission,
            child: Row(
              children: [
                Icon(Icons.edit_outlined, size: 18, color: Color(0xFF7D0418)),
                SizedBox(width: 12),
                Text('Edit Submission'),
              ],
            ),
          ),
        ],
        child: const SizedBox(
          width: 32,
          height: 32,
          child: Icon(Icons.more_vert, size: 20, color: Color(0xFF1A1C1E)),
        ),
      );
    }

    final items = <PopupMenuEntry<_TaskCardAction>>[
      const PopupMenuItem(
        value: _TaskCardAction.edit,
        child: Row(
          children: [
            Icon(Icons.edit_outlined, size: 18, color: Color(0xFF1A1C1E)),
            SizedBox(width: 12),
            Text('Edit Task'),
          ],
        ),
      ),
      if (!_isDelivered)
        const PopupMenuItem(
          value: _TaskCardAction.deliver,
          child: Row(
            children: [
              Icon(Icons.send_rounded, size: 18, color: Color(0xFF1A1C1E)),
              SizedBox(width: 12),
              Text('Mark as Delivered'),
            ],
          ),
        ),
      const PopupMenuItem(
        value: _TaskCardAction.delete,
        child: Row(
          children: [
            Icon(Icons.delete_outline, size: 18, color: Color(0xFFB42335)),
            SizedBox(width: 12),
            Text('Delete', style: TextStyle(color: Color(0xFFB42335))),
          ],
        ),
      ),
    ];

    return PopupMenuButton<_TaskCardAction>(
      tooltip: 'More',
      padding: EdgeInsets.zero,
      offset: const Offset(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.white,
      onSelected: onAction,
      itemBuilder: (context) => items,
      child: const SizedBox(
        width: 32,
        height: 32,
        child: Icon(Icons.more_vert, size: 20, color: Color(0xFF1A1C1E)),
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
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _editController = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _editingId;
  List<WorkspaceTaskComment> _comments = [];
  final Map<String, String> _names = {};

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
    if (_isMine(comment)) return 'You';
    return 'Member';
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
    }
  }

  Future<void> _delete(WorkspaceTaskComment comment) async {
    final ok = await _showDeleteConfirmDialog(
      context,
      title: 'Delete Comment?',
      body: 'This action cannot be undone.',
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFAF9FC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD6D6DB),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Row(
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded,
                        size: 20, color: Color(0xFF7D0418)),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Comments',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                    ),
                    Text(
                      '${visible.length}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF838786),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 13, color: Color(0xFF838786)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF7D0418),
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFF556066)),
                              ),
                            ),
                          )
                        : visible.isEmpty
                            ? _emptyComments()
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(20, 4, 20, 12),
                                itemCount: visible.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  return _commentTile(visible[index]);
                                },
                              ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _add(),
                        decoration: InputDecoration(
                          hintText: 'Write a comment...',
                          hintStyle: const TextStyle(
                              color: Color(0xFF9AA0A6), fontSize: 14),
                          filled: true,
                          fillColor: const Color(0xFFF3F4F6),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: ElevatedButton(
                        onPressed: _sending ? null : _add,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7D0418),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: EdgeInsets.zero,
                          shape: const CircleBorder(),
                        ),
                        child: const Icon(Icons.send_rounded, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    );
  }

  Widget _emptyComments() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.chat_bubble_outline_rounded,
              size: 34, color: Color(0xFFC7CBD0)),
          SizedBox(height: 12),
          Text(
            'No comments yet',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Be the first to start the conversation.',
            style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
          ),
        ],
      ),
    );
  }

  String _initialsFor(WorkspaceTaskComment comment) {
    final name = _nameFor(comment);
    if (name.isEmpty || name == 'Member') {
      if (comment.userId.isEmpty) return '?';
      return comment.userId
          .substring(0, comment.userId.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return (parts[0][0] + parts[1][0]).toUpperCase();
    }
    return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
  }

  String _formatClock(DateTime date) {
    final local = date.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${_months[local.month - 1]} ${local.day} • $hour12:$minute $period';
  }

  String _commentTime(WorkspaceTaskComment comment) {
    final date = comment.createdAt;
    if (date == null) return '';
    final local = date.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return _formatClock(date);
  }

  Widget _commentTile(WorkspaceTaskComment comment) {
    final editing = _editingId == comment.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFD8E4EB),
            child: Text(
              _initialsFor(comment),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF556066),
              ),
            ),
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
                                _delete(comment);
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
                        )
                      else
                        const SizedBox(width: 8),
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

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatMonthDay(DateTime date) =>
    '${_months[date.toLocal().month - 1]} ${date.toLocal().day}';
