class PrivacySettingsRow {
  final String userId;
  final int avatarVisibility;
  final int emailVisibility;
  final int lastSeenVisibility;
  final bool readReceiptsEnabled;
  final bool findByUsername;
  final String cachedAt;

  const PrivacySettingsRow({
    required this.userId,
    this.avatarVisibility = 0,
    this.emailVisibility = 0,
    this.lastSeenVisibility = 0,
    this.readReceiptsEnabled = true,
    this.findByUsername = true,
    required this.cachedAt,
  });

  Map<String, Object?> toMap() => {
        'user_id': userId,
        'avatar_visibility': avatarVisibility,
        'email_visibility': emailVisibility,
        'last_seen_visibility': lastSeenVisibility,
        'read_receipts_enabled': readReceiptsEnabled ? 1 : 0,
        'find_by_username': findByUsername ? 1 : 0,
        'cached_at': cachedAt,
      };

  factory PrivacySettingsRow.fromMap(Map<String, Object?> map) =>
      PrivacySettingsRow(
        userId: map['user_id'] as String,
        avatarVisibility: (map['avatar_visibility'] as num?)?.toInt() ?? 0,
        emailVisibility: (map['email_visibility'] as num?)?.toInt() ?? 0,
        lastSeenVisibility: (map['last_seen_visibility'] as num?)?.toInt() ?? 0,
        readReceiptsEnabled:
            (map['read_receipts_enabled'] as num?)?.toInt() == 1,
        findByUsername: (map['find_by_username'] as num?)?.toInt() == 1,
        cachedAt: map['cached_at'] as String? ?? '',
      );
}
