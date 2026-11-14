import 'package:flutter/foundation.dart';

import '../models/home_models.dart';
import '../models/workspace_model.dart';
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
      userName: 'Student',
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
      Future<String> loadUserName() async {
        try {
          final profile = await _userService.getCurrentUser();
          if (profile.displayName.trim().isNotEmpty) {
            return profile.displayName.trim();
          } else if (profile.username.trim().isNotEmpty) {
            return profile.username.trim();
          }
        } catch (e) {
          debugPrint('HOME: user profile fetch fallback: $e');
        }
        return 'Student';
      }

      Future<List<WorkspaceModel>> loadEnrolledWorkspaces() async {
        try {
          final wsData =
              await _workspaceService.loadWorkspaces(page: 1, pageSize: 20);
          return wsData.workspaces;
        } catch (e) {
          debugPrint('HOME: workspaces fetch fallback: $e');
          return [];
        }
      }

      final userNameFuture = loadUserName();
      final workspacesFuture = loadEnrolledWorkspaces();
      final String userName = await userNameFuture;
      final List<WorkspaceModel> workspaces = await workspacesFuture;

      // 3. Concurrently fetch tasks and announcements across workspaces
      final deadlines = <DeadlineItem>[];
      final announcements = <Announcement>[];

      if (workspaces.isNotEmpty) {
        final futures = workspaces.map((ws) async {
          // Fetch tasks for workspace
          try {
            final tasks = await _workspaceService.listTasks(ws.id, pageSize: 10);
            for (final t in tasks) {
              if (t.deadline != null) {
                // The task list has no workspace name; take it from the
                // workspace this list belongs to (no extra request).
                deadlines.add(
                  DeadlineItem(
                    id: t.id,
                    title: t.title.trim().isEmpty ? 'Untitled Task' : t.title,
                    dueDate: t.deadline!,
                    workspaceId: ws.id,
                    workspaceName: ws.title.trim(),
                    workspace: ws,
                    task: t,
                  ),
                );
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
                ),
              );
            }
          } catch (e) {
            debugPrint('HOME: announcements for ws ${ws.id} error: $e');
          }
        });

        await Future.wait(futures);
      }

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
      );
    } on HomeServiceException {
      rethrow;
    } catch (e) {
      debugPrint('HOME AGGREGATOR ERROR: $e');
      throw HomeServiceException('Could not load home data.');
    }
  }
}
