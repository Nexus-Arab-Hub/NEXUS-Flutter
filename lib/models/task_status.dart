import 'workspace_model.dart';

/// The one status vocabulary for tasks, used by Home, Notifications, the
/// workspace overview, the task list and task details. Before, the same
/// task read "1 due this week" (Home), "0 due soon" (Notifications),
/// "1 open" (overview) and "Delivered" + "Published" (task card).
enum TaskStage {
  // What a workspace admin/moderator (or the task's author) sees.
  draft,
  published,
  closed,

  // What a member sees for their own work.
  todo,
  dueSoon,
  overdue,
  submitted,
  graded,
  returned,
}

/// How far ahead a deadline counts as "due soon" everywhere.
const Duration kDueSoonWindow = Duration(days: 7);

/// Whether [userId] manages [task] in [role]'s workspace: admins and
/// moderators run the workspace, and the author owns the task. Managers
/// grade a task; they don't hand it in, so it is never their deadline.
bool managesTask(
  WorkspaceTask task, {
  required WorkspaceRole role,
  required String userId,
}) {
  if (role == WorkspaceRole.admin || role == WorkspaceRole.moderator) {
    return true;
  }
  return userId.isNotEmpty && task.createdBy == userId;
}

TaskStage taskStage(
  WorkspaceTask task, {
  required bool manager,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final deadline = task.deadline?.toLocal();
  if (manager) {
    if (!task.isDelivered) return TaskStage.draft;
    if (deadline != null && deadline.isBefore(at)) return TaskStage.closed;
    return TaskStage.published;
  }
  final status = task.submissionStatus.toUpperCase();
  if (status == 'GRADED') return TaskStage.graded;
  if (status == 'RETURNED') return TaskStage.returned;
  if (task.isDone) return TaskStage.submitted;
  return deadlineStage(deadline, now: at);
}

/// Stage of a member's unfinished task with [deadline].
TaskStage deadlineStage(DateTime? deadline, {DateTime? now}) {
  final at = now ?? DateTime.now();
  if (deadline == null) return TaskStage.todo;
  if (deadline.isBefore(at)) return TaskStage.overdue;
  if (deadline.isBefore(at.add(kDueSoonWindow))) return TaskStage.dueSoon;
  return TaskStage.todo;
}

/// Counts of a member's open deadlines, computed one way for every screen.
class DeadlineCounts {
  const DeadlineCounts({required this.overdue, required this.dueSoon, required this.later});

  final int overdue;
  final int dueSoon;
  final int later;

  int get open => overdue + dueSoon + later;

  static DeadlineCounts of(Iterable<DateTime> deadlines, {DateTime? now}) {
    var overdue = 0, dueSoon = 0, later = 0;
    for (final d in deadlines) {
      switch (deadlineStage(d, now: now)) {
        case TaskStage.overdue:
          overdue++;
        case TaskStage.dueSoon:
          dueSoon++;
        default:
          later++;
      }
    }
    return DeadlineCounts(overdue: overdue, dueSoon: dueSoon, later: later);
  }
}

/// Sections of a member's task list, as in Google Classroom's to-do.
enum TaskGroup { overdue, next7Days, later, noDueDate, done }

TaskGroup memberTaskGroup(WorkspaceTask task, {DateTime? now}) {
  switch (taskStage(task, manager: false, now: now)) {
    case TaskStage.submitted:
    case TaskStage.graded:
    case TaskStage.returned:
      return TaskGroup.done;
    case TaskStage.overdue:
      return TaskGroup.overdue;
    case TaskStage.dueSoon:
      return TaskGroup.next7Days;
    default:
      return task.deadline == null ? TaskGroup.noDueDate : TaskGroup.later;
  }
}

/// [tasks] in [TaskGroup] order, empty sections left out. Open work is
/// soonest deadline first; overdue and done are latest deadline first (the
/// one just missed or just handed in on top); no-due keeps list order.
List<(TaskGroup, List<WorkspaceTask>)> groupMemberTasks(
  Iterable<WorkspaceTask> tasks, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final byGroup = <TaskGroup, List<WorkspaceTask>>{};
  for (final t in tasks) {
    byGroup.putIfAbsent(memberTaskGroup(t, now: at), () => []).add(t);
  }
  int soonest(WorkspaceTask a, WorkspaceTask b) {
    final da = a.deadline, db = b.deadline;
    if (da == null || db == null) return (da == null ? 1 : 0) - (db == null ? 1 : 0);
    return da.compareTo(db);
  }

  return [
    for (final g in TaskGroup.values)
      if (byGroup[g] case final list?)
        (
          g,
          switch (g) {
            TaskGroup.next7Days || TaskGroup.later => list..sort(soonest),
            TaskGroup.overdue || TaskGroup.done =>
              list..sort((a, b) => soonest(b, a)),
            TaskGroup.noDueDate => list,
          },
        ),
  ];
}
