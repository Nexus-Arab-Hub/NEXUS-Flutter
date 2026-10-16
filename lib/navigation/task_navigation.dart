import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../models/workspace_model.dart';
import '../screens/submission_management_screen.dart';
import '../screens/task_details_screen.dart';
import '../services/workspace_service.dart';

/// Which existing screen opens a task.
enum TaskDestination {
  /// Staff on a delivered task: the grading / submissions screen.
  submissionManagement,

  /// Everyone else (members, staff on a draft): the task details screen,
  /// which carries the member submission flow.
  taskDetails,
}

/// The app's single routing rule for opening a task (used by the workspace
/// Tasks list and Home's Upcoming Deadlines): ADMIN/MODERATOR on a delivered
/// task → SubmissionManagementScreen, otherwise → TaskDetailsScreen.
TaskDestination taskDestinationFor({
  required WorkspaceRole role,
  required bool isDelivered,
}) =>
    role.isStaff && isDelivered
        ? TaskDestination.submissionManagement
        : TaskDestination.taskDetails;

class TaskTargetException implements Exception {
  final String message;

  TaskTargetException(this.message);

  @override
  String toString() => message;
}

/// Everything needed to open one task for the current user.
class ResolvedTaskTarget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;
  final TaskDestination destination;

  const ResolvedTaskTarget({
    required this.workspace,
    required this.task,
    required this.destination,
  });
}

/// Resolves the current user's role in the deadline's workspace
/// (GET /workspaces/{id}/role — the workspace list carries no role) and the
/// task's current state (GET /tasks/{id}). Both calls are authorized by the
/// backend, so a removed member or a deleted task fails here with the
/// server's message instead of opening a broken screen.
Future<ResolvedTaskTarget> resolveTaskTarget(
  WorkspaceService service,
  DeadlineItem deadline,
) async {
  final workspace = deadline.workspace;
  if (!deadline.canOpen || workspace == null) {
    throw TaskTargetException('This task can no longer be opened.');
  }

  try {
    final roleFuture = service.getMyRole(deadline.workspaceId);
    final taskFuture = service.getTask(deadline.id);

    final WorkspaceRole role;
    try {
      role = await roleFuture;
    } catch (_) {
      taskFuture.ignore();
      rethrow;
    }
    final task = await taskFuture;

    if (task.workspaceId.isNotEmpty && task.workspaceId != deadline.workspaceId) {
      throw TaskTargetException('This task no longer belongs to this workspace.');
    }

    return ResolvedTaskTarget(
      workspace: workspace.copyWith(myRole: role),
      task: task,
      destination: taskDestinationFor(
        role: role,
        isDelivered: task.isDelivered,
      ),
    );
  } on TaskTargetException {
    rethrow;
  } on WorkspaceServiceException catch (e) {
    throw TaskTargetException(e.message);
  } catch (_) {
    throw TaskTargetException('Could not open this task. Please try again.');
  }
}

/// Pushes the resolved destination and completes when it is popped.
Future<void> openResolvedTask(BuildContext context, ResolvedTaskTarget target) {
  final Widget screen;
  switch (target.destination) {
    case TaskDestination.submissionManagement:
      screen = SubmissionManagementScreen(
        workspace: target.workspace,
        task: target.task,
      );
    case TaskDestination.taskDetails:
      screen = TaskDetailsScreen(
        workspace: target.workspace,
        task: target.task,
        isStaff: target.workspace.myRole.isStaff,
      );
  }
  return Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => screen),
  );
}
