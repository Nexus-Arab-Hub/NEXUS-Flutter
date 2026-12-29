import 'package:flutter/material.dart';
import '../l10n/l10n.dart';

/// The gateway serializes int64/uint64 (and sometimes double) proto fields
/// as JSON STRINGS (e.g. "size_bytes":"1015452"), and uses snake_case in
/// some responses and camelCase in others. These parsers accept int, num,
/// String, and null — never throw.
int _asInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return 0;
    return int.tryParse(t) ?? (double.tryParse(t)?.toInt() ?? 0);
  }
  return 0;
}

double _asDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return 0;
    return double.tryParse(t) ?? 0;
  }
  return 0;
}

double? _asDoubleOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }
  return null;
}

/// Status of a workspace/task, now the single source of truth for UI color —
/// no color is ever read from the backend/JSON anymore.
enum TaskStatus { active, archived }

/// Caller's membership in a workspace. Comes from
/// GET /api/v1/workspaces/{id}/role or GetWorkspaceResponse.caller_role.
enum WorkspaceRole { admin, moderator, member }

WorkspaceRole parseWorkspaceRole(String? raw) {
  final value = (raw ?? '').toUpperCase();
  if (value.contains('ADMIN')) return WorkspaceRole.admin;
  if (value.contains('MODERAT') || value == 'MOD') {
    return WorkspaceRole.moderator;
  }
  return WorkspaceRole.member;
}

dynamic _roleRaw(Map<String, dynamic> json) {
  final direct = json['role'] ??
      json['member_role'] ??
      json['workspace_role'] ??
      json['my_role'] ??
      json['myRole'] ??
      json['caller_role'] ?? // GetWorkspaceResponse.caller_role
      json['callerRole'];
  if (direct is Map) {
    return direct['role'] ??
        direct['name'] ??
        direct['value'] ??
        direct['type'];
  }
  return direct;
}

extension WorkspaceRoleX on WorkspaceRole {
  bool get isAdmin => this == WorkspaceRole.admin;

  /// ADMIN or MODERATOR — can create tasks / announcements / grade.
  bool get isStaff =>
      this == WorkspaceRole.admin || this == WorkspaceRole.moderator;

  String get apiValue {
    switch (this) {
      case WorkspaceRole.admin:
        return 'ADMIN';
      case WorkspaceRole.moderator:
        return 'MODERATOR';
      case WorkspaceRole.member:
        return 'MEMBER';
    }
  }
}

TaskStatus _parseTaskStatus(String? raw) {
  switch ((raw ?? '').toLowerCase()) {
    case 'archived':
    case 'archive':
      return TaskStatus.archived;
    case 'active':
    default:
      return TaskStatus.active;
  }
}

/// Single source of truth for task/workspace color — derived purely from
/// status on the frontend. Add more cases here if you introduce more
/// statuses later (e.g. TaskStatus.pending).
Color getTaskStatusColor(TaskStatus status) {
  switch (status) {
    case TaskStatus.archived:
      return Colors.green.shade700;
    case TaskStatus.active:
      return const Color(0xFF7D0418);
  }
}

String taskStatusLabel(TaskStatus status) {
  switch (status) {
    case TaskStatus.archived:
      return 'Archived';
    case TaskStatus.active:
      return 'Active';
  }
}

final RegExp _uuidLike = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// True when [value] is a UUID asset id (e.g. cover_image_id) and not
/// an http URL / asset path / local file path. UUID covers must be
/// resolved through getWorkspaceAssetDownload() before display.
bool isAssetIdLike(String value) {
  final text = value.trim();
  if (text.isEmpty) return false;
  if (text.startsWith('http://') || text.startsWith('https://')) return false;
  if (text.startsWith('assets/')) return false;
  return _uuidLike.hasMatch(text);
}

class WorkspaceData {
  final List<WorkspaceModel> workspaces;

  /// The server has more pages (ListWorkspacesResponse.has_more).
  final bool hasMore;

  WorkspaceData({
    required this.workspaces,
    this.hasMore = false,
  });

  factory WorkspaceData.fromJson(Map<String, dynamic> json) {
    dynamic raw = json['workspaces'] ?? json['courses'] ?? json['data'];

    if (raw is Map<String, dynamic>) {
      raw = raw['workspaces'] ?? raw['data'] ?? raw['items'];
    }

    final list = raw is List ? raw : const [];

    return WorkspaceData(
      workspaces: list
          .whereType<Map>()
          .map((e) => WorkspaceModel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore: json['has_more'] == true || json['hasMore'] == true,
    );
  }
}

class WorkspaceModel {
  final String id;
  final String code;
  final String title;
  final String description;
  final String department;
  final String semester;
  final int creditHours;
  final TaskStatus status;
  final String imageUrl;

  final Instructor instructor;
  final Schedule schedule;
  final Badge badge;
  final Footer footer;
  final Grades grades;
  final Attendance attendance;

  final String room;
  final int studentsCount;

  final List<Assignment> assignments;
  final List<Quiz> quizzes;
  final List<Resource> resources;
  final List<WorkspaceAnnouncement> announcements;

  /// GET /api/v1/workspaces/{id}/tasks  →  { "tasks": [ ... ] }
  final List<WorkspaceTask> tasks;

  /// The signed-in user's role in this workspace.
  final WorkspaceRole myRole;

  /// `Workspace.owner_id` — the only user the backend lets delete the
  /// workspace (other ADMINs get 403). Empty when unknown.
  final String ownerId;

  WorkspaceModel({
    required this.id,
    required this.code,
    required this.title,
    required this.description,
    required this.department,
    required this.semester,
    required this.creditHours,
    required this.status,
    required this.imageUrl,
    required this.instructor,
    required this.schedule,
    required this.badge,
    required this.footer,
    required this.grades,
    required this.attendance,
    required this.room,
    required this.studentsCount,
    required this.assignments,
    required this.quizzes,
    required this.resources,
    required this.announcements,
    this.tasks = const [],
    this.myRole = WorkspaceRole.member,
    this.ownerId = '',
  });

  /// True only for the workspace owner; unknown ownership is treated as
  /// "not the owner" (the backend would reject the delete anyway).
  bool isOwnedBy(String? userId) {
    final uid = userId?.trim() ?? '';
    return uid.isNotEmpty && ownerId.isNotEmpty && ownerId == uid;
  }

  /// Color for this workspace's status, computed on the frontend only.
  Color get statusColor => getTaskStatusColor(status);

  /// Human-readable label for this workspace's status.
  String get statusLabel => taskStatusLabel(status);

  /// True when imageUrl is a cover_image_id UUID (needs a download URL
  /// request before it can be displayed).
  bool get hasAssetCover => isAssetIdLike(imageUrl);

  /// Locally-created workspace (from the Create Workspace sheet).
  /// Nested academic fields are empty until a real backend create exists.
  factory WorkspaceModel.created({
    required String title,
    String description = '',
    String imageUrl = '',
    String? joinCode,
  }) {
    return WorkspaceModel(
      id: 'local-${DateTime.now().millisecondsSinceEpoch}',
      code: joinCode ?? '',
      title: title,
      description: description,
      department: '',
      semester: '',
      creditHours: 0,
      status: TaskStatus.active,
      imageUrl: imageUrl,
      instructor: Instructor(
        name: '',
        email: '',
        office: '',
        officeHours: '',
        avatar: '',
      ),
      schedule: Schedule(day: '', startTime: '', endTime: ''),
      badge: Badge(text: ''),
      footer: Footer(type: '', text: ''),
      grades: Grades(overall: 0),
      attendance: Attendance(
        attended: 0,
        totalLectures: 0,
        percentage: 0,
      ),
      room: '',
      studentsCount: 1,
      assignments: const [],
      quizzes: const [],
      resources: const [],
      announcements: const [],
      tasks: const [],
      myRole: WorkspaceRole.admin,
    );
  }

  WorkspaceModel copyWith({
    String? title,
    String? description,
    String? imageUrl,
    TaskStatus? status,
    int? studentsCount,
    WorkspaceRole? myRole,
    String? code,
    List<WorkspaceTask>? tasks,
  }) {
    return WorkspaceModel(
      id: id,
      code: code ?? this.code,
      title: title ?? this.title,
      description: description ?? this.description,
      department: department,
      semester: semester,
      creditHours: creditHours,
      status: status ?? this.status,
      imageUrl: imageUrl ?? this.imageUrl,
      instructor: instructor,
      schedule: schedule,
      badge: badge,
      footer: footer,
      grades: grades,
      attendance: attendance,
      room: room,
      studentsCount: studentsCount ?? this.studentsCount,
      assignments: assignments,
      quizzes: quizzes,
      resources: resources,
      announcements: announcements,
      tasks: tasks ?? this.tasks,
      myRole: myRole ?? this.myRole,
      ownerId: ownerId,
    );
  }

  factory WorkspaceModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? asMap(dynamic value) {
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return Map<String, dynamic>.from(value);
      return null;
    }

    List<T> asList<T>(
      dynamic value,
      T Function(Map<String, dynamic>) parse,
    ) {
      if (value is! List) return const [];
      return value
          .whereType<Map>()
          .map((e) => parse(Map<String, dynamic>.from(e)))
          .toList();
    }

    final instructorJson = asMap(json['instructor']);
    final scheduleJson = asMap(json['schedule']);
    final badgeJson = asMap(json['badge']);
    final footerJson = asMap(json['footer']);
    final gradesJson = asMap(json['grades']);
    final attendanceJson = asMap(json['attendance']);

    final archivedFlag = json['is_archived'] == true ||
        json['isArchived'] == true ||
        json['archived'] == true;

    return WorkspaceModel(
      id: (json['id'] ?? '').toString(),
      code: (json['invite_code'] ??
              json['join_code'] ??
              json['code'] ??
              '')
          .toString(),
      title: (json['name'] ?? json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      department: (json['department'] ?? '').toString(),
      semester: (json['semester'] ?? '').toString(),
      creditHours: _asInt(json['creditHours'] ?? json['credit_hours']),
      status: archivedFlag
          ? TaskStatus.archived
          : _parseTaskStatus(json['status']?.toString()),
      imageUrl: [
        json['cover_url'],
        json['coverUrl'],
        json['imageUrl'],
        json['cover_image_id'],
        json['coverImageId'],
      ].map((value) => value?.toString().trim() ?? '').firstWhere(
            (value) => value.isNotEmpty,
            orElse: () => '',
          ),
      instructor: instructorJson != null
          ? Instructor.fromJson(instructorJson)
          : Instructor(
              name: '',
              email: '',
              office: '',
              officeHours: '',
              avatar: '',
            ),
      schedule: scheduleJson != null
          ? Schedule.fromJson(scheduleJson)
          : Schedule(day: '', startTime: '', endTime: ''),
      badge: badgeJson != null ? Badge.fromJson(badgeJson) : Badge(text: ''),
      footer: footerJson != null
          ? Footer.fromJson(footerJson)
          : Footer(type: '', text: ''),
      grades: gradesJson != null
          ? Grades.fromJson(gradesJson)
          : Grades(overall: 0),
      attendance: attendanceJson != null
          ? Attendance.fromJson(attendanceJson)
          : Attendance(attended: 0, totalLectures: 0, percentage: 0),
      room: (json['room'] ?? '').toString(),
      studentsCount: _asInt(json['members_count'] ??
          json['membersCount'] ??
          json['studentsCount']),
      assignments: asList(json['assignments'], Assignment.fromJson),
      quizzes: asList(json['quizzes'], Quiz.fromJson),
      resources: asList(json['resources'], Resource.fromJson),
      announcements:
          asList(json['announcements'], WorkspaceAnnouncement.fromJson),
      tasks: asList(json['tasks'], WorkspaceTask.fromJson),
      myRole: parseWorkspaceRole(_roleRaw(json)?.toString()),
      ownerId: (json['owner_id'] ?? json['ownerId'] ?? '').toString().trim(),
    );
  }
}

/// One file on a task (`materials[]` on create / update / get).
class WorkspaceTaskMaterial {
  final String assetId;
  final String fileType;
  final String fileName;
  final int sizeBytes;

  const WorkspaceTaskMaterial({
    required this.assetId,
    this.fileType = '',
    this.fileName = '',
    this.sizeBytes = 0,
  });

  Map<String, dynamic> toJson() => {
        'asset_id': assetId,
        'file_type': fileType,
        'file_name': fileName,
        'size_bytes': sizeBytes,
      };

  factory WorkspaceTaskMaterial.fromJson(Map<String, dynamic> json) {
    return WorkspaceTaskMaterial(
      assetId: (json['asset_id'] ?? json['assetId'] ?? json['id'] ?? '')
          .toString(),
      fileType: (json['file_type'] ??
              json['fileType'] ??
              json['mime_type'] ??
              json['mimeType'] ??
              '')
          .toString(),
      fileName: (json['file_name'] ??
              json['fileName'] ??
              json['original_filename'] ??
              json['name'] ??
              '')
          .toString(),
      sizeBytes: _asInt(json['size_bytes'] ??
          json['sizeBytes'] ??
          json['byte_size'] ??
          json['byteSize'] ??
          json['file_size']),
    );
  }
}

List<WorkspaceTaskMaterial> _parseTaskMaterials(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => WorkspaceTaskMaterial.fromJson(Map<String, dynamic>.from(e)))
      .where((m) => m.assetId.isNotEmpty || m.fileName.isNotEmpty)
      .toList();
}

/// One item from GET /api/v1/workspaces/{id}/tasks
/// Response shape: { "tasks": [ WorkspaceTask, ... ], "has_more": false }
class WorkspaceTask {
  // Saved pages can predate a change from staff to member.
  bool visibleToMember({required bool saved}) =>
      isDelivered && (!saved || visibility.toUpperCase() != 'PRIVATE');

  /// Session cache to ensure task deadlines are never lost when an endpoint
  /// omits deadline values or during classroom reload.
  static final Map<String, DateTime> _deadlineCache = {};

  static DateTime? getCachedDeadline(String taskId) => _deadlineCache[taskId];

  static void cacheDeadline(String taskId, DateTime? deadline) {
    if (taskId.isNotEmpty && deadline != null) {
      _deadlineCache[taskId] = deadline;
    }
  }

  static void clearDeadlineCache() {
    _deadlineCache.clear();
  }

  final String id;
  final String workspaceId;
  final String title;
  final String description;
  final String createdBy;
  final DateTime? deadline;
  final int points;
  final String visibility;
  final bool isDelivered;
  final String submissionStatus;
  final bool submitted;
  final int commentsCount;
  final List<WorkspaceTaskMaterial> materials;

  /// LOCAL-ONLY: when this task was delivered/published. Not present in the
  /// API response and never parsed from JSON — it's stamped only when
  /// "Mark as Delivered" is tapped in the UI. Defaults to null.
  final DateTime? deliveredAt;

  WorkspaceTask({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.description,
    required this.createdBy,
    this.deadline,
    required this.points,
    required this.visibility,
    required this.isDelivered,
    this.submissionStatus = '',
    this.submitted = false,
    this.commentsCount = 0,
    this.materials = const [],
    this.deliveredAt,
  });

  /// Member finished this task (submitted, returned, or graded).
  bool get isDone {
    final status = submissionStatus.toUpperCase();
    return submitted ||
        status == 'SUBMITTED' ||
        status == 'GRADED' ||
        status == 'RETURNED';
  }

  WorkspaceTask copyWith({
    String? description,
    DateTime? deadline,
    int? points,
    String? visibility,
    bool? isDelivered,
    bool? submitted,
    String? submissionStatus,
    String? title,
    int? commentsCount,
    List<WorkspaceTaskMaterial>? materials,
    DateTime? deliveredAt,
  }) {
    return WorkspaceTask(
      id: id,
      workspaceId: workspaceId,
      title: title ?? this.title,
      description: description ?? this.description,
      createdBy: createdBy,
      deadline: deadline ?? this.deadline,
      points: points ?? this.points,
      visibility: visibility ?? this.visibility,
      isDelivered: isDelivered ?? this.isDelivered,
      submissionStatus: submissionStatus ?? this.submissionStatus,
      submitted: submitted ?? this.submitted,
      commentsCount: commentsCount ?? this.commentsCount,
      materials: materials ?? this.materials,
      deliveredAt: deliveredAt ?? this.deliveredAt,
    );
  }

  factory WorkspaceTask.fromJson(Map<String, dynamic> json) {
    final nested = json['my_submission'] ?? json['submission'];
    String submissionStatus = (json['status'] ?? '').toString();
    bool submitted = json['submitted'] == true;

    if (nested is Map) {
      submissionStatus =
          (nested['status'] ?? submissionStatus).toString();
      submitted = submitted ||
          nested['status'] != null ||
          nested['submitted_at'] != null;
    }

    DateTime? deadline;
    final taskMap = json['task'] is Map ? Map<String, dynamic>.from(json['task']) : null;
    final rawDeadline = json['deadline'] ??
        json['due_date'] ??
        json['dueDate'] ??
        json['due'] ??
        json['task_deadline'] ??
        json['taskDeadline'] ??
        taskMap?['deadline'] ??
        taskMap?['due_date'] ??
        taskMap?['dueDate'] ??
        taskMap?['due'] ??
        taskMap?['task_deadline'] ??
        taskMap?['taskDeadline'];

    if (rawDeadline != null) {
      if (rawDeadline is DateTime) {
        deadline = rawDeadline.isUtc ? rawDeadline.toLocal() : rawDeadline;
      } else if (rawDeadline is int || rawDeadline is num) {
        final numVal = rawDeadline.toInt();
        if (numVal > 0) {
          if (numVal > 100000000000) {
            deadline = DateTime.fromMillisecondsSinceEpoch(numVal).toLocal();
          } else {
            deadline = DateTime.fromMillisecondsSinceEpoch(numVal * 1000).toLocal();
          }
        }
      } else if (rawDeadline is Map) {
        final sec = rawDeadline['seconds'] ?? rawDeadline['_seconds'];
        if (sec != null) {
          final s = _asInt(sec);
          final n = _asInt(rawDeadline['nanos'] ?? rawDeadline['_nanos']);
          if (s > 0) {
            deadline = DateTime.fromMillisecondsSinceEpoch(
              s * 1000 + (n ~/ 1000000),
            ).toLocal();
          }
        }
      } else {
        final str = rawDeadline.toString().trim();
        if (str.isNotEmpty && str.toLowerCase() != 'null' && str != '0') {
          final numParsed = int.tryParse(str);
          if (numParsed != null && numParsed > 0) {
            if (numParsed > 100000000000) {
              deadline = DateTime.fromMillisecondsSinceEpoch(numParsed).toLocal();
            } else {
              deadline = DateTime.fromMillisecondsSinceEpoch(numParsed * 1000).toLocal();
            }
          } else {
            deadline = DateTime.tryParse(str)?.toLocal();
          }
        }
      }
    }

    final taskId = (json['id'] ?? '').toString();
    final effectiveDeadline =
        deadline ?? (taskId.isNotEmpty ? getCachedDeadline(taskId) : null);
    if (taskId.isNotEmpty && effectiveDeadline != null) {
      cacheDeadline(taskId, effectiveDeadline);
    }

    return WorkspaceTask(
      id: taskId,
      workspaceId: (json['workspace_id'] ?? json['workspaceId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      createdBy: (json['created_by'] ?? json['createdBy'] ?? '').toString(),
      deadline: effectiveDeadline,
      points: _asInt(json['points']),
      visibility: (json['visibility'] ?? 'PUBLIC').toString(),
      // omitempty: missing is_delivered means false (draft)
      isDelivered: json['is_delivered'] == true || json['isDelivered'] == true,
      submissionStatus: submissionStatus,
      submitted: submitted,
      commentsCount: _asInt(json['comments_count'] ??
          json['commentsCount'] ??
          json['comment_count']),
      materials: _parseTaskMaterials(json['materials'] ?? json['attachments']),
    );
  }
}

/// GET/POST /api/v1/tasks/{id}/comments
/// PUT/DELETE /api/v1/task-comments/{id}
class WorkspaceTaskComment {
  final String id;
  final String taskId;
  final String userId;
  final String content;
  final DateTime? createdAt;
  final String userName;

  WorkspaceTaskComment({
    required this.id,
    required this.taskId,
    required this.userId,
    required this.content,
    this.createdAt,
    this.userName = '',
  });

  WorkspaceTaskComment copyWith({
    String? content,
    DateTime? createdAt,
    String? userName,
  }) {
    return WorkspaceTaskComment(
      id: id,
      taskId: taskId,
      userId: userId,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      userName: userName ?? this.userName,
    );
  }

  factory WorkspaceTaskComment.fromJson(Map<String, dynamic> json) {
    DateTime? createdAt;
    final raw = json['created_at'] ?? json['createdAt'];
    if (raw != null && raw.toString().isNotEmpty) {
      createdAt = DateTime.tryParse(raw.toString())?.toLocal();
    }

    Map<String, dynamic>? asMap(dynamic value) {
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return Map<String, dynamic>.from(value);
      return null;
    }

    final nestedUser = asMap(json['user']);
    return WorkspaceTaskComment(
      id: (json['id'] ?? json['comment_id'] ?? '').toString(),
      taskId: (json['task_id'] ?? json['taskId'] ?? '').toString(),
      userId: (json['user_id'] ??
              json['userId'] ??
              nestedUser?['id'] ??
              '')
          .toString(),
      content: (json['content'] ?? json['text'] ?? '').toString(),
      createdAt: createdAt,
      userName: (json['user_name'] ??
              json['display_name'] ??
              json['username'] ??
              nestedUser?['display_name'] ??
              nestedUser?['name'] ??
              '')
          .toString(),
    );
  }
}

/// One item from GET /api/v1/workspaces/{id}/members
/// Response item: { id, user_id, workspace_id, role }
/// Name / email are not in that payload — filled from GET /api/v1/users/{id}.
class WorkspaceMember {
  final String id;
  final String userId;
  final String workspaceId;
  final WorkspaceRole role;
  final String name;
  final String email;

  /// The member's @username (without the @), from the users summaries.
  final String username;
  final bool isYou;

  WorkspaceMember({
    required this.id,
    required this.userId,
    required this.workspaceId,
    required this.role,
    this.name = '',
    this.email = '',
    this.username = '',
    this.isYou = false,
  });

  /// Whether [query] finds this member: by name or by username (with or
  /// without the @). Case and surrounding spaces are ignored; your own
  /// email matches too.
  bool matchesSearch(String query) {
    var q = query.trim().toLowerCase();
    if (q.startsWith('@')) q = q.substring(1).trim();
    if (q.isEmpty) return true;
    return displayName.toLowerCase().contains(q) ||
        username.toLowerCase().contains(q) ||
        (isYou && email.toLowerCase().contains(q));
  }

  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return currentL10n().member;
  }

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  WorkspaceMember copyWith({
    WorkspaceRole? role,
    String? name,
    String? email,
    String? username,
    bool? isYou,
  }) {
    return WorkspaceMember(
      id: id,
      userId: userId,
      workspaceId: workspaceId,
      role: role ?? this.role,
      name: name ?? this.name,
      email: email ?? this.email,
      username: username ?? this.username,
      isYou: isYou ?? this.isYou,
    );
  }

  factory WorkspaceMember.fromJson(Map<String, dynamic> json) {
    return WorkspaceMember(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? json['userId'] ?? '').toString(),
      workspaceId:
          (json['workspace_id'] ?? json['workspaceId'] ?? '').toString(),
      role: parseWorkspaceRole(_roleRaw(json)?.toString()),
      name: (json['name'] ??
              json['display_name'] ??
              json['displayName'] ??
              json['username'] ??
              '')
          .toString(),
      email: (json['email'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
    );
  }
}

class MemberListResponse {
  final List<WorkspaceMember> members;
  final bool hasMore;

  MemberListResponse({
    required this.members,
    required this.hasMore,
  });

  factory MemberListResponse.fromJson(Map<String, dynamic> json) {
    dynamic raw = json['members'] ?? json['data'];
    if (raw is Map) {
      raw = raw['members'] ?? raw['data'];
    }
    final list = raw is List ? raw : const [];
    return MemberListResponse(
      members: list
          .whereType<Map>()
          .map((e) => WorkspaceMember.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore: json['has_more'] == true || json['hasMore'] == true,
    );
  }
}

class UserPublicInfo {
  final String? name;
  final String? email;

  const UserPublicInfo({this.name, this.email});
}

/// One user returned by `POST /api/v1/users/search`. The search is a fuzzy
/// substring match (username / display name / email), so a caller must let
/// the user confirm which candidate is meant instead of taking the first.
class UserSearchCandidate {
  final String id;
  final String username;
  final String displayName;

  const UserSearchCandidate({
    required this.id,
    this.username = '',
    this.displayName = '',
  });

  /// Returns null when the entry carries no usable id.
  static UserSearchCandidate? fromJson(Map<String, dynamic> json) {
    final id =
        (json['id'] ?? json['user_id'] ?? json['userId'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    return UserSearchCandidate(
      id: id,
      username: (json['username'] ?? '').toString().trim(),
      displayName:
          (json['display_name'] ?? json['displayName'] ?? '').toString().trim(),
    );
  }

  /// Primary line shown to the admin.
  String get title {
    if (displayName.isNotEmpty) return displayName;
    if (username.isNotEmpty) return '@$username';
    return id;
  }

  /// Secondary line (username when the title is the display name).
  String get subtitle =>
      displayName.isNotEmpty && username.isNotEmpty ? '@$username' : '';
}

class TaskListResponse {
  final List<WorkspaceTask> tasks;
  final bool hasMore;

  TaskListResponse({
    required this.tasks,
    required this.hasMore,
  });

  factory TaskListResponse.fromJson(Map<String, dynamic> json) {
    dynamic raw = json['tasks'] ?? json['data'];
    if (raw is Map) {
      raw = raw['tasks'] ?? raw['data'];
    }
    final list = raw is List ? raw : const [];
    return TaskListResponse(
      tasks: list
          .whereType<Map>()
          .map((e) => WorkspaceTask.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore: json['has_more'] == true || json['hasMore'] == true,
    );
  }
}

class Instructor {
  final String name;
  final String email;
  final String office;
  final String officeHours;
  final String avatar;

  Instructor({
    required this.name,
    required this.email,
    required this.office,
    required this.officeHours,
    required this.avatar,
  });

  factory Instructor.fromJson(Map<String, dynamic> json) {
    return Instructor(
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      office: json['office'] ?? '',
      officeHours: json['officeHours'] ?? '',
      avatar: json['avatar'] ?? '',
    );
  }
}

class Schedule {
  final String day;
  final String startTime;
  final String endTime;

  Schedule({
    required this.day,
    required this.startTime,
    required this.endTime,
  });

  factory Schedule.fromJson(Map<String, dynamic> json) {
    return Schedule(
      day: json['day'] ?? '',
      startTime: json['startTime'] ?? '',
      endTime: json['endTime'] ?? '',
    );
  }
}

/// Badge no longer carries a color — it's purely a text label now.
/// Color for a badge tied to workspace status should be obtained via
/// getTaskStatusColor(workspace.status) at the call site.
class Badge {
  final String text;

  Badge({
    required this.text,
  });

  factory Badge.fromJson(Map<String, dynamic> json) {
    return Badge(
      text: json['text'] ?? '',
    );
  }
}

class Footer {
  final String type;
  final String text;

  Footer({
    required this.type,
    required this.text,
  });

  factory Footer.fromJson(Map<String, dynamic> json) {
    return Footer(
      type: json['type'] ?? '',
      text: json['text'] ?? '',
    );
  }
}

class Quiz {
  final String id;
  final String title;
  final DateTime date;
  final bool completed;
  final double? grade;
  final double totalGrade;

  Quiz({
    required this.id,
    required this.title,
    required this.date,
    required this.completed,
    this.grade,
    required this.totalGrade,
  });

  factory Quiz.fromJson(Map<String, dynamic> json) {
    return Quiz(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      date: DateTime.parse(json['date']),
      completed: json['completed'] ?? false,
      grade: _asDoubleOrNull(json['grade']),
      totalGrade: _asDouble(json['totalGrade']),
    );
  }
}

class Resource {
  final String id;
  final String title;
  final String type;

  Resource({
    required this.id,
    required this.title,
    required this.type,
  });

  factory Resource.fromJson(Map<String, dynamic> json) {
    return Resource(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      type: json['type'] ?? '',
    );
  }
}

class WorkspaceAnnouncement {
  final String id;
  final String title;
  final DateTime date;
  final String content;

  WorkspaceAnnouncement({
    required this.id,
    required this.title,
    required this.date,
    required this.content,
  });

  factory WorkspaceAnnouncement.fromJson(Map<String, dynamic> json) {
    return WorkspaceAnnouncement(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      date: DateTime.parse(json['date']),
      content: json['content'] ?? '',
    );
  }
}

class Grades {
  final double? assignments;
  final double? quizzes;
  final double? midterm;
  final double? finalExam;
  final double overall;

  Grades({
    this.assignments,
    this.quizzes,
    this.midterm,
    this.finalExam,
    required this.overall,
  });

  factory Grades.fromJson(Map<String, dynamic> json) {
    return Grades(
      assignments: _asDoubleOrNull(json['assignments']),
      quizzes: _asDoubleOrNull(json['quizzes']),
      midterm: _asDoubleOrNull(json['midterm']),
      finalExam: _asDoubleOrNull(json['final']),
      overall: _asDouble(json['overall']),
    );
  }
}

class Attendance {
  final int attended;
  final int totalLectures;
  final int percentage;

  Attendance({
    required this.attended,
    required this.totalLectures,
    required this.percentage,
  });

  factory Attendance.fromJson(Map<String, dynamic> json) {
    return Attendance(
      attended: json['attended'] ?? 0,
      totalLectures: json['totalLectures'] ?? 0,
      percentage: json['percentage'] ?? 0,
    );
  }
}

class Assignment {
  final String id;
  final String title;
  final String description;
  final DateTime dueDate;
  final bool submitted;
  final DateTime? submissionDate;
  final double? grade;
  final double totalGrade;

  Assignment({
    required this.id,
    required this.title,
    required this.description,
    required this.dueDate,
    required this.submitted,
    this.submissionDate,
    this.grade,
    required this.totalGrade,
  });

  factory Assignment.fromJson(Map<String, dynamic> json) {
    return Assignment(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      description: json['description'] ?? '',
      dueDate: DateTime.parse(json['dueDate']),
      submitted: json['submitted'] ?? false,
      submissionDate: json['submissionDate'] == null
          ? null
          : DateTime.parse(json['submissionDate']),
      grade: _asDoubleOrNull(json['grade']),
      totalGrade: _asDouble(json['totalGrade']),
    );
  }
}

// ---------------------------------------------------------------------------
// SUBMISSIONS
// POST   /api/v1/tasks/{id}/submissions          submit
// GET    /api/v1/tasks/{id}/submissions/me       my submission
// GET    /api/v1/tasks/{id}/submissions          staff list
// GET    /api/v1/submissions/{id}                details
// PUT    /api/v1/submissions/{id}                re-submit
// POST   /api/v1/submissions/{id}/grade          { grade, feedback }
// ---------------------------------------------------------------------------

/// One attachment on a submission (SubmissionAttachment).
/// NOTE: the input field is file_size (task materials use size_bytes).
class SubmissionAttachment {
  final String id;
  final String submissionId;
  final String assetId;
  final String fileType;
  final String fileName;
  final int fileSize;
  final DateTime? uploadedAt;

  const SubmissionAttachment({
    this.id = '',
    this.submissionId = '',
    required this.assetId,
    this.fileType = '',
    this.fileName = '',
    this.fileSize = 0,
    this.uploadedAt,
  });

  /// SubmissionAttachmentInput: { asset_id, file_type, file_name, file_size }
  Map<String, dynamic> toInputJson() => {
        'asset_id': assetId,
        'file_type': fileType,
        'file_name': fileName,
        'file_size': fileSize,
      };

  factory SubmissionAttachment.fromJson(Map<String, dynamic> json) {
    DateTime? uploadedAt;
    final raw = json['uploaded_at'] ?? json['uploadedAt'];
    if (raw != null && raw.toString().isNotEmpty) {
      uploadedAt = DateTime.tryParse(raw.toString())?.toLocal();
    }
    // Some gateway builds serialize the attachment as the ASSET object
    // itself (id, original_filename, mime_type, size_bytes — exactly like
    // the avatar flow). In that case `id` IS the asset id.
    final assetIdRaw = json['asset_id'] ?? json['assetId'];
    final looksLikeAsset = json['original_filename'] != null ||
        json['mime_type'] != null ||
        json['size_bytes'] != null;
    final parsedAssetId = assetIdRaw != null
        ? assetIdRaw.toString()
        : (looksLikeAsset ? (json['id'] ?? '').toString() : '');
    return SubmissionAttachment(
      id: (json['id'] ?? '').toString(),
      submissionId:
          (json['submission_id'] ?? json['submissionId'] ?? '').toString(),
      assetId: parsedAssetId,
      fileType: (json['file_type'] ??
              json['fileType'] ??
              json['mime_type'] ??
              json['type'] ??
              '')
          .toString(),
      fileName: (json['file_name'] ??
              json['fileName'] ??
              json['original_filename'] ??
              json['name'] ??
              '')
          .toString(),
      fileSize: _asInt(json['file_size'] ??
          json['fileSize'] ??
          json['size_bytes']),
      uploadedAt: uploadedAt,
    );
  }
}

/// TaskSubmission — status is one of DRAFT / SUBMITTED / GRADED / RETURNED.
class TaskSubmission {
  final String id;
  final String taskId;
  final String userId;

  /// Display name of the submitting member, when the endpoint returns it
  /// (`user_name` / `student_name` / nested `user.display_name` ...).
  /// Empty when the backend omits it.
  final String userName;

  final String status;
  final double grade;
  final String feedback;
  final String gradedBy;
  final DateTime? submittedAt;
  final DateTime? gradedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<SubmissionAttachment> attachments;

  const TaskSubmission({
    required this.id,
    required this.taskId,
    required this.userId,
    this.userName = '',
    this.status = '',
    this.grade = 0,
    this.feedback = '',
    this.gradedBy = '',
    this.submittedAt,
    this.gradedAt,
    this.createdAt,
    this.updatedAt,
    this.attachments = const [],
  });

  bool get isSubmitted => status.toUpperCase() == 'SUBMITTED';
  bool get isGraded => status.toUpperCase() == 'GRADED';
  bool get isReturned => status.toUpperCase() == 'RETURNED';
  bool get isDraft => status.toUpperCase() == 'DRAFT';

  TaskSubmission copyWith({
    String? status,
    double? grade,
    String? feedback,
    String? gradedBy,
    DateTime? gradedAt,
    List<SubmissionAttachment>? attachments,
  }) {
    return TaskSubmission(
      id: id,
      taskId: taskId,
      userId: userId,
      userName: userName,
      status: status ?? this.status,
      grade: grade ?? this.grade,
      feedback: feedback ?? this.feedback,
      gradedBy: gradedBy ?? this.gradedBy,
      submittedAt: submittedAt,
      gradedAt: gradedAt ?? this.gradedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  factory TaskSubmission.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic raw) {
      if (raw == null || raw.toString().isEmpty) return null;
      return DateTime.tryParse(raw.toString())?.toLocal();
    }

    List<SubmissionAttachment> parseAttachments(dynamic raw) {
      // The response can name the list differently depending on the
      // gateway build / service: attachments, files, assets, documents,
      // media — accept any of them.
      dynamic list = raw;
      if (list is! List) {
        for (final key in ['files', 'assets', 'documents', 'media']) {
          final v = json[key];
          if (v is List) {
            list = v;
            break;
          }
        }
      }
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map(
            (e) =>
                SubmissionAttachment.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    }

    return TaskSubmission(
      id: (json['id'] ?? '').toString(),
      taskId: (json['task_id'] ?? json['taskId'] ?? '').toString(),
      userId: (json['user_id'] ?? json['userId'] ?? '').toString(),
      userName: _parseSubmissionUserName(json),
      status: (json['status'] ?? '').toString(),
      grade: _asDouble(json['grade']),
      feedback: (json['feedback'] ?? '').toString(),
      gradedBy: (json['graded_by'] ?? json['gradedBy'] ?? '').toString(),
      submittedAt: parseDate(json['submitted_at'] ?? json['submittedAt']),
      gradedAt: parseDate(json['graded_at'] ?? json['gradedAt']),
      createdAt: parseDate(json['created_at'] ?? json['createdAt']),
      updatedAt: parseDate(json['updated_at'] ?? json['updatedAt']),
      attachments: parseAttachments(json['attachments']),
    );
  }
}

/// GET /api/v1/tasks/{id}/submissions → { submissions, has_more }
class SubmissionListResponse {
  final List<TaskSubmission> submissions;
  final bool hasMore;

  SubmissionListResponse({
    required this.submissions,
    required this.hasMore,
  });

  factory SubmissionListResponse.fromJson(Map<String, dynamic> json) {
    dynamic raw = json['submissions'] ?? json['data'] ?? json['items'];
    if (raw is Map) {
      raw = raw['submissions'] ?? raw['data'] ?? raw['items'];
    }
    final list = raw is List ? raw : const [];
    return SubmissionListResponse(
      submissions: list
          .whereType<Map>()
          .map((e) => TaskSubmission.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore: json['has_more'] == true || json['hasMore'] == true,
    );
  }
}

/// Best-effort extraction of the submitting member's display name from a
/// submission payload. Tries flat keys (`user_name`, `student_name`, ...)
/// then a nested `user` / `author` / `member` object. Empty when absent.
String _parseSubmissionUserName(Map<String, dynamic> json) {
  String? firstFrom(Map<String, dynamic> map) {
    for (final key in ['display_name', 'displayName', 'name', 'username']) {
      final v = map[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  for (final key in ['user_name', 'userName', 'student_name', 'studentName']) {
    final v = json[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  for (final key in ['user', 'author', 'member']) {
    final nested = json[key];
    if (nested is Map) {
      final name = firstFrom(Map<String, dynamic>.from(nested));
      if (name != null && name.isNotEmpty) return name;
    }
  }
  return '';
}
