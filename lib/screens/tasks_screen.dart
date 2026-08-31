import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/new_task_sheet.dart';

/// Filter tabs for the Tasks page. Each is mutually exclusive (a single
/// active chip at a time), local UI state only — no API request.
enum _TasksTab { all, todo, delivered }

/// Workspace Tasks page.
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
  static const List<String> _labels = ['All Tasks', 'To Do', 'Delivered'];

  _TasksTab _tab = _TasksTab.all;

  late final List<WorkspaceTask> _tasks;

  bool _hasMore = true;

  /// Own controller so we can pin the list to the top when switching tabs,
  /// preventing the "content jumps down" problem.
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();

    _tasks = <WorkspaceTask>[
      // Draft, due TODAY → highlighted variant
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
      // Draft, due today → highlighted variant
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
      // Draft, due later → standard variant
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
      // Draft, due later → standard variant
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
      // Delivered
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
      // Delivered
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
    ];
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<WorkspaceTask> get _visibleTasks {
    switch (_tab) {
      case _TasksTab.todo:
        return _tasks.where((t) => !t.isDelivered).toList();
      case _TasksTab.delivered:
        return _tasks.where((t) => t.isDelivered).toList();
      case _TasksTab.all:
        return List<WorkspaceTask>.from(_tasks);
    }
  }

  /// Switch filter AND pin the list to the top so the first card always sits
  /// directly under the chips — no leftover scroll offset = no empty gap.
  void _selectTab(_TasksTab tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _openNewTask() async {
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
          // Fixed minimal gap — the list is pinned to the top of this area.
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
                  'Manage workspace deliverables.',
                  style: TextStyle(
                    fontSize: 13,
                    color: const Color(0xFF838786).withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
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
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Filter chips — sizing/spacing matched to WorkspaceScreen.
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
          return GestureDetector(
            onTap: () => _selectTab(tab),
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
                _labels[index],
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
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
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
        copy = 'No tasks are pending. Enjoy the calm.';
        break;
      case _TasksTab.delivered:
        heading = 'Nothing delivered yet';
        copy = 'Tasks you deliver to members will appear here.';
        break;
      case _TasksTab.all:
        heading = 'No tasks yet';
        copy = 'Create your first task to get started.';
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
  final void Function(_TaskCardAction) onDeliver;

  const _TaskCard({required this.task, required this.onDeliver});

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
      child: card,
    );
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
                text: 'Delivered',
                icon: Icons.check_circle_rounded,
                iconColor: const Color(0xFF7D0418),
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

    // Highlighted variant: 4px colored left accent bar. IntrinsicHeight keeps
    // the bar exactly as tall as the card → no collapsed/blank layout.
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
                    errorBuilder: (_, __, ___) => const ColoredBox(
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

  Widget _menuButton() {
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
// Helpers
// ---------------------------------------------------------------------------

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatMonthDay(DateTime date) => '${_months[date.month - 1]} ${date.day}';