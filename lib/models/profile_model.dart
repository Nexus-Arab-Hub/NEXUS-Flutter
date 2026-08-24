class UserProfile {
  final String id;
  final String username;
  final String displayName;
  final String email;
  final String phone;
  final String profileImageUrl;
  final String bio;
  final String bioStatus;
  final String birthDate;
  final int friendsCount;
  final int followersCount;
  final int followingCount;
  final int postsCount;

  UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    required this.email,
    required this.phone,
    required this.profileImageUrl,
    required this.bio,
    required this.bioStatus,
    required this.birthDate,
    required this.friendsCount,
    required this.followersCount,
    required this.followingCount,
    required this.postsCount,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      profileImageUrl:
          json['profile_image_url']?.toString() ?? '',
      bio: json['bio']?.toString() ?? '',
      bioStatus:
          json['bio_status']?.toString() ?? '',
      birthDate:
          json['birth_date']?.toString() ?? '',
      friendsCount:
          (json['friends_count'] as num?)?.toInt() ?? 0,
      followersCount:
          (json['followers_count'] as num?)?.toInt() ?? 0,
      followingCount:
          (json['following_count'] as num?)?.toInt() ?? 0,
      postsCount:
          (json['posts_count'] as num?)?.toInt() ?? 0,
    );
  }
}