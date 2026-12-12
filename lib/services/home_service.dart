import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/home_models.dart';
import '../models/task_status.dart';
import '../l10n/l10n.dart';
import '../models/workspace_model.dart';
import '../utils/bounded_concurrency.dart';
import '../utils/user_messages.dart';
import 'app_data_events.dart';
import 'offline_api_cache.dart';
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
  /// Role lookups running at once (one per workspace).
  static const int _roleConcurrency = 4;

  /// How long a looked-up role or "already handed in" answer is reused.
  /// Home refreshes often (resume, tab, every change) and both rarely
  /// change; reusing them saves one request per workspace and one per
  /// submitted task on every refresh.
  static const Duration cacheFor = Duration(minutes: 10);

  final DateTime Function() _clock;
  final Map<String, ({WorkspaceRole role, DateTime at})> _roleCache = {};
  final Map<String, DateTime> _handedInCache = {};

  bool _fresh(DateTime at) => _clock().difference(at) < cacheFor;

  /// Forgets what a local change may have made wrong: a task change (a
  /// submission sent or withdrawn) drops the "handed in" answers; a
  /// workspace or member change drops the roles.
  void forgetCachedState(AppDataChange change) {
    switch (change) {
      case AppDataChange.tasks:
        _handedInCache.clear();
      case AppDataChange.workspaces:
      case AppDataChange.members:
        _roleCache.clear();
      case AppDataChange.announcements:
        break;
    }
  }

  final TokenStorage _tokenStorage;
  final UserService _userService;
  final WorkspaceService _workspaceService;

  ApiHomeService({
    TokenStorage? tokenStorage,
    UserService? userService,
    WorkspaceService? workspaceService,
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        _tokenStorage = tokenStorage ?? TokenStorage(),
        _userService = userService ?? UserService(),
        _workspaceService = workspaceService ?? WorkspaceService();

  @override
  Future<HomeData> fetchHomeData() => _fetchTracked(cachedOnly: false);

  /// [_fetch], noting whether any answer came from the saved copy.
  Future<HomeData> _fetchTracked({required bool cachedOnly}) async {
    final r = await OfflineApiCache.track(() => _fetch(cachedOnly: cachedOnly));
    final savedAt = r.savedAt;
    return savedAt == null ? r.value : r.value.copyWith(savedAt: savedAt);
  }

  /// The last Home this account saw, from what was saved for offline use,
  /// without touching the network: shown at once on a cold start while the
  /// real refresh runs. Throws when nothing was saved.
  Future<HomeData> fetchCachedHomeData() => OfflineApiCache.runCacheOnly(
        () => _fetchTracked(cachedOnly: true),
      );

  Future<HomeData> _fetch({required bool cachedOnly}) async {
    try {
      final token = await _tokenStorage.getAccessToken();
      if (token == null || token.isEmpty) {
        throw HomeServiceException(currentL10n().errorSessionExpired);
      }

      // 1 + 2. The greeting's profile and the enrolled workspaces don't
      // depend on each other: both requests start together (each keeps
      // its own fallback, as before).
      // The id decides which tasks this user manages (authored) and so
      // never has to hand in.
      var myId = '';
      Future<String> loadUserName() async {
        if (cachedOnly) {
          // No network: the name comes from the profile store (Home
          // applies it), the id from the signed-in token.
          myId = await _workspaceService.getCurrentUserId() ?? '';
          return '';
        }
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
      var deadlinesIncomplete = false;

      // The workspace list carries no role (the backend's Workspace has no
      // role field), so every workspace would read as "member" and staff
      // would see their class's tasks as their own deadlines. Ask for the
      // real role, a few at a time, next to the task lists.
      final roles = <String, WorkspaceRole>{};
      var roleSlots = 0;
      final roleWaiters = <Completer<void>>[];
      Future<WorkspaceRole> roleFor(WorkspaceModel ws) async {
        final cached = _roleCache[ws.id];
        if (cached != null && _fresh(cached.at)) return cached.role;
        while (roleSlots >= _roleConcurrency) {
          final waiter = Completer<void>();
          roleWaiters.add(waiter);
          await waiter.future;
        }
        roleSlots++;
        try {
          final role = await _workspaceService.getMyRole(ws.id);
          // A saved (possibly old) answer is not reused as a fresh one.
          if (!cachedOnly) _roleCache[ws.id] = (role: role, at: _clock());
          return role;
        } catch (e) {
          // Unknown: keep what the list said (as before).
          debugPrint('HOME: role for ws ${ws.id} fallback: $e');
          return ws.myRole;
        } finally {
          roleSlots--;
          if (roleWaiters.isNotEmpty) roleWaiters.removeAt(0).complete();
        }
      }

      if (workspaces.isNotEmpty) {
        final futures = workspaces.map((listed) async {
          final roleFuture = roleFor(listed);
          var ws = listed;
          // Fetch tasks for workspace
          try {
            final tasks = await _workspaceService.listAllTasks(ws.id);
            ws = listed.copyWith(myRole: await roleFuture);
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
                title: t.title.trim().isEmpty
                    ? currentL10n().untitledTask
                    : t.title,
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
            deadlinesIncomplete = true;
          }
          ws = listed.copyWith(myRole: await roleFuture);
          roles[ws.id] = ws.myRole;

          // Fetch announcements for workspace
          try {
            final annResp = await _workspaceService.listAnnouncements(ws.id, pageSize: 5);
            for (final a in annResp.announcements) {
              announcements.add(
                Announcement(
                  category: ws.title.trim().isNotEmpty
                      ? ws.title
                      : currentL10n().announcementFallback,
                  title: a.title.trim().isEmpty
                      ? currentL10n().announcementFallback
                      : a.title,
                  body: a.content,
                  // No date: not "just now" at the top, but last.
                  postedAt: a.createdAt ??
                      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
                  postedAtKnown: a.createdAt != null,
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
        final handedInAt = _handedInCache[item.id];
        if (handedInAt != null && _fresh(handedInAt)) return;
        try {
          final mine = await _workspaceService.getMySubmission(item.id);
          if (mine != null &&
              (mine.isSubmitted || mine.isGraded || mine.isReturned)) {
            if (!cachedOnly) _handedInCache[item.id] = _clock();
            return;
          }
        } catch (e) {
          debugPrint('HOME: submission for task ${item.id} error: $e');
        }
        deadlines.add(item);
      });

      // Sort upcoming deadlines by due date ascending
      deadlines.sort((a, b) => a.dueDate.compareTo(b.dueDate));

      // Sort announcements by posted date descending; undated ones last.
      announcements.sort((a, b) {
        if (a.postedAtKnown != b.postedAtKnown) return a.postedAtKnown ? -1 : 1;
        return b.postedAt.compareTo(a.postedAt);
      });

      return HomeData(
        userName: userName,
        avatarUrl: '', // CurrentUserAvatar loads photo dynamically from AvatarService/UserService
        hasUnreadNotifications: false,
        upcomingDeadlines: deadlines,
        announcements: announcements,
        workspaces: [
          for (final ws in workspaces)
            roles.containsKey(ws.id) ? ws.copyWith(myRole: roles[ws.id]) : ws,
        ],
        deadlinesIncomplete: deadlinesIncomplete,
      );
    } on HomeServiceException {
      rethrow;
    } catch (e) {
      debugPrint('HOME AGGREGATOR ERROR: $e');
      throw HomeServiceException(currentL10n().couldNotLoadHome);
    }
  }
}
