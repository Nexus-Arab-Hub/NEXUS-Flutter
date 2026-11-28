import 'dart:async';

import 'package:http/http.dart' as http;

/// Kinds of server-side data the app changed itself.
enum AppDataChange { workspaces, tasks, announcements, members }

/// In-process notifications that data shown elsewhere (e.g. Home) changed.
///
/// The backend publishes workspace events only to Kafka — nothing reaches
/// the app in real time — so screens cannot learn about changes from the
/// server. This bus covers changes made from THIS app; changes made by other
/// users are picked up by Home's resume / tab / pull-to-refresh triggers.
class AppDataEvents {
  AppDataEvents._();

  static final StreamController<AppDataChange> _changes =
      StreamController<AppDataChange>.broadcast();

  static Stream<AppDataChange> get changes => _changes.stream;

  static void notify(AppDataChange change) => _changes.add(change);

  /// Maps a successful mutating request on the REST API to the data it
  /// changed, or null when it doesn't affect aggregated views (comments,
  /// members, grading, uploads, searches, ...). The user's own submission
  /// counts as a task change: Home hides deadlines already submitted.
  ///
  /// Paths follow the api-gateway routes:
  ///   POST /workspaces, /workspaces/join, /workspaces/{id}/{archive,restore,leave}
  ///   PUT|DELETE /workspaces/{id}
  ///   POST /workspaces/{id}/tasks, POST|PUT|DELETE /tasks/{id}
  ///   POST /tasks/{id}/submissions, PUT|DELETE /submissions/{id}
  ///   POST /workspaces/{id}/announcements,
  ///   PUT|DELETE /announcements/{id}, POST /announcements/{id}/pin
  static AppDataChange? classifyMutation(String method, Uri url) {
    final verb = method.toUpperCase();
    if (verb == 'GET' || verb == 'HEAD' || verb == 'OPTIONS') return null;

    final segments = url.pathSegments.where((s) => s.isNotEmpty).toList();
    final apiIndex = segments.indexOf('v1');
    if (apiIndex < 0) return null;
    final path = segments.sublist(apiIndex + 1);
    if (path.isEmpty) return null;

    switch (path.first) {
      case 'workspaces':
        if (path.length == 1) return AppDataChange.workspaces; // create
        if (path.length == 2) return AppDataChange.workspaces; // join / {id}
        if (path.length == 3) {
          switch (path[2]) {
            case 'archive':
            case 'restore':
            case 'leave':
              return AppDataChange.workspaces;
            case 'tasks':
              return AppDataChange.tasks;
            case 'announcements':
              return AppDataChange.announcements;
            case 'members':
              return AppDataChange.members;
          }
        }
        // Role changes and removals: /workspaces/{id}/members/{user}...
        if (path.length > 3 && path[2] == 'members') {
          return AppDataChange.members;
        }
        return null;
      case 'tasks':
        // /tasks/{id} (publish / update / delete) and the user's own
        // submission; not comments.
        if (path.length == 2) return AppDataChange.tasks;
        if (path.length == 3 && path[2] == 'submissions') {
          return AppDataChange.tasks;
        }
        return null;
      case 'submissions':
        // Editing or withdrawing a submission; not grading.
        return path.length == 2 ? AppDataChange.tasks : null;
      case 'announcements':
        if (path.length == 2) return AppDataChange.announcements;
        if (path.length == 3 && path[2] == 'pin') {
          return AppDataChange.announcements;
        }
        return null;
    }
    return null;
  }
}

/// Emits [AppDataEvents] after successful (2xx) mutating requests.
class ChangeNotifyingClient extends http.BaseClient {
  ChangeNotifyingClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final change = AppDataEvents.classifyMutation(request.method, request.url);
      if (change != null) AppDataEvents.notify(change);
    }
    return response;
  }

  @override
  void close() => _inner.close();
}
