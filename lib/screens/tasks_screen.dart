import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/new_task_sheet.dart';
import 'member_submission_management_screen.dart';
import 'submission_management_screen.dart';
import 'task_details_screen.dart';

/// Filter tabs for the Tasks page. Each is mutually exclusive (a single
/// active chip at a time), local UI state only — no API request.
enum _TasksTab { all, todo, delivered }

/// Workspace Tasks page.
///
/// Role-aware (per the Workspace Service documentation):
///   - ADMIN / MODERATOR (staff): see ALL tasks incl. drafts; can create,
///     deliver, and delete tasks.
///   - MEMBER: only sees PUBLISHED/delivered tasks (drafts are hidden);
///     has no create/deliver/delete controls.
///
/// This is Flutter-only (no backend): tasks come from a local mock list.
class TasksScreen extends StatefulWidget {
  /// The workspace this task page belongs to. Used for title context, the
  /// role (myRole) drives which controls are shown, and the task list is
  /// local mock data until a real endpoint exists.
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
  static const List<String> _labels = ['All Tasks', 'To Do', 'Delivered'];

  _TasksTab _tab = _TasksTab.all;

  late final List<WorkspaceTask> _tasks;

  bool _hasMore = true;

  /// Normal comments, keyed by task id. Stored locally (Flutter-only mock);
  /// when wired, this maps to GET/POST /api/v1/tasks/{id}/comments.
  final Map<String, List<_TaskComment>> _comments = {};

  /// Own controller so we can pin the list to the top when switching tabs,
  /// preventing the "content jumps down" problem.
  final ScrollController _scrollController = ScrollController();

  /// Caller's role in this workspace (reused from the existing model).
  WorkspaceRole get _role => widget.workspace.myRole;

  /// ADMIN or MODERATOR — can see drafts and manage tasks.
  bool get _isStaff => _role.isStaff;

  /// Regular member — sees published tasks only, no task management.
  bool get _isMember => !_isStaff;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();

    _tasks = <WorkspaceTask>[
      // Draft, due TODAY → highlighted variant (staff only)
      WorkspaceTask(
        id: 'task-1',
        workspaceId: widget.workspace.id,
        title: 'Q3 Financial Report Analysis',
        description:
            'Compile data from all regional offices and prepare the preliminary '
            'slide deck for the board meeting.',
        createdBy: '',
        deadline: DateTime(now.year, now.month, now.day, 23, 59),
        points: 150,
        visibility: 'PUBLIC',
        isDelivered: false,
      ),
      // Draft, due today → highlighted variant (staff only)
      WorkspaceTask(
        id: 'task-2',
        workspaceId: widget.workspace.id,
        title: 'Midterm Study Guide',
        description:
            'Outline the topics covered in modules 1–6 and draft a practice set '
            'for the midterm review session.',
        createdBy: '',
        deadline: DateTime(now.year, now.month, now.day, 21, 0),
        points: 100,
        visibility: 'PUBLIC',
        isDelivered: false,
      ),
      // Draft, due later → standard variant (staff only)
      WorkspaceTask(
        id: 'task-3',
        workspaceId: widget.workspace.id,
        title: 'Update Brand Guidelines',
        description:
            'Incorporate new Nexus Red color values and typography scale into '
            'the central Figma library.',
        createdBy: '',
        deadline: DateTime(2026, 10, 24),
        points: 50,
        visibility: 'PRIVATE',
        isDelivered: false,
      ),
      // Draft, due later → standard variant (staff only)
      WorkspaceTask(
        id: 'task-4',
        workspaceId: widget.workspace.id,
        title: 'QA Regression Suite',
        description:
            'Automate the core login and submission flows and run a full smoke '
            'test before the release.',
        createdBy: '',
        deadline: DateTime(2026, 11, 5),
        points: 75,
        visibility: 'PUBLIC',
        isDelivered: false,
      ),
      // Delivered (visible to everyone)
      WorkspaceTask(
        id: 'task-5',
        workspaceId: widget.workspace.id,
        title: 'Initial User Research Synthesis',
        description: '',
        createdBy: '',
        deadline: null,
        points: 0,
        visibility: 'PUBLIC',
        isDelivered: true,
        submitted: true,
        submissionStatus: 'GRADED',
        deliveredAt: DateTime(2026, 10, 18),
      ),
      // Delivered (visible to everyone)
      WorkspaceTask(
        id: 'task-6',
        workspaceId: widget.workspace.id,
        title: 'Sprint Retro Notes',
        description: '',
        createdBy: '',
        deadline: null,
        points: 0,
        visibility: 'PUBLIC',
        isDelivered: true,
        submitted: true,
        submissionStatus: 'GRADED',
        deliveredAt: DateTime(2026, 9, 30),
      ),
      // Delivered, NOT yet submitted, future deadline → lets a member test the
      // submit flow (POST /tasks/{id}/submissions) + update (PUT /submissions/{id}).
      WorkspaceTask(
        id: 'task-7',
        workspaceId: widget.workspace.id,
        title: 'Designing the Landing Page',
        description:
            'Design a responsive landing page concept and hand off the Figma '
            'prototype and tokens.',
        createdBy: '',
        deadline: now.add(const Duration(days: 5)),
        points: 100,
        visibility: 'PUBLIC',
        isDelivered: true,
        deliveredAt: DateTime.now(),
      ),
      // Delivered, ALREADY SUBMITTED, NOT graded, future deadline → member can
      // RESUBMIT / update (PUT /submissions/{id}).
      WorkspaceTask(
        id: 'task-8',
        workspaceId: widget.workspace.id,
        title: 'Database Design Proposal',
        description:
            'Propose a normalized schema and an ER diagram for the library '
            'management domain.',
        createdBy: '',
        deadline: now.add(const Duration(days: 3)),
        points: 80,
        visibility: 'PUBLIC',
        isDelivered: true,
        submitted: true,
        submissionStatus: 'SUBMITTED',
        deliveredAt: now.subtract(const Duration(days: 1)),
      ),
    ];
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
        return source.where((t) => !t.isDone).toList();
      case _TasksTab.delivered:
        return source.where((t) => t.isDelivered).toList();
    }
  }

  // ---------------------------------------------------------------------------
  // Actions (staff only where the docs require it)
  // ---------------------------------------------------------------------------

  Future<void> _openNewTask() async {
    if (!_isStaff) return;

    final result = await showModalBottomSheet<NewTaskResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const NewTaskSheet(),
    );

    if (result == null || !mounted) return;

    final task = WorkspaceTask(
      id: 'task-local-${DateTime.now().millisecondsSinceEpoch}',
      workspaceId: widget.workspace.id,
      title: result.title,
      description: result.description,
      createdBy: '',
      deadline: result.deadline,
      points: result.points,
      visibility: result.visibility,
      isDelivered: false,
    );

    setState(() {
      _tasks.insert(0, task);
      _tab = _TasksTab.all;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }

    _showMessage('Task created.');
  }

  void _deliver(_TaskCardAction action, WorkspaceTask task) {
    if (!_isStaff) return;

    switch (action) {
      case _TaskCardAction.deliver:
        setState(() {
          final index = _tasks.indexWhere((t) => t.id == task.id);
          if (index != -1) {
            _tasks[index] = _tasks[index].copyWith(
              isDelivered: true,
              deliveredAt: DateTime.now(),
            );
          }
        });
        _showMessage('Task delivered to members.');
        break;
      case _TaskCardAction.delete:
        setState(() {
          _tasks.removeWhere((t) => t.id == task.id);
        });
        _showMessage('Task deleted.');
        break;
    }
  }

  void _loadMore() {
    setState(() {
      _hasMore = false;
    });
    _showMessage('You\'ve reached the end — no more tasks.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Task navigation (details vs submission management)
  // ---------------------------------------------------------------------------

  /// Entry point when a task card is tapped.
  ///
  /// Scenarios (per the api.yml / Workspace Service documentation):
  ///   - Staff (ADMIN / MODERATOR) + task NOT delivered → Task Details,
  ///     which shows the **Deliver Task** action. No redirect happens before
  ///     the task is actually delivered.
  ///   - Staff (ADMIN / MODERATOR) + task already **delivered** → the
  ///     Submission Management page to review / grade all students' work.
  ///   - MEMBER + delivered task → the member's own Submission Management page
  ///     (submit, view, update before the deadline; read-only after).
  Future<void> _openTask(WorkspaceTask task) async {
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
    if (!_isStaff) {
      await _openMemberSubmission(task);
      return;
    }
    await _openTaskDetails(task);
  }

  /// Open the member's own submission page and sync the task's submission
  /// state (submitted / SUBMITTED) when the member submits or updates.
  Future<void> _openMemberSubmission(WorkspaceTask task) async {
    final result = await Navigator.push<MemberSubmissionResult>(
      context,
      MaterialPageRoute(
        builder: (context) => MemberSubmissionManagementScreen(
          workspace: widget.workspace,
          task: task,
        ),
      ),
    );

    if (!mounted || result == null || !result.changed) return;

    setState(() {
      final index = _tasks.indexWhere((t) => t.id == task.id);
      if (index != -1) {
        _tasks[index] = _tasks[index].copyWith(
          submitted: true,
          submissionStatus: result.status,
        );
      }
    });
  }

  /// Open the Task Details page. For staff, delivering from there moves the
  /// task into the Delivered section; for members, submitting records a note.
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

    if (!mounted || result == null) return;

    if (result.delivered) {
      setState(() {
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index != -1) {
          _tasks[index] = _tasks[index].copyWith(
            isDelivered: true,
            deliveredAt: DateTime.now(),
          );
        }
      });
      _showMessage('Task delivered to members.');
    } else if (!_isStaff && result.note != null && result.note!.isNotEmpty) {
      _showMessage('Submission sent with your note.');
    }
  }

  // ---------------------------------------------------------------------------
  // Comments (kept on the main Tasks page, underneath each task)
  // ---------------------------------------------------------------------------

  List<_TaskComment> _commentsFor(WorkspaceTask task) =>
      _comments[task.id] ?? const [];

  Future<void> _openComments(WorkspaceTask task) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _CommentsSheet(
        task: task,
        comments: _commentsFor(task),
        isStaff: _isStaff,
        onAdd: (text) {
          setState(() {
            _comments.putIfAbsent(task.id, () => []).add(
                  _TaskComment(
                    author: _isStaff ? 'Staff' : 'You',
                    text: text,
                    isMine: true,
                  ),
                );
          });
        },
        onDelete: (comment) {
          setState(() {
            _comments[task.id]?.removeWhere((c) => c == comment);
          });
          _showMessage('Comment deleted.');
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
            Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/images/logo.jpeg',
                height: 30,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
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
          _headerCard(),
          const SizedBox(height: 18),
          _filterChips(),
          const SizedBox(height: 0),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _headerCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D262E).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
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
                    color: const Color(0xFF838786).withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          // "New Task" is create → ADMIN / MODERATOR only.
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
          // MEMBER sees the third tab as "Submit"; staff keep "Delivered".
          final label =
              index == 2 && !_isStaff ? 'Submit' : _labels[index];
          return GestureDetector(
            onTap: () => setState(() => _tab = tab),
            child: Container(
              margin: const EdgeInsets.only(right: 28),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF7D0418)
                    : const Color(0xFFD8E4EB),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color:
                      isSelected ? Colors.white : const Color(0xFF556066),
                  fontWeight:
                      isSelected ? FontWeight.bold : FontWeight.w500,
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
    final tasks = _visibleTasks;

    if (tasks.isEmpty) {
      return _emptyState(_tab);
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        for (final task in tasks)
          _TaskCard(
            task: task,
            isStaff: _isStaff,
            commentCount: _commentsFor(task).length,
            onOpen: () => _openTask(task),
            onComment: () => _openComments(task),
            onDeliver: (action) => _deliver(action, task),
          ),
        const SizedBox(height: 18),
        _loadMoreButton(),
      ],
    );
  }

  Widget _loadMoreButton() {
    if (!_hasMore) return const SizedBox.shrink();

    return Center(
      child: OutlinedButton(
        onPressed: _loadMore,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF7D0418),
          side: const BorderSide(color: Color(0xFFC9CDD1)),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          shape: const StadiumBorder(),
          textStyle:
              const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        child: const Text('Load More Tasks'),
      ),
    );
  }

  Widget _emptyState(_TasksTab tab) {
    final String heading;
    final String copy;
    switch (tab) {
      case _TasksTab.todo:
        heading = 'All caught up';
        copy = _isStaff
            ? 'No tasks are pending. Enjoy the calm.'
            : 'No pending tasks for you right now.';
        break;
      case _TasksTab.delivered:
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
            // Creation button is staff-only.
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

enum _TaskCardAction { deliver, delete }

class _TaskCard extends StatelessWidget {
  final WorkspaceTask task;

  /// Whether the viewer is staff (ADMIN/MODERATOR) — governs the 3-dot menu.
  final bool isStaff;

  /// Number of normal comments attached to this task (shown on the card).
  final int commentCount;

  /// Opens the Task Details page.
  final VoidCallback onOpen;

  /// Opens the comments bottom sheet (view / add comments).
  final VoidCallback onComment;

  final void Function(_TaskCardAction) onDeliver;

  const _TaskCard({
    required this.task,
    required this.isStaff,
    required this.commentCount,
    required this.onOpen,
    required this.onComment,
    required this.onDeliver,
  });

  bool get _isDelivered => task.isDelivered;

  bool get _isDueToday =>
      !_isDelivered &&
      task.deadline != null &&
      _isSameDay(task.deadline!, DateTime.now());

  @override
  Widget build(BuildContext context) {
    final Widget card = _isDelivered
        ? _deliveredCard()
        : (_isDueToday ? _highlightedCard() : _standardCard());

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The whole card is tappable → opens the Task Details page.
          GestureDetector(
            onTap: onOpen,
            child: card,
          ),
          const SizedBox(height: 8),
          _commentBar(),
        ],
      ),
    );
  }

  /// Normal comments live on the main Tasks page, under each task.
  Widget _commentBar() {
    return InkWell(
      onTap: onComment,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            const Icon(Icons.chat_bubble_outline_rounded,
                size: 18, color: Color(0xFF556066)),
            const SizedBox(width: 8),
            Text(
              commentCount == 0 ? 'Add Comment' : 'Comments ($commentCount)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: commentCount == 0
                    ? const Color(0xFF556066)
                    : const Color(0xFF7D0418),
              ),
            ),
            if (commentCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF7D0418).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$commentCount',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF7D0418),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Staff badge is always "Delivered". For members it reflects the member's
  /// actual submission state so the Tasks list stays in sync with the
  /// Submission page: not submitted → "Submit"; submitted → "Submitted";
  /// graded → "Graded".
  String _statusText() {
    if (isStaff) return 'Delivered';
    if (task.submissionStatus.toUpperCase() == 'GRADED') return 'Graded';
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return 'Submitted';
    }
    return 'Submit';
  }

  /// The icon shown next to the status badge, matching the text.
  IconData _statusIcon() {
    if (isStaff) return Icons.check_circle_rounded;
    if (task.submissionStatus.toUpperCase() == 'GRADED') {
      return Icons.check_circle_outline_rounded;
    }
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return Icons.schedule_rounded;
    }
    return Icons.check_circle_rounded;
  }

  Color _statusIconColor() {
    if (isStaff) return const Color(0xFF7D0418);
    if (task.submissionStatus.toUpperCase() == 'GRADED') {
      return const Color(0xFF2E7D32);
    }
    if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
      return const Color(0xFF556066);
    }
    return const Color(0xFF7D0418);
  }

  Widget _deliveredCard() {
    return _baseCard(
      color: const Color(0xFFF4F3F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFE9E8EB)),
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
        ],
      ),
    );
  }

  String _deliveredText() {
    if (!isStaff) {
      if (task.submissionStatus.toUpperCase() == 'GRADED') {
        return 'Graded — ${task.submitted ? 'view your feedback' : 'feedback available'}';
      }
      if (task.submitted || task.submissionStatus.toUpperCase() == 'SUBMITTED') {
        return 'Submitted — ${task.deliveredAt != null ? _formatMonthDay(task.deliveredAt!) : 'awaiting feedback'}';
      }
      return 'Not submitted yet';
    }
    if (task.deliveredAt != null) {
      return 'Completed ${_formatMonthDay(task.deliveredAt!)}';
    }
    return 'Completed';
  }

  Widget _highlightedCard() {
    return _baseCard(
      color: const Color(0xFFD8E4EB),
      leftBar: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFCDDDE6)),
              const SizedBox(width: 8),
              _badge(
                text: 'Draft',
                foreground: const Color(0xFF556066),
                background: const Color(0xFFCDDDE6),
              ),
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
        ],
      ),
    );
  }

  Widget _standardCard() {
    return _baseCard(
      color: const Color(0xFFEEEDEF),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _visibilityBadge(background: const Color(0xFFE3E2E5)),
              const SizedBox(width: 8),
              _badge(
                text: 'Draft',
                foreground: const Color(0xFF556066),
                background: const Color(0xFFE3E2E5),
              ),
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
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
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

  /// Staff get a working menu (deliver / delete). For a MEMBER the three-dot
  /// menu is entirely hidden (no actions are available to them).
  Widget _menuButton() {
    if (!isStaff) {
      return const SizedBox.shrink();
    }

    final items = <PopupMenuEntry<_TaskCardAction>>[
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
      onSelected: onDeliver,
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

/// A normal task comment. Backend mapping: GET/POST /api/v1/tasks/{id}/comments.
class _TaskComment {
  final String author;
  final String text;
  final bool isMine;

  const _TaskComment({
    required this.author,
    required this.text,
    required this.isMine,
  });
}

/// Bottom sheet used to view & add comments on a task.
class _CommentsSheet extends StatefulWidget {
  final WorkspaceTask task;
  final List<_TaskComment> comments;
  final bool isStaff;
  final void Function(String text) onAdd;
  final void Function(_TaskComment comment) onDelete;

  const _CommentsSheet({
    required this.task,
    required this.comments,
    required this.isStaff,
    required this.onAdd,
    required this.onDelete,
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onAdd(text);
    setState(() {
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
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
            // Drag handle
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
                  Expanded(
                    child: Text(
                      'Comments',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                  ),
                  Text(
                    '${widget.comments.length}',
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
                  style: const TextStyle(fontSize: 13, color: Color(0xFF838786)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: widget.comments.isEmpty
                  ? _emptyComments()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      itemCount: widget.comments.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final comment = widget.comments[index];
                        return _commentTile(comment);
                      },
                    ),
            ),
            // Input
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
                      onPressed: _add,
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
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.chat_bubble_outline_rounded,
              size: 34, color: Color(0xFFC7CBD0)),
          const SizedBox(height: 12),
          const Text(
            'No comments yet',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Be the first to start the conversation.',
            style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
          ),
        ],
      ),
    );
  }

  Widget _commentTile(_TaskComment comment) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E7EB)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFF7D0418),
            child: Text(
              comment.author.isEmpty ? '?' : comment.author[0].toUpperCase(),
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  comment.author,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  comment.text,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF343D46),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          // Everyone can delete their own comment; staff can delete any.
          if (comment.isMine || widget.isStaff)
            InkWell(
              onTap: () => widget.onDelete(comment),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.delete_outline_rounded,
                    size: 18, color: Color(0xFFB42335)),
              ),
            ),
        ],
      ),
    );
  }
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

String _formatMonthDay(DateTime date) => '${_months[date.month - 1]} ${date.day}';
