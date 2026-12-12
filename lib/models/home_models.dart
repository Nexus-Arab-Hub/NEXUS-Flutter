import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import 'workspace_model.dart';

/// Aggregate payload for the whole Home screen.
/// Matches a single `GET /home` response so the screen can load
/// everything with one request.
class HomeData {
  final String userName;
  final String avatarUrl;
  final bool hasUnreadNotifications;
  
  final List<DeadlineItem> upcomingDeadlines;
  final List<Announcement> announcements;

  /// Every workspace the aggregate loaded. Home's "Your workspaces" strip
  /// reuses it instead of fetching the same list a second time.
  final List<WorkspaceModel> workspaces;

  /// Some workspace's tasks could not be loaded: the deadlines may be
  /// missing some (Home says so rather than "nothing due").
  final bool deadlinesIncomplete;

  /// Not null when some of this came from the copy saved for offline use
  /// (the server could not be reached): when the oldest part was saved.
  final DateTime? savedAt;

  HomeData({
    required this.userName,
    required this.avatarUrl,
    required this.hasUnreadNotifications,
    required this.upcomingDeadlines,
    required this.announcements,
    this.workspaces = const [],
    this.deadlinesIncomplete = false,
    this.savedAt,
  });

  HomeData copyWith({
    String? userName,
    bool? hasUnreadNotifications,
    DateTime? savedAt,
  }) =>
      HomeData(
        userName: userName ?? this.userName,
        avatarUrl: avatarUrl,
        hasUnreadNotifications:
            hasUnreadNotifications ?? this.hasUnreadNotifications,
        upcomingDeadlines: upcomingDeadlines,
        announcements: announcements,
        workspaces: workspaces,
        deadlinesIncomplete: deadlinesIncomplete,
        savedAt: savedAt ?? this.savedAt,
      );

  factory HomeData.fromJson(Map<String, dynamic> json) {
    final nested = json['data'] ?? json['home'];
    final map = nested is Map
        ? Map<String, dynamic>.from(nested)
        : json;

    return HomeData(
      userName: _asString(
            map['userName'] ??
                map['user_name'] ??
                map['display_name'] ??
                map['displayName'],
          ).isEmpty
          ? ''
          : _asString(
              map['userName'] ??
                  map['user_name'] ??
                  map['display_name'] ??
                  map['displayName'],
            ),
      avatarUrl: _asString(
        map['avatarUrl'] ?? map['avatar_url'],
      ),
      hasUnreadNotifications: map['hasUnreadNotifications'] == true ||
          map['has_unread_notifications'] == true,

      upcomingDeadlines: _asMapList(
        map['upcomingDeadlines'] ?? map['upcoming_deadlines'],
      ).map(DeadlineItem.fromJson).toList(),
      announcements: _asMapList(
        map['announcements'],
      ).map(Announcement.fromJson).toList(),

    );
  }
}

class StuffItem {
  final String id;
  final String title;
  final String location;
  final DateTime startTime;
  final DateTime endTime;
  final bool isActive;

  StuffItem({
    required this.id,
    required this.title,
    required this.location,
    required this.startTime,
    required this.endTime,
    required this.isActive,
  });

  String get timeRangeLabel => formatTimeRange(startTime, endTime);
  String get startTimeLabel => formatTime(startTime);

  factory StuffItem.fromJson(Map<String, dynamic> json) {
    return StuffItem(
      id: _asString(json['id']),
      title: _asString(json['title']),
      location: _asString(json['location']),
      startTime: _asDateTime(json['startTime'] ?? json['start_time']),
      endTime: _asDateTime(json['endTime'] ?? json['end_time']),
      isActive: json['isActive'] == true || json['is_active'] == true,
    );
  }
}

class DeadlineItem {
  final String id;
  final String title;
  final DateTime dueDate;

  /// The workspace the task belongs to. The task list endpoint
  /// (GET /workspaces/{id}/tasks) carries no workspace name, so Home fills
  /// these from the workspace whose list the task came from.
  final String workspaceId;
  final String workspaceName;

  /// Source objects, kept so tapping the deadline can open the task.
  final WorkspaceModel? workspace;
  final WorkspaceTask? task;

  DeadlineItem({
    required this.id,
    required this.title,
    required this.dueDate,
    this.workspaceId = '',
    this.workspaceName = '',
    this.workspace,
    this.task,
  });

  /// Whether enough identifiers are present to open the task.
  bool get canOpen =>
      id.trim().isNotEmpty && workspaceId.trim().isNotEmpty && workspace != null;

  bool get isUrgent => isDeadlineUrgent(dueDate);
  String get timeRemainingLabel => formatDeadlineRemaining(dueDate);
  String get monthLabel => monthAbbrev(dueDate.month);
  String get dayLabel => dueDate.day.toString();

  factory DeadlineItem.fromJson(Map<String, dynamic> json) {
    return DeadlineItem(
      id: _asString(json['id']),
      title: _asString(json['title']),
      dueDate: _asDateTime(json['dueDate'] ?? json['due_date']),
    );
  }
}

class Announcement {
  final String category;
  final String title;
  final String body;
  final DateTime postedAt;

  /// False when the server gave no date: [postedAt] is then a placeholder,
  /// not shown and sorted after every dated announcement.
  final bool postedAtKnown;

  /// The announcement and the workspace it was posted in, kept so tapping
  /// it on Home can open it in that workspace's announcements.
  final String id;
  final String workspaceId;
  final WorkspaceModel? workspace;

  Announcement({
    required this.category,
    required this.title,
    required this.body,
    required this.postedAt,
    this.postedAtKnown = true,
    this.id = '',
    this.workspaceId = '',
    this.workspace,
  });

  /// Whether enough identifiers are present to open the announcement.
  bool get canOpen =>
      id.trim().isNotEmpty && workspaceId.trim().isNotEmpty && workspace != null;

  String get postedAgoLabel => postedAtKnown ? formatTimeAgo(postedAt) : '';

  factory Announcement.fromJson(Map<String, dynamic> json) {
    final category = _asString(json['category']);
    return Announcement(
      category: category.isEmpty ? currentL10n().announcementFallback : category,
      title: _asString(json['title']),
      body: _asString(json['body']),
      postedAt: _asDateTime(json['postedAt'] ?? json['posted_at']),
    );
  }
}

class CourseSummary {
  final String code;
  final String name;
  final String imageUrl;

  CourseSummary({
    required this.code,
    required this.name,
    required this.imageUrl,
  });

  factory CourseSummary.fromJson(Map<String, dynamic> json) {
    return CourseSummary(
      code: _asString(json['code']),
      name: _asString(json['name']),
      imageUrl: _asString(json['imageUrl'] ?? json['image_url']),
    );
  }
}

String _asString(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

DateTime _asDateTime(dynamic value) {
  if (value is DateTime) return value;
  if (value == null) return DateTime.now();
  return DateTime.tryParse(value.toString()) ?? DateTime.now();
}

List<Map<String, dynamic>> _asMapList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
}
