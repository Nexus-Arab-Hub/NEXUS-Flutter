import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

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
/// Reads data from assets/data/home.json
/// ------------------------------------------------------------
class LocalHomeService implements HomeService {
  @override
  Future<HomeData> fetchHomeData() async {
    try {
      // Simulate network delay
      await Future.delayed(const Duration(seconds: 1));

      final jsonString =
          await rootBundle.loadString('assets/data/home.json');

      final Map<String, dynamic> json =
          jsonDecode(jsonString) as Map<String, dynamic>;

      return HomeData.fromJson(json);
    } catch (e) {
      throw HomeServiceException(
        'Failed to load local mock data.\n$e',
      );
    }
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

      // 1. Fetch user profile for greeting
      String userName = 'Student';
      try {
        final profile = await _userService.getCurrentUser();
        if (profile.displayName.trim().isNotEmpty) {
          userName = profile.displayName.trim();
        } else if (profile.username.trim().isNotEmpty) {
          userName = profile.username.trim();
        }
      } catch (e) {
        debugPrint('HOME: user profile fetch fallback: $e');
      }

      // 2. Fetch enrolled workspaces
      List<WorkspaceModel> workspaces = [];
      try {
        final wsData = await _workspaceService.loadWorkspaces(page: 1, pageSize: 20);
        workspaces = wsData.workspaces;
      } catch (e) {
        debugPrint('HOME: workspaces fetch fallback: $e');
      }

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
                deadlines.add(
                  DeadlineItem(
                    id: t.id,
                    title: t.title.trim().isEmpty ? 'Untitled Task' : t.title,
                    dueDate: t.deadline!,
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
