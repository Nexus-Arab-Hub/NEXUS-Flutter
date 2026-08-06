import '../utils/date_formatting.dart';

/// Aggregate payload for the whole Home screen.
/// Matches a single `GET /home` response so the screen can load
/// everything with one request.
class HomeData {
  final String userName;
  final String avatarUrl;
  final bool hasUnreadNotifications;
  
  final List<DeadlineItem> upcomingDeadlines;
  final List<Announcement> announcements;
  

  HomeData({
    required this.userName,
    required this.avatarUrl,
    required this.hasUnreadNotifications,
    
    required this.upcomingDeadlines,
    required this.announcements,
    
  });

  factory HomeData.fromJson(Map<String, dynamic> json) {
    return HomeData(
      userName: json['userName'] as String? ?? 'Student',
      avatarUrl:
          json['avatarUrl'] as String? ?? 'https://i.pravatar.cc/150?img=32',
      hasUnreadNotifications:
          json['hasUnreadNotifications'] as bool? ?? false,

      upcomingDeadlines: (json['upcomingDeadlines'] as List<dynamic>? ?? [])
          .map((e) => DeadlineItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      announcements: (json['announcements'] as List<dynamic>? ?? [])
          .map((e) => Announcement.fromJson(e as Map<String, dynamic>))
          .toList(),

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
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      location: json['location'] as String? ?? '',
      startTime: DateTime.parse(json['startTime'] as String),
      endTime: DateTime.parse(json['endTime'] as String),
      isActive: json['isActive'] as bool? ?? false,
    );
  }
}

class DeadlineItem {
  final String id;
  final String title;
  final DateTime dueDate;

  DeadlineItem({
    required this.id,
    required this.title,
    required this.dueDate,
  });

  bool get isUrgent => isDeadlineUrgent(dueDate);
  String get timeRemainingLabel => formatDeadlineRemaining(dueDate);
  String get monthLabel => monthAbbrev(dueDate.month);
  String get dayLabel => dueDate.day.toString();

  factory DeadlineItem.fromJson(Map<String, dynamic> json) {
    return DeadlineItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      dueDate: DateTime.parse(json['dueDate'] as String),
    );
  }
}

class Announcement {
  final String category;
  final String title;
  final String body;
  final DateTime postedAt;

  Announcement({
    required this.category,
    required this.title,
    required this.body,
    required this.postedAt,
  });

  String get postedAgoLabel => formatTimeAgo(postedAt);

  factory Announcement.fromJson(Map<String, dynamic> json) {
    return Announcement(
      category: json['category'] as String? ?? 'ANNOUNCEMENT',
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      postedAt: DateTime.parse(json['postedAt'] as String),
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
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      imageUrl: json['imageUrl'] as String? ?? '',
    );
  }
}