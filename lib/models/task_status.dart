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
