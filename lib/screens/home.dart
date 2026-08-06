import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../services/home_service.dart';
import '../utils/date_formatting.dart';

import 'profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final HomeService _service = LocalHomeService();
  late Future<HomeData> _homeDataFuture;

  @override
  void initState() {
    super.initState();
    _homeDataFuture = _service.fetchHomeData();
  }

  void _retryLoad() {
    setState(() {
      _homeDataFuture = _service.fetchHomeData();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HomeData>(
      future: _homeDataFuture,
      builder: (context, snapshot) {
        final bool isLoading =
            snapshot.connectionState == ConnectionState.waiting;
        final bool hasError = snapshot.hasError;
        final HomeData? data = snapshot.data;

        return Scaffold(
          backgroundColor: const Color(0xFFFAF9FC), // surface background

          // --- AppBar ---
          appBar: AppBar(
            backgroundColor: const Color(0xFFFAF9FC),
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: Padding(
              padding: const EdgeInsets.only(left: 16.0, top: 12, bottom: 12),
              child:
                  Image.asset('assets/images/logo.jpeg', fit: BoxFit.contain),
            ),
            title: const Text(
              'Home',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 18,
              ),
            ),
            centerTitle: true,
actions: [

              Stack(
                alignment: Alignment.topRight,
                children: [
                  IconButton(
                    icon: const Icon(Icons.notifications_none_rounded,
                        color: Color(0xFF1A1C1E)),
                    onPressed: () {},
                  ),
                  if (data?.hasUnreadNotifications ?? false)
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: Color(0xFF9E222C),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16.0, left: 8.0),
                child: ClipOval(
                  child: InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ProfileScreen(),
                        ),
                      );
                    },
                    child: CircleAvatar(
                      radius: 18,
                      backgroundImage: AssetImage(
                        data?.avatarUrl ?? 'assets/images/avatar.jpg',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // --- Body ---
          body: Stack(
            children: [
              if (isLoading)
                _buildLoadingState()
              else if (hasError)
                _buildErrorState(snapshot.error)
              else
                SingleChildScrollView(
                  padding: const EdgeInsets.only(
                      left: 20, right: 20, bottom: 90, top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Header (Greeting & Date)
                      _buildGreetingSection(
                        userName: data!.userName,
                        dateText: formatGreetingDate(DateTime.now()),
                      ),

                      const SizedBox(height: 20),
              

                      // 4. Upcoming Deadlines
                      _buildUpcomingDeadlines(data.upcomingDeadlines),

                      const SizedBox(height: 28),

                      // 5. Announcements
                      _buildAnnouncements(data.announcements),

                      const SizedBox(height: 28),

                    ],
                  ),
                ),

              // Floating AI Assist Pill
              Positioned(
                bottom: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1D262E),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome_rounded,
                            color: Colors.white, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Ready to excel today?',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ==================== LOADING / ERROR STATES ====================

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(
        color: Color(0xFF7D0418),
      ),
    );
  }

  Widget _buildErrorState(Object? error) {
    final message = error is HomeServiceException
        ? error.message
        : 'Something went wrong. Please try again.';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded,
                size: 40, color: Color(0xFF8C706F)),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF556066),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _retryLoad,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7D0418),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyRow(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, color: Color(0xFF838786)),
      ),
    );
  }

  // ==================== WIDGET BUILDERS ====================

// 1. Greeting
  Widget _buildGreetingSection(
      {required String userName, required String dateText}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE3F2FD), Color(0xFFD6EAF8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7D0418).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hello, $userName',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.calendar_month_outlined,
                              size: 14,
                              color: Color(0xFF7D0418)),
                          const SizedBox(width: 6),
                          Text(
                            dateText,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF7D0418),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.wb_sunny_rounded,
                color: Color(0xFF7D0418), size: 22),
          ),
        ],
      ),
    );
  }

  // 4. Upcoming Deadlines
  Widget _buildUpcomingDeadlines(List<DeadlineItem> deadlines) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Upcoming Deadlines',
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1A1C1E)),
            ),
            TextButton(
              onPressed: () {},
              child: const Text('View All',
                  style: TextStyle(
                      color: Color(0xFF7D0418),
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (deadlines.isEmpty)
          _buildEmptyRow('No upcoming deadlines. You\'re all caught up!')
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: deadlines.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _deadlineItem(deadlines[index]),
          ),
      ],
    );
  }

  Widget _deadlineItem(DeadlineItem deadline) {
    final isUrgent = deadline.isUrgent;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:Color.fromARGB(255, 207, 205, 207),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isUrgent
                  ? const Color(0xFFFFDAD6)
                  : const Color(0xFFEEEDF0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(deadline.monthLabel,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isUrgent
                            ? const Color(0xFF93000A)
                            : const Color(0xFF556066))),
                Text(deadline.dayLabel,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isUrgent
                            ? const Color(0xFF93000A)
                            : const Color(0xFF1A1C1E))),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(deadline.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xFF1A1C1E))),
                const SizedBox(height: 2),
                Text(deadline.timeRemainingLabel,
                    style: const TextStyle(
                        fontSize: 13, color: Color.fromARGB(255, 44, 45, 45))),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Color(0xFF8C706F)),
        ],
      ),
    );
  }

  // 5. Announcements
  Widget _buildAnnouncements(List<Announcement> announcements) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Announcements',
          style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1C1E)),
        ),
        const SizedBox(height: 12),
        if (announcements.isEmpty)
          _buildEmptyRow('No new announcements right now.')
        else
          _announcementCard(announcements.first),
      ],
    );
  }

  Widget _announcementCard(Announcement announcement) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.fromARGB(255, 207, 205, 207),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.campaign_outlined,
                      color: Color(0xFF7D0418), size: 20),
                  const SizedBox(width: 8),
                  Text(announcement.category,
                      style: const TextStyle(
                          color: Color(0xFF7D0418),
                          fontSize: 11,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              Text(announcement.postedAgoLabel,
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF838786))),
            ],
          ),
          const SizedBox(height: 8),
          Text(announcement.title,
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: Color(0xFF1A1C1E))),
          const SizedBox(height: 4),
          Text(
            announcement.body,
            style: const TextStyle(
                fontSize: 12, color: Color(0xFF556066), height: 1.3),
          ),
        ],
      ),
    );
  }

  

  
}