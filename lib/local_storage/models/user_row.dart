/// Fields match users.v1.User / users.v1.UserSummary (proto/users/v1/users.proto).
/// A summary response only fills id/username/displayName/phone/profileImageId/
/// accountBadge; the rest stay null until a full profile is fetched.
///
/// profileImageId is an Assets Service asset id, not a URL. Do not put a
/// download URL in this column - presigned URLs expire, asset ids do not.
/// Look up the actual cached file via asset_cache using this id.
class UserRow {
  final String id;
  final String? username;
  final String? displayName;
  final String? phone;
  final String? email;
  final String? profileImageId;
  final String? bio;
  final String? bioStatus;
  final String? accountBadge;
  final int? friendsCount;
  final int? followersCount;
  final int? followingCount;
  final int? postsCount;
  final String? birthDate;
  final String? createdAt;
  final String? updatedAt;
  final String fetchedAt;

  const UserRow({
    required this.id,
    this.username,
    this.displayName,
    this.phone,
    this.email,
    this.profileImageId,
    this.bio,
    this.bioStatus,
    this.accountBadge,
    this.friendsCount,
    this.followersCount,
    this.followingCount,
    this.postsCount,
    this.birthDate,
    this.createdAt,
    this.updatedAt,
    required this.fetchedAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'phone': phone,
        'email': email,
        'profile_image_id': profileImageId,
        'bio': bio,
        'bio_status': bioStatus,
        'account_badge': accountBadge,
        'friends_count': friendsCount,
        'followers_count': followersCount,
        'following_count': followingCount,
        'posts_count': postsCount,
        'birth_date': birthDate,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'fetched_at': fetchedAt,
      };

  factory UserRow.fromMap(Map<String, Object?> map) => UserRow(
        id: map['id'] as String,
        username: map['username'] as String?,
        displayName: map['display_name'] as String?,
        phone: map['phone'] as String?,
        email: map['email'] as String?,
        profileImageId: map['profile_image_id'] as String?,
        bio: map['bio'] as String?,
        bioStatus: map['bio_status'] as String?,
        accountBadge: map['account_badge'] as String?,
        friendsCount: map['friends_count'] as int?,
        followersCount: map['followers_count'] as int?,
        followingCount: map['following_count'] as int?,
        postsCount: map['posts_count'] as int?,
        birthDate: map['birth_date'] as String?,
        createdAt: map['created_at'] as String?,
        updatedAt: map['updated_at'] as String?,
        fetchedAt: map['fetched_at'] as String,
      );
}
