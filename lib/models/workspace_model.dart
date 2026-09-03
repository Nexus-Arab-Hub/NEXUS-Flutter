import 'package:flutter/material.dart';

/// Status of a workspace/task, now the single source of truth for UI color —
/// no color is ever read from the backend/JSON anymore.
enum TaskStatus { active, archived }

/// Caller's membership in a workspace. Comes from
/// GET /api/v1/workspaces/{id}/role once the API is wired.
/// Until then we set it locally: create → admin, join → member.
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
      json['myRole'];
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

class WorkspaceData {
  final List<WorkspaceModel> workspaces;

  WorkspaceData({
    required this.workspaces,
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
  });

  /// Color for this workspace's status, computed on the frontend only.
  Color get statusColor => getTaskStatusColor(status);

  /// Human-readable label for this workspace's status.
  String get statusLabel => taskStatusLabel(status);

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
      creditHours: (json['creditHours'] as num?)?.toInt() ??
          (json['credit_hours'] as num?)?.toInt() ??
          0,
      status: archivedFlag
          ? TaskStatus.archived
          : _parseTaskStatus(json['status']?.toString()),
      imageUrl: (json['cover_url'] ??
              json['coverUrl'] ??
              json['imageUrl'] ??
              json['cover_image_id'] ??
              json['coverImageId'] ??
              '')
          .toString(),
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
      footer:
          footerJson != null ? Footer.fromJson(footerJson) : Footer(type: '', text: ''),
      grades: gradesJson != null ? Grades.fromJson(gradesJson) : Grades(overall: 0),
      attendance: attendanceJson != null
          ? Attendance.fromJson(attendanceJson)
          : Attendance(attended: 0, totalLectures: 0, percentage: 0),
      room: (json['room'] ?? '').toString(),
      studentsCount: (json['members_count'] as num?)?.toInt() ??
          (json['membersCount'] as num?)?.toInt() ??
          (json['studentsCount'] as num?)?.toInt() ??
          0,
      assignments: asList(json['assignments'], Assignment.fromJson),
      quizzes: asList(json['quizzes'], Quiz.fromJson),
      resources: asList(json['resources'], Resource.fromJson),
      announcements:
          asList(json['announcements'], WorkspaceAnnouncement.fromJson),
      tasks: asList(json['tasks'], WorkspaceTask.fromJson),
      myRole: parseWorkspaceRole(_roleRaw(json)?.toString()),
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
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ??
          (json['sizeBytes'] as num?)?.toInt() ??
          (json['file_size'] as num?)?.toInt() ??
          (json['byte_size'] as num?)?.toInt() ??
          0,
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

  /// Member finished this task (submitted or graded).
  bool get isDone {
    final status = submissionStatus.toUpperCase();
    return submitted || status == 'SUBMITTED' || status == 'GRADED';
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
    final rawDeadline = json['deadline'];
    if (rawDeadline != null && rawDeadline.toString().isNotEmpty) {
      deadline = DateTime.tryParse(rawDeadline.toString())?.toLocal();
    }

    return WorkspaceTask(
      id: (json['id'] ?? '').toString(),
      workspaceId: (json['workspace_id'] ?? json['workspaceId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      createdBy: (json['created_by'] ?? json['createdBy'] ?? '').toString(),
      deadline: deadline,
      points: (json['points'] as num?)?.toInt() ?? 0,
      visibility: (json['visibility'] ?? 'PUBLIC').toString(),
      // omitempty: missing is_delivered means false (draft)
      isDelivered: json['is_delivered'] == true || json['isDelivered'] == true,
      submissionStatus: submissionStatus,
      submitted: submitted,
      commentsCount: (json['comments_count'] as num?)?.toInt() ??
          (json['commentsCount'] as num?)?.toInt() ??
          (json['comment_count'] as num?)?.toInt() ??
          0,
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
  final bool isPrivate;
  final DateTime? createdAt;
  final String userName;

  WorkspaceTaskComment({
    required this.id,
    required this.taskId,
    required this.userId,
    required this.content,
    this.isPrivate = false,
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
      isPrivate: isPrivate,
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
      isPrivate: json['is_private'] == true || json['isPrivate'] == true,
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
  final bool isYou;

  WorkspaceMember({
    required this.id,
    required this.userId,
    required this.workspaceId,
    required this.role,
    this.name = '',
    this.email = '',
    this.isYou = false,
  });

  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return 'Member';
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
    bool? isYou,
  }) {
    return WorkspaceMember(
      id: id,
      userId: userId,
      workspaceId: workspaceId,
      role: role ?? this.role,
      name: name ?? this.name,
      email: email ?? this.email,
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
      grade: (json['grade'] as num?)?.toDouble(),
      totalGrade: (json['totalGrade'] as num?)?.toDouble() ?? 0,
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
      assignments: (json['assignments'] as num?)?.toDouble(),
      quizzes: (json['quizzes'] as num?)?.toDouble(),
      midterm: (json['midterm'] as num?)?.toDouble(),
      finalExam: (json['final'] as num?)?.toDouble(),
      overall: (json['overall'] as num?)?.toDouble() ?? 0,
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
      grade: (json['grade'] as num?)?.toDouble(),
      totalGrade: (json['totalGrade'] as num?)?.toDouble() ?? 0,
    );
  }
}
