import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

import '../local_storage/models/conversation_member_row.dart';
import '../local_storage/models/conversation_row.dart';
import '../local_storage/models/message_row.dart';
import '../services/asset_ids.dart';
import 'message_format.dart';
import 'text_match.dart';

enum ChatType { direct, group }

ChatType _parseChatType(String? raw) {
  final normalized = (raw ?? '').toUpperCase();

  if (normalized.contains('GROUP')) {
    return ChatType.group;
  }

  if (normalized.contains('DIRECT') || normalized.contains('ONE_TO_ONE')) {
    return ChatType.direct;
  }

  // The backend's proto mapper treats CONVERSATION_TYPE_UNSPECIFIED (and
  // any unknown value) as a GROUP conversation — the client parse fallback
  // must resolve the same way instead of inventing a direct conversation.
  return ChatType.group;
}

String chatTypeToApi(ChatType type) {
  return type == ChatType.group
      ? 'CONVERSATION_TYPE_GROUP'
      : 'CONVERSATION_TYPE_DIRECT';
}

String _asString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  return value.toString();
}

int? _asInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

int? parseSeqId(dynamic value) => _asInt(value);

double _asDouble(dynamic value, [double fallback = 0]) {
  if (value == null) return fallback;
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

bool _asBool(dynamic value, [bool fallback = false]) {
  if (value == null) return fallback;
  if (value is bool) return value;
  if (value is num) return value != 0;

  final normalized = value.toString().toLowerCase().trim();

  if (normalized == 'true' || normalized == '1' || normalized == 'yes') {
    return true;
  }

  if (normalized == 'false' || normalized == '0' || normalized == 'no') {
    return false;
  }

  return fallback;
}

DateTime _asDateTime(dynamic value, {DateTime? fallback}) {
  if (value == null) return fallback ?? DateTime.now();
  if (value is DateTime) return value.isUtc ? value.toLocal() : value;

  final str = value.toString().trim();
  if (str.isEmpty) return fallback ?? DateTime.now();

  final parsed = DateTime.tryParse(str);
  if (parsed != null) {
    return parsed.isUtc ? parsed.toLocal() : parsed;
  }

  return fallback ?? DateTime.now();
}

/// Parses a server/SQLite timestamp string the same way [_asDateTime] does
/// for [ChatMessage.createdAt]: UTC values are converted to local time.
/// Returns null (instead of "now") when the value is missing or
/// unparseable, so callers can fall back to another field or the existing
/// value without ever fabricating a timestamp.
DateTime? parseServerDateTime(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  return parsed.isUtc ? parsed.toLocal() : parsed;
}

/// Frontend-only accent color for unread badges / active chat indicators.
/// The app's one maroon (NexusPalette.light.primary).
const Color kChatAccentColor = Color(0xFF7A1426);

/// Shared bottom-navigation unread indicator.
///
/// This intentionally stores only a boolean because the requested bottom-nav
/// behavior is a small red dot, not a numeric unread counter.
class ChatUnreadIndicator {
  ChatUnreadIndicator._();

  static final ValueNotifier<bool> hasUnreadChats = ValueNotifier<bool>(false);

  static void setHasUnread(bool value) {
    if (hasUnreadChats.value == value) return;
    hasUnreadChats.value = value;
  }
}

class ChatData {
  final List<ChatConversation> conversations;

  ChatData({required this.conversations});

  factory ChatData.fromJson(Map<String, dynamic> json) {
    return ChatData(
      conversations: (json['conversations'] as List<dynamic>? ?? [])
          .map((e) => ChatConversation.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// ---------------------------------------------------------------------------
// Friendly previews for media messages ("🎤 Voice message · 0:05", "📷 Photo")
// instead of the raw file name / asset id the message text carries.
// ---------------------------------------------------------------------------

const Set<String> _kPreviewImageExt = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'heic',
  'heif',
};
const Set<String> _kPreviewAudioExt = {
  'm4a',
  'aac',
  'mp3',
  'ogg',
  'opus',
  'wav',
  'amr',
  'flac',
};
const Set<String> _kPreviewVideoExt = {'mp4', 'mov', 'mkv', 'webm', '3gp'};

final RegExp _kFileLikeName = RegExp(r'^\S+\.([A-Za-z0-9]{2,5})$');

final RegExp _kFileNameLike = RegExp(
  r'^[^\s/\\][^\n\r/\\]{0,249}\.[A-Za-z0-9]{1,6}$',
);

/// Whether [text] reads as a file name ("IMG_20.jpg", "My notes.pdf"):
/// an attachment message without a caption carries its file name as text.
bool looksLikeFileName(String text) => _kFileNameLike.hasMatch(text.trim());

/// A photo or video message's caption: its text, unless that text is just
/// the file name (how a message with no caption is sent) or a placeholder.
String? messageCaption(ChatMessage message) {
  final attachment = message.attachment;
  if (attachment == null) return null;
  return attachmentCaption(message.text ?? '', attachment.assetId, attachment.fileName);
}

String? attachmentCaption(String body, String assetId, String fileName) {
  final text = body.trim();
  if (text.isEmpty) return null;
  final name = fileName.trim();
  if (text == name || text == assetId.trim()) return null;
  if (text == 'Attachment' || text == 'مرفق') return null;
  if (text.startsWith('voice_') || text.startsWith('sticker_')) return null;
  // Name not known yet: a file-name-looking text is the name.
  final nameKnown = name.isNotEmpty && name != assetId.trim();
  if (!nameKnown && looksLikeFileName(text)) return null;
  if (nameKnown && looksLikeFileName(text) && !text.contains(' ')) {
    return null;
  }
  return text;
}

String _previewDuration(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Returns a friendly label when [raw] (a message text / last-message
/// preview) is really a media file name, otherwise null.
///
/// [forceVoice] marks a known voice message, [hasAttachment] a message that
/// carries an asset (so an id-like text is not shown as-is).
String? chatMediaPreviewLabel(
  String? raw, {
  Duration? duration,
  bool forceVoice = false,
  bool hasAttachment = false,
}) {
  final name = (raw ?? '').trim();
  final storageName = name.split(RegExp(r'[/\\]')).last;
  if (RegExp(
    r'^(IMG[-_]|Screenshot[_-]).*\.(jpe?g|png|webp|gif)$',
    caseSensitive: false,
  ).hasMatch(storageName)) {
    return '📷 Photo';
  }
  if (storageName.toLowerCase().startsWith('sticker_')) return '🏷️ Sticker';
  final match = _kFileLikeName.firstMatch(name);
  final ext = match?.group(1)?.toLowerCase() ?? '';
  final durationPart = duration != null && duration > Duration.zero
      ? ' · ${_previewDuration(duration)}'
      : '';

  if (name.toLowerCase().startsWith('sticker_')) return '🏷️ Sticker';

  if (forceVoice ||
      _kPreviewAudioExt.contains(ext) ||
      name.toLowerCase().startsWith('voice_')) {
    return '🎤 Voice message$durationPart';
  }
  if (_kPreviewImageExt.contains(ext)) return '📷 Photo';
  if (_kPreviewVideoExt.contains(ext)) return '🎥 Video';

  if (hasAttachment) {
    if (match != null) return '📎 $name';
    // An attachment whose text is an id-like token (no spaces), e.g. the
    // asset id: don't show the raw string.
    if (name.isEmpty || (!name.contains(' ') && name.length >= 12)) {
      return '📎 Attachment';
    }
  }
  return null;
}

class ChatConversation {
  final String id;
  final String name;
  final String description;
  final String avatarUrl;
  final String lastMessage;
  final DateTime timestamp;
  final int unreadCount;
  final bool isOnline;
  final ChatType type;

  /// Only used for group chats to render a stacked-avatar cluster.
  final List<String> memberAvatars;

  /// From GET /conversations and GET /conversations/{id}.
  final List<ChatMember> members;

  /// Status of the last message when the current user sent it (the tick on
  /// the Chat List); null when it is someone else's, deleted, or unknown.
  /// Taken from the stored message row, the same status the chat screen
  /// shows.
  final ChatMessageStatus? lastMessageStatus;

  /// Who sent the last message ('' when unknown): named in group rows.
  final String lastMessageSenderId;

  /// The Chat List tick for the newest local [row]: its stored status if
  /// the current user sent it and it is not deleted, else null.
  static ChatMessageStatus? lastMessageStatusFor(
    MessageRow? row,
    String currentUserId,
  ) {
    if (row == null || currentUserId.isEmpty) return null;
    final message = ChatMessage.fromRow(row, currentUserId: currentUserId);
    if (!message.isMe ||
        message.isDeleted ||
        message.kind == ChatMessageKind.deleted) {
      return null;
    }
    return message.status;
  }

  ChatConversation({
    required this.id,
    required this.name,
    this.description = '',
    required this.avatarUrl,
    required this.lastMessage,
    required this.timestamp,
    required this.unreadCount,
    required this.isOnline,
    required this.type,
    this.memberAvatars = const [],
    this.members = const [],
    this.lastMessageStatus,
    this.lastMessageSenderId = '',
  });

  bool get isGroup => type == ChatType.group;

  bool get hasUnread => unreadCount > 0;

  String get timeLabel {
    final localTimestamp = timestamp.isUtc ? timestamp.toLocal() : timestamp;
    final now = DateTime.now();

    final isToday =
        now.year == localTimestamp.year &&
        now.month == localTimestamp.month &&
        now.day == localTimestamp.day;

    final yesterday = now.subtract(const Duration(days: 1));

    final isYesterday =
        yesterday.year == localTimestamp.year &&
        yesterday.month == localTimestamp.month &&
        yesterday.day == localTimestamp.day;

    if (isToday) {
      final hour = localTimestamp.hour;
      final minute = localTimestamp.minute.toString().padLeft(2, '0');
      final period = hour >= 12 ? 'PM' : 'AM';
      final hour12 = hour % 12 == 0 ? 12 : hour % 12;
      return '$hour12:$minute $period';
    } else if (isYesterday) {
      return 'Yesterday';
    } else if (now.difference(localTimestamp).inDays < 7) {
      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

      return weekdays[localTimestamp.weekday - 1];
    } else {
      return '${localTimestamp.month}/${localTimestamp.day}';
    }
  }

  ChatConversation copyWith({
    String? id,
    String? name,
    String? description,
    String? avatarUrl,
    String? lastMessage,
    DateTime? timestamp,
    int? unreadCount,
    bool? isOnline,
    ChatType? type,
    List<String>? memberAvatars,
    List<ChatMember>? members,
    // Pass `lastMessageStatus: null` to clear it; omit to keep it.
    Object? lastMessageStatus = _keepStatus,
    String? lastMessageSenderId,
  }) {
    return ChatConversation(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      lastMessage: lastMessage ?? this.lastMessage,
      timestamp: timestamp ?? this.timestamp,
      unreadCount: unreadCount ?? this.unreadCount,
      isOnline: isOnline ?? this.isOnline,
      type: type ?? this.type,
      memberAvatars: memberAvatars ?? this.memberAvatars,
      members: members ?? this.members,
      lastMessageStatus: identical(lastMessageStatus, _keepStatus)
          ? this.lastMessageStatus
          : lastMessageStatus as ChatMessageStatus?,
      lastMessageSenderId: lastMessageSenderId ?? this.lastMessageSenderId,
    );
  }

  static const Object _keepStatus = Object();

  /// [currentUserId] marks which member is the signed-in user (the server
  /// only sends ids and roles); without it no member is.
  factory ChatConversation.fromJson(
    Map<String, dynamic> json, {
    String currentUserId = '',
  }) {
    final me = currentUserId.isEmpty ? null : currentUserId;
    final nested = json['conversation'];
    final map = nested is Map ? Map<String, dynamic>.from(nested) : json;

    final id = _asString(map['id'] ?? map['conversation_id']);
    final title = _asString(map['name'] ?? map['title']);
    final conversationType = _asString(
      map['type'] ?? map['conversation_type'] ?? map['conversationType'],
    );

    final rawMemberAvatars =
        map['memberAvatars'] ?? map['member_avatars'] ?? const <dynamic>[];

    final rawMembers = map['members'];

    var members = rawMembers is List
        ? rawMembers
              .whereType<Map>()
              .map(
                (e) => ChatMember.fromJson(
                  Map<String, dynamic>.from(e),
                  currentUserId: me,
                ),
              )
              .toList()
        : <ChatMember>[];

    if (members.isEmpty) {
      final rawIds =
          map['members_ids'] ??
          map['member_ids'] ??
          map['membersIds'] ??
          map['participant_ids'];

      if (rawIds is List) {
        members = rawIds
            .map((id) => id.toString().trim())
            .where((id) => id.isNotEmpty)
            .map(
              (id) => ChatMember(
                userId: id,
                username: '',
                displayName: '',
                avatarUrl: '',
                role: ConversationRole.member,
                isMe: id == me,
              ),
            )
            .toList();
      }
    }

    return ChatConversation(
      id: id,
      name: title,
      description: _asString(map['description']),
      avatarUrl: _asString(
        map['avatarUrl'] ??
            map['avatar_url'] ??
            map['profile_image_url'] ??
            map['cover_image_url'],
      ),
      lastMessage: _asString(
        map['lastMessage'] ?? map['last_message'] ?? map['last_message_text'],
      ),
      timestamp: _asDateTime(map['timestamp'] ?? map['created_at']),
      unreadCount: _asInt(map['unreadCount'] ?? map['unread_count']) ?? 0,
      isOnline: _asBool(map['isOnline'] ?? map['is_online']),
      type: _parseChatType(conversationType),
      memberAvatars: rawMemberAvatars is List
          ? rawMemberAvatars.map((e) => e.toString()).toList()
          : const [],
      members: members,
    );
  }

  ConversationRow toRow() {
    return ConversationRow(
      id: id,
      type: chatTypeToApi(type),
      title: name,
      description: description,
      createdAt: timestamp.toUtc().toIso8601String(),
    );
  }

  factory ChatConversation.fromRow(
    ConversationRow row, {
    List<ConversationMemberRow> memberRows = const [],
    Map<String, String> names = const {},
    String currentUserId = '',
  }) {
    final type = _parseChatType(row.type);
    final members = memberRows.map((m) {
      return ChatMember(
        userId: m.userId,
        username: '',
        displayName: names[m.userId] ?? '',
        avatarUrl: '',
        role: parseConversationRole(m.role),
        isMe: currentUserId.isNotEmpty && m.userId == currentUserId,
      );
    }).toList();

    return ChatConversation(
      id: row.id,
      name: row.title ?? '',
      description: row.description ?? '',
      avatarUrl: '',
      lastMessage: '',
      timestamp: _asDateTime(row.createdAt),
      unreadCount: 0,
      isOnline: false,
      type: type,
      members: members,
    );
  }
}

enum ConversationRole { owner, admin, member }

/// The backend Postgres enum `conversation_role` only has the lowercase
/// values 'member' | 'admin' | 'owner' — there is no 'moderator' value on
/// the backend at all. Any legacy/unknown role string (including a
/// 'MODERATOR' written by an older app build) parses down to member, the
/// only non-elevated role the backend recognizes, so stale local rows can
/// never grant permissions the backend would reject.
ConversationRole parseConversationRole(String? raw) {
  switch ((raw ?? '').toUpperCase()) {
    case 'OWNER':
      return ConversationRole.owner;
    case 'ADMIN':
      return ConversationRole.admin;
    case 'MEMBER':
    default:
      return ConversationRole.member;
  }
}

extension ConversationRoleX on ConversationRole {
  /// Wire value for PUT .../members/{id}/role and the local SQLite row.
  ///
  /// The backend Postgres enum `conversation_role` only accepts lowercase
  /// 'member' | 'admin' | 'owner' (contract §3 / mismatch M1) — an
  /// uppercase value fails with 22P02 (HTTP 400).
  /// parseConversationRole is case-insensitive, so rows stored earlier with
  /// the uppercase values keep parsing correctly.
  String get backendValue {
    switch (this) {
      case ConversationRole.owner:
        return 'owner';
      case ConversationRole.admin:
        return 'admin';
      case ConversationRole.member:
        return 'member';
    }
  }

  String get label => labelIn(currentL10n());

  /// On a screen: in the screen's own language.
  String labelIn(AppLocalizations l10n) => switch (this) {
    ConversationRole.owner => l10n.roleOwner,
    ConversationRole.admin => l10n.admin,
    ConversationRole.member => l10n.member,
  };

  String get badgeLabel => label.toLowerCase();

  bool get isAdminLike {
    return this == ConversationRole.owner || this == ConversationRole.admin;
  }

  bool get isRegularMember {
    return this == ConversationRole.member;
  }
}

class ChatMember {
  final String userId;
  final String username;
  final String displayName;
  final String avatarUrl;
  final ConversationRole role;
  final bool isMe;

  /// Optional fields.
  ///
  /// These are not guaranteed by GET /conversations/{id}.
  /// They are displayed only when the existing service/API data provides them.
  final String email;
  final String phoneNumber;
  final String bio;

  const ChatMember({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.role,
    this.isMe = false,
    this.email = '',
    this.phoneNumber = '',
    this.bio = '',
  });

  factory ChatMember.fromJson(
    Map<String, dynamic> json, {
    String? currentUserId,
  }) {
    final userId = _asString(json['user_id'] ?? json['id']);

    return ChatMember(
      userId: userId,
      username: _asString(json['username']),
      displayName: _asString(
        json['display_name'] ??
            json['displayName'] ??
            json['name'] ??
            json['full_name'],
      ),
      avatarUrl: _asString(
        json['avatar_url'] ??
            json['avatarUrl'] ??
            json['profile_image_url'] ??
            json['profileImageUrl'],
      ),
      role: parseConversationRole(_asString(json['role'])),
      isMe: _asBool(
        json['is_me'] ?? json['isMe'],
        currentUserId != null && userId == currentUserId,
      ),
      email: _asString(json['email']),
      phoneNumber: _asString(
        json['phone_number'] ?? json['phoneNumber'] ?? json['phone'],
      ),
      bio: _asString(json['bio'] ?? json['about'] ?? json['description']),
    );
  }

  ChatMember copyWith({
    String? userId,
    String? username,
    String? displayName,
    String? avatarUrl,
    ConversationRole? role,
    bool? isMe,
    String? email,
    String? phoneNumber,
    String? bio,
  }) {
    return ChatMember(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      role: role ?? this.role,
      isMe: isMe ?? this.isMe,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      bio: bio ?? this.bio,
    );
  }

  ConversationMemberRow toRow(String conversationId) {
    return ConversationMemberRow(
      conversationId: conversationId,
      userId: userId,
      role: role.backendValue,
      joinedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }
}

class ChatUserSummary {
  final String id;
  final String username;
  final String displayName;
  final String roleHint;

  /// The user's photo (asset) id as the search response reported it: '' for
  /// no photo, null when the response did not say.
  final String? profileImageId;

  const ChatUserSummary({
    required this.id,
    this.username = '',
    this.displayName = '',
    this.roleHint = '',
    this.profileImageId,
  });

  factory ChatUserSummary.fromJson(Map<String, dynamic> json) {
    final username = _asString(json['username']).trim();
    final display = _asString(
      json['display_name'] ?? json['displayName'] ?? json['name'] ?? username,
    ).trim();
    final badge = _asString(
      json['account_badge'] ?? json['accountBadge'],
    ).trim();
    final hasPhotoId =
        json.containsKey('profile_image_id') ||
        json.containsKey('profileImageId');

    return ChatUserSummary(
      id: _asString(json['id'] ?? json['user_id'] ?? json['userId']).trim(),
      username: username.isEmpty
          ? ''
          : (username.startsWith('@') ? username : '@$username'),
      displayName: display,
      roleHint: badge,
      profileImageId: hasPhotoId
          ? normalizeAssetId(json['profile_image_id'] ?? json['profileImageId'])
          : null,
    );
  }
}

enum ChatMessageStatus { pending, sent, delivered, read, failed }

ChatMessageStatus parseChatMessageStatus(String? raw) {
  final value = (raw ?? '').toUpperCase();

  if (value.contains('PENDING')) return ChatMessageStatus.pending;
  if (value.contains('FAILED')) return ChatMessageStatus.failed;
  if (value.contains('DELIVERED')) return ChatMessageStatus.delivered;
  if (value.contains('READ')) return ChatMessageStatus.read;
  if (value.contains('SUCCESS') || value.contains('SENT')) {
    return ChatMessageStatus.sent;
  }

  return ChatMessageStatus.sent;
}

extension ChatMessageStatusX on ChatMessageStatus {
  String get backendValue {
    switch (this) {
      case ChatMessageStatus.pending:
        return 'PENDING';
      case ChatMessageStatus.sent:
        return 'SENT';
      case ChatMessageStatus.delivered:
        return 'DELIVERED';
      case ChatMessageStatus.read:
        return 'READ';
      case ChatMessageStatus.failed:
        return 'FAILED';
    }
  }

  String get label {
    switch (this) {
      case ChatMessageStatus.pending:
        return 'Sending';
      case ChatMessageStatus.sent:
        return 'Sent';
      case ChatMessageStatus.delivered:
        return 'Delivered';
      case ChatMessageStatus.read:
        return 'Read';
      case ChatMessageStatus.failed:
        return 'Delivery failed';
    }
  }
}

enum ChatMessageKind { text, attachment, voice, deleted }

/// Local ids of messages deleted before this phone ever received them: only
/// their place in the chat is known, not who sent them or when.
const String kUnseenDeletionPrefix = 'stub_del_';

/// Gives each never-received deleted message the time of the message before
/// it (else the next one), so it stays inside its neighbours' day.
/// [sorted] is in chat order.
List<ChatMessage> placeUnseenDeletions(List<ChatMessage> sorted) {
  if (!sorted.any((m) => m.isUnseenDeletion)) return sorted;
  DateTime? near = sorted
      .where((m) => !m.isUnseenDeletion)
      .firstOrNull
      ?.createdAt;
  if (near == null) return sorted;
  return [
    for (final m in sorted)
      if (m.isUnseenDeletion)
        m.copyWith(createdAt: near)
      else
        () {
          near = m.createdAt;
          return m;
        }(),
  ];
}

ChatMessageKind parseChatMessageKind(
  String? raw, {
  bool isDeleted = false,
  ChatAttachment? attachment,
}) {
  if (isDeleted) return ChatMessageKind.deleted;

  final normalized = (raw ?? '').toLowerCase();

  if (normalized.contains('deleted')) {
    return ChatMessageKind.deleted;
  }

  if (normalized.contains('voice') || normalized.contains('audio')) {
    return ChatMessageKind.voice;
  }

  if (normalized.contains('attachment') || normalized.contains('asset')) {
    return ChatMessageKind.attachment;
  }

  if (attachment != null && attachment.mimeType.startsWith('audio/')) {
    return ChatMessageKind.voice;
  }

  if (attachment != null) {
    return ChatMessageKind.attachment;
  }

  return ChatMessageKind.text;
}

enum ChatUploadState { none, uploading, uploaded, failed }

ChatUploadState parseChatUploadState(String? raw) {
  switch ((raw ?? '').toUpperCase()) {
    case 'UPLOADING':
      return ChatUploadState.uploading;
    case 'UPLOADED':
      return ChatUploadState.uploaded;
    case 'FAILED':
      return ChatUploadState.failed;
    case 'NONE':
    default:
      return ChatUploadState.none;
  }
}

class ChatAttachment {
  final String assetId;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final double uploadProgress;
  final ChatUploadState uploadState;
  final Duration? duration;
  final int? pixelWidth;
  final int? pixelHeight;

  const ChatAttachment({
    required this.assetId,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    this.uploadProgress = 0,
    this.uploadState = ChatUploadState.none,
    this.duration,
    this.pixelWidth,
    this.pixelHeight,
  });

  bool get isVoice => mimeType.toLowerCase().startsWith('audio/');

  String get readableSize {
    if (sizeBytes <= 0) return '';

    const kb = 1024;
    const mb = kb * 1024;

    if (sizeBytes >= mb) {
      return '${(sizeBytes / mb).toStringAsFixed(1)} MB';
    }

    if (sizeBytes >= kb) {
      return '${(sizeBytes / kb).toStringAsFixed(1)} KB';
    }

    return '$sizeBytes B';
  }

  String get readableDuration {
    final value = duration;

    if (value == null) return '0:00';

    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  ChatAttachment copyWith({
    String? assetId,
    String? fileName,
    String? mimeType,
    int? sizeBytes,
    double? uploadProgress,
    ChatUploadState? uploadState,
    Duration? duration,
    int? pixelWidth,
    int? pixelHeight,
  }) {
    return ChatAttachment(
      assetId: assetId ?? this.assetId,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      uploadState: uploadState ?? this.uploadState,
      duration: duration ?? this.duration,
      pixelWidth: pixelWidth ?? this.pixelWidth,
      pixelHeight: pixelHeight ?? this.pixelHeight,
    );
  }

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    final durationSeconds = _asInt(
      json['duration_seconds'] ?? json['durationSeconds'],
    );

    return ChatAttachment(
      assetId: _asString(json['asset_id'] ?? json['assetId']),
      pixelWidth: _asInt(json['pixel_width']),
      pixelHeight: _asInt(json['pixel_height']),
      fileName: _asString(
        json['file_name'] ??
            json['fileName'] ??
            json['original_filename'] ??
            json['originalFilename'],
      ),
      mimeType: _asString(json['mime_type'] ?? json['mimeType']),
      sizeBytes:
          _asInt(
            json['size_bytes'] ??
                json['sizeBytes'] ??
                json['file_size'] ??
                json['fileSize'],
          ) ??
          0,
      uploadProgress: _asDouble(
        json['upload_progress'] ?? json['uploadProgress'],
      ),
      uploadState: parseChatUploadState(
        _asString(json['upload_state'] ?? json['uploadState']),
      ),
      duration: durationSeconds == null
          ? voiceDurationFromFileName(
              _asString(json['file_name'] ?? json['fileName']),
            )
          : Duration(seconds: durationSeconds),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'asset_id': assetId,
      if (pixelWidth != null) 'pixel_width': pixelWidth,
      if (pixelHeight != null) 'pixel_height': pixelHeight,
      'file_name': fileName,
      'mime_type': mimeType,
      'size_bytes': sizeBytes,
      'upload_progress': uploadProgress,
      'upload_state': uploadState.name,
      if (duration != null) 'duration_seconds': duration!.inSeconds,
    };
  }
}

class ChatReplyPreview {
  final String localId;
  final String senderId;
  final String senderName;

  /// My own message: shown as "You" in the screen's language.
  final bool isMe;
  final String? text;
  final ChatMessageKind kind;
  final String? attachmentFileName;
  final int? seqId;

  const ChatReplyPreview({
    required this.localId,
    required this.senderId,
    required this.senderName,
    this.isMe = false,
    this.text,
    required this.kind,
    this.attachmentFileName,
    this.seqId,
  });

  String get previewText {
    final trimmedText = text?.trim();
    final hasFile =
        attachmentFileName != null && attachmentFileName!.trim().isNotEmpty;

    final media = chatMediaPreviewLabel(
      (trimmedText != null && trimmedText.isNotEmpty)
          ? trimmedText
          : attachmentFileName,
      forceVoice: kind == ChatMessageKind.voice,
      hasAttachment: hasFile || kind == ChatMessageKind.attachment,
    );
    if (media != null) return media;

    if (trimmedText != null && trimmedText.isNotEmpty) {
      return trimmedText;
    }

    if (hasFile) {
      return attachmentFileName!;
    }

    if (kind == ChatMessageKind.deleted) {
      return 'This message was deleted';
    }

    return 'Message';
  }

  factory ChatReplyPreview.fromMessage(ChatMessage message) {
    return ChatReplyPreview(
      localId: message.localId,
      senderId: message.senderId,
      senderName: message.senderName,
      isMe: message.isMe,
      text: message.previewText,
      kind: message.kind,
      attachmentFileName: message.attachment?.fileName,
      seqId: message.seqId,
    );
  }

  factory ChatReplyPreview.fromJson(Map<String, dynamic> json) {
    return ChatReplyPreview(
      localId: _asString(json['local_id'] ?? json['localId']),
      senderId: _asString(json['sender_id'] ?? json['senderId']),
      senderName: _asString(json['sender_name'] ?? json['senderName']),
      text: json['text'] as String?,
      kind: parseChatMessageKind(_asString(json['kind'] ?? json['type'])),
      attachmentFileName:
          json['attachment_file_name'] as String? ??
          json['attachmentFileName'] as String?,
      seqId: _asInt(
        json['seq_id'] ?? json['seqId'] ?? json['replied_to_seq_id'],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'local_id': localId,
      'sender_id': senderId,
      'sender_name': senderName,
      'text': text,
      'kind': kind.name,
      'attachment_file_name': attachmentFileName,
      if (seqId != null) 'seq_id': seqId,
    };
  }
}

/// One member's emoji on a message (backend `reactions[]` /
/// MESSAGE_REACTION).
class ChatReaction {
  final String userId;
  final String emoji;
  final DateTime createdAt;

  const ChatReaction({
    required this.userId,
    required this.emoji,
    required this.createdAt,
  });

  static List<ChatReaction> listFromJson(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw.whereType<Map>())
        if (_asString(item['user_id'] ?? item['userId']).isNotEmpty &&
            _asString(item['emoji']).trim().isNotEmpty)
          ChatReaction(
            userId: _asString(item['user_id'] ?? item['userId']),
            emoji: _asString(item['emoji']).trim(),
            createdAt: _asDateTime(item['created_at'] ?? item['createdAt']),
          ),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ChatReaction && other.userId == userId && other.emoji == emoji;

  @override
  int get hashCode => Object.hash(userId, emoji);
}

/// Reactions of one message grouped per emoji, for the chips under it.
class ChatReactionGroup {
  final String emoji;
  final List<String> userIds;
  final bool mine;

  const ChatReactionGroup({
    required this.emoji,
    required this.userIds,
    required this.mine,
  });

  int get count => userIds.length;

  /// Groups in the order each emoji was first used.
  static List<ChatReactionGroup> of(
    List<ChatReaction> reactions,
    String currentUserId,
  ) {
    final byEmoji = <String, List<String>>{};
    for (final reaction in reactions) {
      final users = byEmoji.putIfAbsent(reaction.emoji, () => []);
      if (!users.contains(reaction.userId)) users.add(reaction.userId);
    }
    return [
      for (final entry in byEmoji.entries)
        ChatReactionGroup(
          emoji: entry.key,
          userIds: entry.value,
          mine: entry.value.contains(currentUserId),
        ),
    ];
  }
}

class ChatMessage {
  final String localId;
  final String? clientLabel;
  final String conversationId;
  final String senderId;
  final String senderName;
  final String senderUsername;
  final String senderAvatar;
  final bool isMe;
  final ChatMessageKind kind;
  final String? text;
  final ChatAttachment? attachment;
  final Uint8List? voiceWaveform;
  final ChatReplyPreview? replyTo;
  final ChatMessageStatus status;
  final int? seqId;
  final DateTime createdAt;
  final DateTime? lastAttemptAt;
  final bool hasAuthoritativeCreatedAt;
  final bool isDeleted;

  /// Sent with "Forward" (backend `is_forwarded`).
  final bool isForwarded;

  /// Changed by its sender after it was sent (backend `is_edited`).
  final bool isEdited;

  /// Emoji reactions, oldest first. Only sent messages carry them.
  final List<ChatReaction> reactions;

  const ChatMessage({
    required this.localId,
    this.clientLabel,
    required this.conversationId,
    required this.senderId,
    required this.senderName,
    this.senderUsername = '',
    this.senderAvatar = '',
    required this.isMe,
    required this.kind,
    this.text,
    this.attachment,
    this.voiceWaveform,
    this.replyTo,
    required this.status,
    this.seqId,
    required this.createdAt,
    this.lastAttemptAt,
    this.hasAuthoritativeCreatedAt = false,
    this.isDeleted = false,
    this.isForwarded = false,
    this.isEdited = false,
    this.reactions = const [],
  });

  /// Deleted before this phone ever received it: see [kUnseenDeletionPrefix].
  bool get isUnseenDeletion =>
      isDeleted && localId.startsWith(kUnseenDeletionPrefix);

  /// Reactions can be added to sent, not deleted messages.
  bool get canReact =>
      seqId != null && !isDeleted && kind != ChatMessageKind.deleted;

  /// Only the sender may edit, and only plain text: an attachment's text
  /// is its file name.
  bool get canEdit =>
      isMe &&
      seqId != null &&
      !isDeleted &&
      kind == ChatMessageKind.text &&
      attachment == null &&
      (text?.trim().isNotEmpty ?? false);

  /// Forwarding re-sends what the server already has: the text and the
  /// uploaded attachment of a sent, not deleted message.
  bool get canForward {
    if (seqId == null || isDeleted || kind == ChatMessageKind.deleted) {
      return false;
    }
    final assetId = attachment?.assetId.trim() ?? '';
    if (assetId.startsWith('local_file:')) return false;
    return assetId.isNotEmpty || (text?.trim().isNotEmpty ?? false);
  }

  DateTime get effectiveLastAttemptAt => lastAttemptAt ?? createdAt;

  static const Duration retryDelayThreshold = Duration(seconds: 30);

  /// A message is eligible for retry if it is the current user's own message,
  /// has not yet been acknowledged by the server (seqId == null), is pending or failed,
  /// and at least 30 seconds have elapsed since the initial or last send attempt.
  bool isEligibleForRetry({
    DateTime? now,
    Duration threshold = retryDelayThreshold,
  }) {
    if (!isMe ||
        isDeleted ||
        kind == ChatMessageKind.deleted ||
        seqId != null) {
      return false;
    }
    if (status != ChatMessageStatus.failed &&
        status != ChatMessageStatus.pending) {
      return false;
    }
    final currentTime = now ?? DateTime.now();
    return currentTime.difference(effectiveLastAttemptAt) >= threshold;
  }

  /// Calculates the remaining wait time before retry becomes eligible.
  Duration remainingRetryDelay({
    DateTime? now,
    Duration threshold = retryDelayThreshold,
  }) {
    final currentTime = now ?? DateTime.now();
    final elapsed = currentTime.difference(effectiveLastAttemptAt);
    final remaining = threshold - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  bool get hasAttachment => attachment != null;

  bool get isVoiceMessage => kind == ChatMessageKind.voice;

  bool get isPending => status == ChatMessageStatus.pending;

  bool get isFailed => status == ChatMessageStatus.failed;

  /// Whether the client may offer deletion for this message.
  ///
  /// The backend authorizes DELETE_MESSAGE by identity/role only (the
  /// message sender, or an admin/owner of the conversation). For sent
  /// messages, the server seq_id is required. For the user's own unsent
  /// or failed messages (seqId == null), client-side local deletion is offered.
  bool get canRequestDeletionFromClient {
    if (isDeleted || kind == ChatMessageKind.deleted) return false;
    if (seqId != null) return true;
    return isMe;
  }

  bool get canDeleteUnsentMessage =>
      isMe && !isDeleted && kind != ChatMessageKind.deleted && seqId == null;

  String get deleteUnavailableReason {
    if (isDeleted || kind == ChatMessageKind.deleted) {
      return 'Message is already deleted';
    }

    if (!isMe && seqId == null) {
      return 'Cannot delete another user\'s unsent message';
    }

    return '';
  }

  String get previewText {
    if (isDeleted || kind == ChatMessageKind.deleted) {
      return 'This message was deleted';
    }

    final trimmedText = text?.trim();

    final media = chatMediaPreviewLabel(
      (trimmedText != null && trimmedText.isNotEmpty)
          ? trimmedText
          : attachment?.fileName,
      duration: attachment?.duration,
      forceVoice:
          kind == ChatMessageKind.voice || (attachment?.isVoice ?? false),
      hasAttachment: attachment != null,
    );
    if (media != null) return media;

    if (trimmedText != null && trimmedText.isNotEmpty) {
      return trimmedText;
    }

    if (attachment != null) {
      return '📎 Attachment';
    }

    return 'Message';
  }

  String get shortLocalId {
    final compact = localId.replaceAll('-', '');
    final short = compact.length <= 8 ? compact : compact.substring(0, 8);

    return 'local#$short';
  }

  String get timelineIdLabel {
    if (seqId != null) {
      return 'seq#$seqId';
    }

    return clientLabel ?? shortLocalId;
  }

  /// In-chat search: the message's own text only (like WhatsApp). Sender
  /// names, ids, file names, replied-to text and placeholders such as
  /// "Voice message" are not searched, and deleted messages never match.
  bool matchesQuery(String query) {
    if (isDeleted || kind == ChatMessageKind.deleted) return false;
    final body = text;
    if (body == null || body.isEmpty) return false;
    return containsSearchMatch(MessageFormat.of(body).text, query);
  }

  ChatMessage copyWith({
    String? localId,
    String? clientLabel,
    String? conversationId,
    String? senderId,
    String? senderName,
    String? senderUsername,
    String? senderAvatar,
    bool? isMe,
    ChatMessageKind? kind,
    String? text,
    ChatAttachment? attachment,
    Uint8List? voiceWaveform,
    ChatReplyPreview? replyTo,
    ChatMessageStatus? status,
    int? seqId,
    DateTime? createdAt,
    DateTime? lastAttemptAt,
    bool? hasAuthoritativeCreatedAt,
    bool? isDeleted,
    bool? isForwarded,
    bool? isEdited,
    List<ChatReaction>? reactions,
  }) {
    return ChatMessage(
      localId: localId ?? this.localId,
      clientLabel: clientLabel ?? this.clientLabel,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderUsername: senderUsername ?? this.senderUsername,
      senderAvatar: senderAvatar ?? this.senderAvatar,
      isMe: isMe ?? this.isMe,
      kind: kind ?? this.kind,
      text: text ?? this.text,
      attachment: attachment ?? this.attachment,
      voiceWaveform: voiceWaveform ?? this.voiceWaveform,
      replyTo: replyTo ?? this.replyTo,
      status: status ?? this.status,
      seqId: seqId ?? this.seqId,
      createdAt: createdAt ?? this.createdAt,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      hasAuthoritativeCreatedAt:
          hasAuthoritativeCreatedAt ?? this.hasAuthoritativeCreatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      isForwarded: isForwarded ?? this.isForwarded,
      isEdited: isEdited ?? this.isEdited,
      reactions: reactions ?? this.reactions,
    );
  }

  /// Matches gateway message payload inside PUSH_MESSAGE / BATCH_PUSH.
  factory ChatMessage.fromGatewayMessage(
    Map<String, dynamic> json, {
    required String currentUserId,
    ChatMessageStatus status = ChatMessageStatus.sent,
  }) {
    final nested = json['message'];
    final map = nested is Map ? Map<String, dynamic>.from(nested) : json;

    final attachmentId = _asString(map['asset_id'] ?? map['assetId']);
    final senderId = _asString(map['sender_id'] ?? map['senderId']);
    final repliedTo = _asInt(map['replied_to_seq_id'] ?? map['repliedToSeqId']);
    final text = map['text'] as String?;
    // A message with no caption carries its file name as text: a voice
    // note's length and wave travel in that name, so they show the moment
    // it arrives, before any download (as messages loaded from storage do).
    final nameFromText = text != null && looksLikeFileName(text)
        ? text.trim()
        : null;

    final attachment = attachmentId.isEmpty
        ? null
        : ChatAttachment(
            assetId: attachmentId,
            fileName: nameFromText ?? attachmentId,
            mimeType: '',
            sizeBytes: 0,
            uploadState: ChatUploadState.uploaded,
            duration: voiceDurationFromFileName(text),
          );

    final rawCreatedAt = map['created_at'] ?? map['createdAt'];
    final bool hasAuthoritativeCreatedAt =
        rawCreatedAt != null &&
        rawCreatedAt.toString().trim().isNotEmpty &&
        DateTime.tryParse(rawCreatedAt.toString().trim()) != null;

    if (!hasAuthoritativeCreatedAt) {
      debugPrint(
        'CHAT_DIAG: gateway message local_id='
        '${_asString(map['local_id'] ?? map['localId'])} '
        'seq_id=${_asString(map['seq_id'] ?? map['seqId'])} has '
        '${rawCreatedAt == null ? 'no created_at field' : 'an unparseable created_at ("$rawCreatedAt")'} '
        '— falling back to receive time (DateTime.now()) instead of the '
        'true send time. Raw keys present: ${map.keys.toList()}',
      );
    }

    return ChatMessage(
      localId: _asString(map['local_id'] ?? map['localId']),
      conversationId: _asString(
        map['conversation_id'] ?? map['conversationId'],
      ),
      senderId: senderId,
      senderName: _asString(map['sender_name'] ?? map['senderName']),
      senderUsername: _asString(
        map['sender_username'] ?? map['senderUsername'],
      ),
      senderAvatar: _asString(map['sender_avatar'] ?? map['senderAvatar']),
      isMe: senderId == currentUserId,
      kind: parseChatMessageKind(
        _asString(map['kind'] ?? map['message_kind']),
        attachment: attachment,
      ),
      text: text,
      attachment: attachment,
      voiceWaveform: attachment == null
          ? null
          : voiceWaveformFromFileName(text),
      replyTo: repliedTo == null
          ? null
          : ChatReplyPreview(
              localId: '',
              senderId: '',
              senderName: '',
              kind: ChatMessageKind.text,
              seqId: repliedTo,
            ),
      status: status,
      seqId: _asInt(map['seq_id'] ?? map['seqId']),
      createdAt: _asDateTime(rawCreatedAt),
      hasAuthoritativeCreatedAt: hasAuthoritativeCreatedAt,
      isForwarded: _asBool(map['is_forwarded'] ?? map['isForwarded'], false),
      isEdited: _asBool(map['is_edited'] ?? map['isEdited'], false),
      reactions: ChatReaction.listFromJson(map['reactions']),
    );
  }

  factory ChatMessage.fromJson(
    Map<String, dynamic> json, {
    String? currentUserId,
  }) {
    final attachmentJson = json['attachment'];

    final attachment = attachmentJson is Map<String, dynamic>
        ? ChatAttachment.fromJson(attachmentJson)
        : null;

    final replyJson = json['reply_to'] ?? json['replyTo'];

    final replyTo = replyJson is Map<String, dynamic>
        ? ChatReplyPreview.fromJson(replyJson)
        : null;

    final senderId = _asString(json['sender_id'] ?? json['senderId']);

    final rawKind = _asString(json['kind'] ?? json['type']);

    final isDeleted =
        json['is_deleted'] as bool? ??
        json['isDeleted'] as bool? ??
        rawKind.toLowerCase().contains('deleted');

    return ChatMessage(
      localId: _asString(json['local_id'] ?? json['localId']),
      clientLabel:
          json['client_label'] as String? ?? json['clientLabel'] as String?,
      conversationId: _asString(
        json['conversation_id'] ?? json['conversationId'],
      ),
      senderId: senderId,
      senderName: _asString(json['sender_name'] ?? json['senderName']),
      senderUsername: _asString(
        json['sender_username'] ?? json['senderUsername'],
      ),
      senderAvatar: _asString(json['sender_avatar'] ?? json['senderAvatar']),
      isMe:
          json['is_me'] as bool? ??
          json['isMe'] as bool? ??
          (currentUserId != null && senderId == currentUserId),
      kind: parseChatMessageKind(
        rawKind,
        isDeleted: isDeleted,
        attachment: attachment,
      ),
      text: json['text'] as String?,
      attachment: attachment,
      replyTo: replyTo,
      status: parseChatMessageStatus(_asString(json['status'])),
      seqId: _asInt(json['seq_id'] ?? json['seqId']),
      createdAt: _asDateTime(json['created_at'] ?? json['createdAt']),
      isDeleted: isDeleted,
    );
  }

  /// WebSocket SEND_MESSAGE frame.
  ///
  /// Do not send `reply_to`. Optional reply uses `replied_to_seq_id`.
  Map<String, dynamic> toSendMessageFrame() {
    return {
      'type': 'SEND_MESSAGE',
      'local_id': localId,
      'conversation_id': conversationId,
      'text': text ?? '',
      'created_at': createdAt.toUtc().toIso8601String(),
      if (attachment != null && attachment!.assetId.isNotEmpty)
        'asset_id': attachment!.assetId,
      if (replyTo?.seqId != null) 'replied_to_seq_id': replyTo!.seqId,
    };
  }

  MessageRow toRow() {
    return MessageRow(
      localId: localId,
      conversationId: conversationId,
      senderId: senderId,
      seqId: seqId,
      text: text,
      assetId: attachment?.assetId,
      replyToSeqId: replyTo?.seqId,
      durationMs: attachment?.duration?.inMilliseconds,
      voiceWaveform: voiceWaveform,
      isForwarded: isForwarded,
      isEdited: isEdited,
      status: isDeleted ? 'DELETED' : status.backendValue,
      createdAt: createdAt.toUtc().toIso8601String(),
      updatedAt: (lastAttemptAt ?? createdAt).toUtc().toIso8601String(),
    );
  }

  factory ChatMessage.fromRow(
    MessageRow row, {
    required String currentUserId,
    Map<String, String> names = const {},
  }) {
    final attachmentId = row.assetId ?? '';
    final ChatUploadState uploadState;
    if (attachmentId.startsWith('local_file:')) {
      final normStatus = row.status.toUpperCase();
      if (normStatus == 'PENDING') {
        uploadState = ChatUploadState.uploading;
      } else if (normStatus == 'FAILED') {
        uploadState = ChatUploadState.failed;
      } else {
        uploadState = ChatUploadState.uploaded;
      }
    } else {
      uploadState = ChatUploadState.uploaded;
    }

    final attachment = attachmentId.isEmpty
        ? null
        : ChatAttachment(
            assetId: attachmentId,
            fileName: attachmentId,
            mimeType: '',
            sizeBytes: 0,
            uploadState: uploadState,
            duration: row.durationMs == null
                ? voiceDurationFromFileName(row.text)
                : Duration(milliseconds: row.durationMs!),
          );

    final repliedTo = row.replyToSeqId;
    final isDeleted = row.status.toUpperCase() == 'DELETED';
    // The sender's waveform travels in the voice note's name: drawn as soon
    // as the message arrives, before any download.
    final voiceWaveform = row.voiceWaveform ??
        (attachment == null ? null : voiceWaveformFromFileName(row.text));

    return ChatMessage(
      localId: row.localId,
      conversationId: row.conversationId,
      senderId: row.senderId,
      senderName: names[row.senderId] ?? '',
      senderUsername: '',
      senderAvatar: '',
      isMe: row.senderId == currentUserId,
      kind: isDeleted
          ? ChatMessageKind.deleted
          : attachment != null && (voiceWaveform?.isNotEmpty ?? false)
          ? ChatMessageKind.voice
          : parseChatMessageKind(null, attachment: attachment),
      text: row.text,
      attachment: attachment,
      voiceWaveform: isDeleted ? null : voiceWaveform,
      replyTo: repliedTo == null
          ? null
          : ChatReplyPreview(
              localId: '',
              senderId: '',
              senderName: '',
              kind: ChatMessageKind.text,
              seqId: repliedTo,
            ),
      status: parseChatMessageStatus(row.status),
      seqId: row.seqId,
      createdAt: _asDateTime(row.createdAt),
      lastAttemptAt:
          parseServerDateTime(row.updatedAt) ?? _asDateTime(row.createdAt),
      isDeleted: isDeleted,
      isForwarded: !isDeleted && row.isForwarded,
      isEdited: !isDeleted && row.isEdited,
    );
  }
}

/// Ordering used to guard against stale/out-of-order WebSocket events
/// downgrading a message's already-more-advanced status.
extension _ChatMessageStatusRank on ChatMessageStatus {
  int get _rank {
    switch (this) {
      case ChatMessageStatus.pending:
        return 0;
      // FAILED must outrank PENDING: mergeChatMessageStatus(pending,
      // failed) has to resolve to failed, otherwise a SEND_ACK{FAILED}
      // leaves the in-memory bubble stuck on "sending" forever while the
      // DB row already says FAILED. It must stay below SENT/DELIVERED/READ
      // so a late or spurious FAILED can never regress an advanced state.
      // DB-level transitions are guarded separately in MessagesDao and are
      // unaffected by this rank.
      case ChatMessageStatus.failed:
        return 1;
      case ChatMessageStatus.sent:
        return 2;
      case ChatMessageStatus.delivered:
        return 3;
      case ChatMessageStatus.read:
        return 4;
    }
  }
}

/// Resolves what a message's status should become when [incoming] status
/// evidence arrives on top of [current].
ChatMessageStatus mergeChatMessageStatus(
  ChatMessageStatus current,
  ChatMessageStatus incoming,
) {
  return incoming._rank > current._rank ? incoming : current;
}

/// The length shown on a voice note just recorded: the file's own length
/// when it is plausible, else the time the recorder ran. Never under 1 s
/// (a "0:00" note looks broken).
/// The file name a voice note is sent under: its length, and the waveform
/// drawn while recording, are in the name
/// (`voice_<time>_<ms>ms_w<waveform>.m4a`, the waveform as base64url). The
/// message's text is this name, and it reaches the other phone with the
/// message, so the length and the waveform show at once instead of after
/// the recording is downloaded and decoded (the backend has no duration or
/// waveform field; it accepts names up to 250 characters, and 24 bars take
/// 32).
String voiceNoteFileName(
  DateTime at,
  Duration duration, {
  Uint8List? waveform,
}) {
  final bars = waveform == null || waveform.isEmpty || waveform.length > 64
      ? ''
      : '_w${base64Url.encode(waveform).replaceAll('=', '')}';
  return 'voice_${at.millisecondsSinceEpoch}_${duration.inMilliseconds}ms'
      '$bars.m4a';
}

final RegExp _voiceNameDuration = RegExp(
  r'^voice_\d+_(\d+)ms(?:_w([A-Za-z0-9_-]{2,86}))?\.m4a$',
);

/// The waveform written into a voice note's file name by
/// [voiceNoteFileName], or null for any other name.
Uint8List? voiceWaveformFromFileName(String? name) {
  final encoded =
      _voiceNameDuration.firstMatch((name ?? '').trim())?.group(2);
  if (encoded == null) return null;
  try {
    final bytes = base64Url.decode(
      encoded.padRight((encoded.length + 3) ~/ 4 * 4, '='),
    );
    return bytes.isEmpty || bytes.length > 64 ? null : bytes;
  } on FormatException {
    return null;
  }
}

/// The length written into a voice note's file name by [voiceNoteFileName],
/// or null for any other name (older notes, other files).
Duration? voiceDurationFromFileName(String? name) {
  final match = _voiceNameDuration.firstMatch((name ?? '').trim());
  if (match == null) return null;
  final ms = int.tryParse(match.group(1)!);
  if (ms == null || ms <= 0 || ms > const Duration(hours: 6).inMilliseconds) {
    return null;
  }
  return Duration(milliseconds: ms);
}

Duration voiceNoteDuration({Duration? fromFile, required Duration recorded}) {
  const minimum = Duration(seconds: 1);
  Duration pick;
  if (fromFile != null &&
      fromFile >= const Duration(milliseconds: 500) &&
      // A header written mid-recording can claim far less than was recorded.
      (recorded < const Duration(seconds: 2) || fromFile >= recorded * .5)) {
    pick = fromFile;
  } else {
    pick = recorded;
  }
  return pick < minimum ? minimum : pick;
}

/// Parses the total playback duration out of an ISO-BMFF / MP4 container
/// (.m4a voice notes) by walking the top-level boxes, locating the `moov`
/// box, and reading its `mvhd` (movie header) atom — the same duration
/// source every audio player uses.
///
/// Returns null when the bytes are not an MP4 container, when no usable
/// `mvhd` is found, or when the header carries the "duration unknown"
/// sentinel. Pure byte parsing: no plugins, no audio decoding, no network.
/// Used by the lazy-duration policy — a duration is only ever computed
/// from bytes that are already local.
Duration? parseM4aDuration(List<int> bytes) {
  if (bytes.length < 8) return null;

  int readU32(int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];

  int readU64(int offset) => (readU32(offset) << 32) | readU32(offset + 4);

  // Walk the top-level boxes: [size(4) type(4) payload…].
  // size == 0 → box extends to EOF; size == 1 → 64-bit size follows.
  var offset = 0;
  while (offset + 8 <= bytes.length) {
    final size32 = readU32(offset);
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));

    var boxSize = size32;
    var headerSize = 8;

    if (size32 == 1) {
      if (offset + 16 > bytes.length) return null;
      boxSize = readU64(offset + 8);
      headerSize = 16;
    } else if (size32 == 0) {
      boxSize = bytes.length - offset;
    }

    if (boxSize < headerSize || offset + boxSize > bytes.length) return null;

    if (type == 'moov') {
      // Scan the moov children for the mvhd (movie header) atom.
      var child = offset + headerSize;
      final moovEnd = offset + boxSize;

      while (child + 8 <= moovEnd) {
        final childSize = readU32(child);
        final childType = String.fromCharCodes(
          bytes.sublist(child + 4, child + 8),
        );

        if (childSize < 8 || child + childSize > moovEnd) return null;

        if (childType == 'mvhd') {
          final p = child + 8; // first byte after the box header

          if (p >= moovEnd) return null;

          final version = bytes[p];

          int timescale;
          int duration;

          if (version == 1) {
            // version+flags(4) created(8) modified(8) timescale(4)
            // duration(8)
            if (p + 32 > child + childSize) return null;
            timescale = readU32(p + 20);
            duration = readU64(p + 24);
          } else {
            // version+flags(4) created(4) modified(4) timescale(4)
            // duration(4)
            if (p + 20 > child + childSize) return null;
            timescale = readU32(p + 12);
            duration = readU32(p + 16);
          }

          // 0 or the all-ones sentinel means "duration unknown". A
          // wrapped negative 64-bit read also lands here.
          if (timescale <= 0 || duration <= 0) return null;
          if (duration == 0xFFFFFFFF) return null;

          final ms = (duration * 1000) ~/ timescale;
          if (ms <= 0 || ms > 24 * 60 * 60 * 1000) return null;

          return Duration(milliseconds: ms);
        }

        child += childSize;
      }

      return null;
    }

    offset += boxSize;
  }

  return null;
}

/// A voice note's length and waveform from an asset's `metadata_json`
/// (the backend stores what the sender's phone measured at record time):
/// `duration_ms` (or `duration_seconds`) and `waveform` (base64 bytes or
/// a list of 0..255 numbers). Missing or invalid parts come back null.
({Duration? duration, Uint8List? waveform}) parseVoiceAssetMetadata(
  dynamic metadata,
) {
  Map<String, dynamic>? map;
  if (metadata is Map) {
    map = Map<String, dynamic>.from(metadata);
  } else if (metadata is String && metadata.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(metadata);
      if (decoded is Map) map = Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  if (map == null) return (duration: null, waveform: null);
  // The assets service keeps them under `audio` (`{source, audio: {...}}`);
  // older assets had them at the top level.
  final audio = map['audio'];
  if (audio is Map) map = Map<String, dynamic>.from(audio);

  Duration? duration;
  final ms = num.tryParse('${map['duration_ms'] ?? map['durationMs'] ?? ''}');
  final seconds = num.tryParse(
    '${map['duration_seconds'] ?? map['durationSeconds'] ?? ''}',
  );
  if (ms != null && ms > 0 && ms <= 3600000) {
    duration = Duration(milliseconds: ms.round());
  } else if (seconds != null && seconds > 0 && seconds <= 3600) {
    duration = Duration(milliseconds: (seconds * 1000).round());
  }

  Uint8List? waveform;
  final raw = map['waveform'];
  try {
    if (raw is String && raw.isNotEmpty) {
      waveform = base64Decode(base64.normalize(raw));
    } else if (raw is List) {
      waveform = Uint8List.fromList([
        for (final v in raw) (num.tryParse('$v') ?? 0).clamp(0, 255).round(),
      ]);
    }
  } catch (_) {
    waveform = null;
  }
  // Our bubble draws up to 64 bars; anything else is not a waveform.
  if (waveform != null && (waveform.length < 8 || waveform.length > 64)) {
    waveform = null;
  }
  return (duration: duration, waveform: waveform);
}

/// The longest side, and the longest video, the assets service accepts.
const _maxPictureSide = 16384;
const maxVideoLength = Duration(hours: 4);

bool isPictureSize(int? width, int? height) =>
    width != null &&
    height != null &&
    width > 0 &&
    height > 0 &&
    width <= _maxPictureSide &&
    height <= _maxPictureSide;

/// A photo's or video's size, and a video's length, from an asset's
/// `metadata` (`{source, image: {...}}` or `{source, video: {...}}`).
/// Missing or invalid parts come back null.
({int? width, int? height, Duration? duration}) parsePictureAssetMetadata(
  dynamic metadata,
) {
  const nothing = (width: null, height: null, duration: null);
  var map = metadata;
  if (map is String) {
    try {
      map = jsonDecode(map);
    } catch (_) {
      return nothing;
    }
  }
  if (map is! Map) return nothing;
  final video = map['video'];
  final picture = video ?? map['image'];
  if (picture is! Map) return nothing;
  int? number(String key) => num.tryParse('${picture[key] ?? ''}')?.round();

  final width = number('width');
  final height = number('height');
  final sized = isPictureSize(width, height);
  final ms = video == null ? null : number('duration_ms');
  return (
    width: sized ? width : null,
    height: sized ? height : null,
    duration: ms != null && ms > 0 && ms <= maxVideoLength.inMilliseconds
        ? Duration(milliseconds: ms)
        : null,
  );
}

/// [incoming] (a live push, which knows little) merged over [current]
/// (what this phone already had): nothing known is lost, such as a voice
/// note's length or the real file name and type.
ChatAttachment? mergeIncomingAttachment(
  ChatAttachment? current,
  ChatAttachment? incoming,
) {
  if (incoming == null) return current;
  if (current == null) return incoming;
  bool unknownName(String n) =>
      n.trim().isEmpty || n.trim() == incoming.assetId.trim();
  return incoming.copyWith(
    fileName: unknownName(incoming.fileName) ? current.fileName : null,
    mimeType: incoming.mimeType.trim().isEmpty ? current.mimeType : null,
    sizeBytes: incoming.sizeBytes <= 0 ? current.sizeBytes : null,
    duration: incoming.duration ?? current.duration,
    pixelWidth: incoming.pixelWidth ?? current.pixelWidth,
    pixelHeight: incoming.pixelHeight ?? current.pixelHeight,
  );
}

/// The voice note to play once [finishedLocalId] ends: the very next
/// message, when it is a voice note too. As on WhatsApp, a run of voice
/// notes plays one after another and stops at anything else. [messages]
/// are in chat order, oldest first.
ChatMessage? nextVoiceNoteAfter(
  List<ChatMessage> messages,
  String finishedLocalId,
) {
  final index = messages.indexWhere((m) => m.localId == finishedLocalId);
  if (index < 0 || index + 1 >= messages.length) return null;
  final next = messages[index + 1];
  if (next.isDeleted ||
      next.kind == ChatMessageKind.deleted ||
      !next.isVoiceMessage ||
      next.attachment == null) {
    return null;
  }
  return next;
}
