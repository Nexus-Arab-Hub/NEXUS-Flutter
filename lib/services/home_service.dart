import 'package:flutter/foundation.dart';

import '../models/home_models.dart';
import '../models/task_status.dart';
import '../models/workspace_model.dart';
import '../utils/bounded_concurrency.dart';
import '../utils/user_messages.dart';
import 'token_storage.dart';
import 'user_service.dart';
import 'workspace_service.dart';

/// Thrown by HomeService implementations on any failure so the UI
/// can show a friendly error message.
class HomeServiceException implements Exception {
  final String message;

  HomeServiceException(this.message);

  @override
  String toString() => message;
}

abstract class HomeService {
  Future<HomeData> fetchHomeData();
}

/// ------------------------------------------------------------
/// LOCAL SERVICE (Used while backend is NOT ready)
/// ------------------------------------------------------------
class LocalHomeService implements HomeService {
  @override
  Future<HomeData> fetchHomeData() async {
    return HomeData(
      userName: '',
      avatarUrl: '',
      hasUnreadNotifications: false,
      upcomingDeadlines: const [],
      announcements: const [],
    );
  }
}

/// ------------------------------------------------------------
/// REAL API SERVICE (Aggregator)
/// The backend does not expose a dedicated /home endpoint.
/// Home feed data is aggregated from:
/// - UserService.getCurrentUser() (greeting name)
/// - WorkspaceService.loadWorkspaces() (enrolled workspaces)
/// - WorkspaceService.listTasks() (upcoming deadlines)
/// - WorkspaceService.listAnnouncements() (recent announcements)
/// ------------------------------------------------------------
class ApiHomeService implements HomeService {
  final TokenStorage _tokenStorage;
  final UserService _userService;
  final WorkspaceService _workspaceService;

  ApiHomeService({
    TokenStorage? tokenStorage,
    UserService? userService,
    WorkspaceService? workspaceService,
  })  : _tokenStorage = tokenStorage ?? TokenStorage(),
        _userService = userService ?? UserService(),
        _workspaceService = workspaceService ?? WorkspaceService();

  @override
  Future<HomeData> fetchHomeData() async {
    try {
      final token = await _tokenStorage.getAccessToken();
      if (token == null || token.isEmpty) {
        throw HomeServiceException(
          'Authentication token was not found. Please login again.',
        );
      }

      // 1 + 2. The greeting's profile and the enrolled workspaces don't
      // depend on each other: both requests start together (each keeps
      // its own fallback, as before).
      // The id decides which tasks this user manages (authored) and so
      // never has to hand in.
      var myId = '';
      Future<String> loadUserName() async {
        try {
          final profile = await _userService.getCurrentUser();
          myId = profile.id;
          if (profile.displayName.trim().isNotEmpty) {
            return profile.displayName.trim();
          } else if (profile.username.trim().isNotEmpty) {
            return profile.username.trim();
          }
        } catch (e) {
          debugPrint('HOME: user profile fetch fallback: $e');
        }
        return '';
      }

      Future<List<WorkspaceModel>> loadEnrolledWorkspaces() async {
        try {
          return await _workspaceService.loadAllWorkspaces();
        } catch (e) {
          // Never an empty list: Home would tell the user they have no
          // workspaces and nothing due.
          debugPrint('HOME: workspaces fetch failed: $e');
          throw HomeServiceException(userMessageFor(e));
        }
      }

      final userNameFuture = loadUserName();
      // ignore(): it may fail while the profile is still being awaited; the
      // await below still throws that error.
      final workspacesFuture = loadEnrolledWorkspaces()..ignore();
      final String userName = await userNameFuture;
      final List<WorkspaceModel> workspaces = await workspacesFuture;

      // 3. Concurrently fetch tasks and announcements across workspaces
      final deadlines = <DeadlineItem>[];
      final announcements = <Announcement>[];

      // Tasks with a deadline whose submission state for this user is not
      // in the list response; checked below, before they reach Home.
      final unknownState = <DeadlineItem>[];

      if (workspaces.isNotEmpty) {
        final futures = workspaces.map((ws) async {
          // Fetch tasks for workspace
          try {
            final tasks = await _workspaceService.listAllTasks(ws.id);
            for (final t in tasks) {
              // A task this user already submitted is no longer an
              // upcoming deadline for them.
              if (t.deadline == null || t.isDone) continue;
              // Admins, moderators and the task's author grade it; they
              // don't hand it in, so it is never their deadline. (Home
              // used to list an instructor's own tasks as "due".)
              if (managesTask(t, role: ws.myRole, userId: myId)) continue;
              // Members only ever see published tasks; a draft has no
              // deadline for them.
              if (!t.isDelivered) continue;
              // The task list has no workspace name; take it from the
              // workspace this list belongs to (no extra request).
              final item = DeadlineItem(
                id: t.id,
                title: t.title.trim().isEmpty ? 'Untitled Task' : t.title,
                dueDate: t.deadline!,
                workspaceId: ws.id,
                workspaceName: ws.title.trim(),
                workspace: ws,
                task: t,
              );
              // The list has no submission state: ask for this member's
              // own submission before the task reaches Home.
              if (t.id.isNotEmpty) {
                unknownState.add(item);
              } else {
                deadlines.add(item);
              }
            }
          } catch (e) {
            debugPrint('HOME: tasks for ws ${ws.id} error: $e');
          }

          // Fetch announcements for workspace
          try {
            final annResp = await _workspaceService.listAnnouncements(ws.id, pageSize: 5);
            for (final a in annResp.announcements) {
              announcements.add(
                Announcement(
                  category: ws.title.trim().isNotEmpty ? ws.title : 'ANNOUNCEMENT',
                  title: a.title.trim().isEmpty ? 'Announcement' : a.title,
                  body: a.content,
                  postedAt: a.createdAt ?? DateTime.now(),
                  // Lets Home open it where it was posted.
                  id: a.id,
                  workspaceId: ws.id,
                  workspace: ws,
                ),
              );
            }
          } catch (e) {
            debugPrint('HOME: announcements for ws ${ws.id} error: $e');
          }
        });

        await Future.wait(futures);
      }

      // The task list doesn't say whether this user submitted, so ask for
      // their own submission (a few at a time, across all workspaces).
      // If the answer can't be had, the deadline stays: hiding a task the
      // user still has to do would be worse than showing a finished one.
      await mapWithConcurrency(unknownState, (DeadlineItem item) async {
        try {
          final mine = await _workspaceService.getMySubmission(item.id);
          if (mine != null &&
              (mine.isSubmitted || mine.isGraded || mine.isReturned)) {
            return;
          }
        } catch (e) {
          debugPrint('HOME: submission for task ${item.id} error: $e');
        }
        deadlines.add(item);
      });

      // Sort upcoming deadlines by due date ascending
      deadlines.sort((a, b) => a.dueDate.compareTo(b.dueDate));

      // Sort announcements by posted date descending
      announcements.sort((a, b) => b.postedAt.compareTo(a.postedAt));

      return HomeData(
        userName: userName,
        avatarUrl: '', // CurrentUserAvatar loads photo dynamically from AvatarService/UserService
        hasUnreadNotifications: false,
        upcomingDeadlines: deadlines,
        announcements: announcements,
        workspaces: workspaces,
      );
    } on HomeServiceException {
      rethrow;
    } catch (e) {
      debugPrint('HOME AGGREGATOR ERROR: $e');
      throw HomeServiceException('Could not load home data.');
    }
  }
}
