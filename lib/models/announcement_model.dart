class AnnouncementMaterial {
  final String id;
  final String announcementId;
  final String assetId;
  final String fileType;
  final String fileName;
  final int byteSize;
  final DateTime? uploadedAt;

  AnnouncementMaterial({
    required this.id,
    required this.announcementId,
    required this.assetId,
    required this.fileType,
    required this.fileName,
    required this.byteSize,
    this.uploadedAt,
  });

  Map<String, dynamic> toJson() => {
        'asset_id': assetId,
        'file_type': fileType,
        'file_name': fileName,
        'size_bytes': byteSize,
        'byte_size': byteSize,
      };

  factory AnnouncementMaterial.fromJson(Map<String, dynamic> json) {
    return AnnouncementMaterial(
      id: (json['id'] ?? '').toString(),
      announcementId:
          (json['announcement_id'] ?? json['announcementId'] ?? '').toString(),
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
      byteSize: (json['byte_size'] as num?)?.toInt() ??
          (json['size_bytes'] as num?)?.toInt() ??
          (json['sizeBytes'] as num?)?.toInt() ??
          (json['file_size'] as num?)?.toInt() ??
          0,
      uploadedAt: DateTime.tryParse(
        (json['uploaded_at'] ?? json['uploadedAt'] ?? '').toString(),
      ),
    );
  }
}

class AnnouncementModel {
  final String id;
  final String workspaceId;
  final String title;
  final String content;
  final String createdBy;
  final String createdByName;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool isPinned;
  final List<AnnouncementMaterial> materials;
  final int commentsCount;

  AnnouncementModel({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.content,
    required this.createdBy,
    this.createdByName = '',
    this.createdAt,
    this.updatedAt,
    this.isPinned = false,
    this.materials = const [],
    this.commentsCount = 0,
  });

  AnnouncementModel copyWith({
    String? title,
    String? content,
    bool? isPinned,
    int? commentsCount,
    DateTime? createdAt,
    List<AnnouncementMaterial>? materials,
  }) {
    return AnnouncementModel(
      id: id,
      workspaceId: workspaceId,
      title: title ?? this.title,
      content: content ?? this.content,
      createdBy: createdBy,
      createdByName: createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt,
      isPinned: isPinned ?? this.isPinned,
      materials: materials ?? this.materials,
      commentsCount: commentsCount ?? this.commentsCount,
    );
  }

  factory AnnouncementModel.fromJson(Map<String, dynamic> json) {
    return AnnouncementModel(
      id: (json['id'] ?? '').toString(),
      workspaceId: (json['workspace_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      createdBy: (json['created_by'] ?? json['createdBy'] ?? '').toString(),
      createdByName: _creatorNameFromJson(json),
      createdAt: _parseApiDate(json['created_at'] ?? json['createdAt']),
      updatedAt: _parseApiDate(json['updated_at'] ?? json['updatedAt']),
      // omitempty: missing is_pinned means false
      isPinned: json['is_pinned'] == true || json['isPinned'] == true,
      materials: _parseAnnouncementMaterials(json),
      commentsCount: (json['comments_count'] as num?)?.toInt() ??
          (json['commentsCount'] as num?)?.toInt() ??
          0,
    );
  }
}

List<AnnouncementMaterial> _parseAnnouncementMaterials(
  Map<String, dynamic> json,
) {
  final raw = json['materials'] ?? json['attachments'] ?? json['files'];
  if (raw is! List) return const [];
  final items = <AnnouncementMaterial>[];
  for (final entry in raw) {
    if (entry is Map) {
      final material = AnnouncementMaterial.fromJson(
        Map<String, dynamic>.from(entry),
      );
      if (material.assetId.isNotEmpty || material.fileName.isNotEmpty) {
        items.add(material);
      }
    } else if (entry != null) {
      final id = entry.toString().trim();
      if (id.isNotEmpty) {
        items.add(
          AnnouncementMaterial(
            id: '',
            announcementId: '',
            assetId: id,
            fileType: '',
            fileName: '',
            byteSize: 0,
          ),
        );
      }
    }
  }
  return items;
}

String _creatorNameFromJson(Map<String, dynamic> json) {
  final direct = json['created_by_name'] ??
      json['createdByName'] ??
      json['creator_name'] ??
      json['author_name'] ??
      json['display_name'];
  if (direct != null && direct.toString().trim().isNotEmpty) {
    return direct.toString().trim();
  }

  for (final key in ['creator', 'author', 'user', 'created_by_user']) {
    final nested = json[key];
    if (nested is! Map) continue;
    final name = nested['display_name'] ??
        nested['displayName'] ??
        nested['username'] ??
        nested['name'] ??
        nested['full_name'];
    if (name != null && name.toString().trim().isNotEmpty) {
      return name.toString().trim();
    }
  }

  return '';
}

class AnnouncementComment {
  final String id;
  final String announcementId;
  final String userId;
  final String userName;
  final String content;
  final bool isPrivate;
  final DateTime? createdAt;

  AnnouncementComment({
    required this.id,
    required this.announcementId,
    required this.userId,
    this.userName = '',
    required this.content,
    this.isPrivate = false,
    this.createdAt,
  });

  AnnouncementComment copyWith({
    String? content,
    String? userName,
    DateTime? createdAt,
    bool? isPrivate,
  }) {
    return AnnouncementComment(
      id: id,
      announcementId: announcementId,
      userId: userId,
      userName: userName ?? this.userName,
      content: content ?? this.content,
      isPrivate: isPrivate ?? this.isPrivate,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory AnnouncementComment.fromJson(Map<String, dynamic> json) {
    final nestedUser = json['user'] ?? json['author'] ?? json['created_by_user'];
    var userId = (json['user_id'] ??
            json['userId'] ??
            json['created_by'] ??
            json['createdBy'] ??
            '')
        .toString();
    var userName = (json['user_name'] ??
            json['userName'] ??
            json['display_name'] ??
            json['displayName'] ??
            json['username'] ??
            json['author_name'] ??
            '')
        .toString()
        .trim();

    if (nestedUser is Map) {
      if (userId.isEmpty) {
        userId = (nestedUser['id'] ?? nestedUser['user_id'] ?? '').toString();
      }
      if (userName.isEmpty) {
        userName = (nestedUser['display_name'] ??
                nestedUser['displayName'] ??
                nestedUser['username'] ??
                nestedUser['name'] ??
                nestedUser['full_name'] ??
                '')
            .toString()
            .trim();
      }
    }

    return AnnouncementComment(
      id: (json['id'] ?? '').toString(),
      announcementId:
          (json['announcement_id'] ?? json['announcementId'] ?? '').toString(),
      userId: userId,
      userName: userName,
      content: (json['content'] ?? json['text'] ?? '').toString(),
      isPrivate: json['is_private'] == true ||
          json['isPrivate'] == true ||
          json['is_private'] == 'true' ||
          json['private'] == true,
      createdAt: _parseApiDate(
        json['created_at'] ??
            json['createdAt'] ??
            json['timestamp'] ??
            json['posted_at'],
      ),
    );
  }
}

DateTime? _parseApiDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) {
    return raw.year <= 1 ? null : raw;
  }
  if (raw is int) {
    final ms = raw > 9999999999 ? raw : raw * 1000;
    final parsed = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return parsed.year <= 1 ? null : parsed;
  }
  var text = raw.toString().trim();
  if (text.isEmpty) return null;

  // Backend times are UTC. If the string has no zone, treat it as UTC
  // so the phone shows local Cairo time instead of the raw UTC clock.
  final hasZone = text.endsWith('Z') ||
      text.endsWith('z') ||
      RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(text);
  if (!hasZone) {
    text = '${text}Z';
  }

  final parsed = DateTime.tryParse(text);
  if (parsed == null || parsed.year <= 1) return null;
  return parsed.isUtc ? parsed : parsed.toUtc();
}

class AnnouncementListResponse {
  final List<AnnouncementModel> announcements;
  final bool hasMore;

  AnnouncementListResponse({
    required this.announcements,
    required this.hasMore,
  });

  factory AnnouncementListResponse.fromJson(Map<String, dynamic> json) {
    dynamic raw = json['announcements'] ?? json['data'];
    if (raw is Map) {
      raw = raw['announcements'] ?? raw['data'];
    }
    final list = raw is List ? raw : const [];

    return AnnouncementListResponse(
      announcements: list
          .whereType<Map>()
          .map((e) => AnnouncementModel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore: json['has_more'] == true,
    );
  }
}
