import 'dart:async';

import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../navigation/task_navigation.dart';
import '../services/app_data_events.dart';
import '../services/home_service.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
import '../utils/date_formatting.dart';
import '../widgets/current_user_avatar.dart';

class HomeScreen extends StatefulWidget {
  /// Defaults to [ApiHomeService].
  final HomeService? service;

  /// Opens tasks from Upcoming Deadlines; defaults to a [WorkspaceService].
  final WorkspaceService? workspaceService;

  /// Fired by the app shell when the Home tab is shown again. Home lives in
  /// a keep-alive PageView, so initState runs only once per session.
  final Listenable? shownSignal;

  /// Clock for staleness checks (tests inject a controllable one).
  final DateTime Function()? clock;

  const HomeScreen({
    super.key,
    this.service,
    this.workspaceService,
    this.shownSignal,
    this.clock,
  });

  /// Data older than this is re-fetched when Home is shown again or the
  /// app resumes (picks up changes made by OTHER users, which the backend
  /// does not push to clients).
  static const Duration staleAfter = Duration(seconds: 30);

  /// Coalesces bursts of local change events into one refresh.
  static const Duration changeDebounce = Duration(milliseconds: 400);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final HomeService _service = widget.service ?? ApiHomeService();
  late final WorkspaceService _workspaceService =
      widget.workspaceService ?? WorkspaceService();

  HomeData? _data;
  Object? _error;
  bool _initialLoading = true;
  DateTime? _loadedAt;

  /// Single-flight refresh: at most one fetch runs; requests arriving
  /// meanwhile collapse into ONE follow-up fetch, so a newer change is
  /// never lost and an older response can never be applied after a newer
  /// one (the generation check is a second guard).
  Future<void>? _inFlight;
  bool _rerunRequested = false;
  int _generation = 0;

  Timer? _changeDebounce;
  StreamSubscription<AppDataChange>? _changesSub;
  String? _openingDeadlineId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changesSub = AppDataEvents.changes.listen((_) => _onDataChanged());
    CurrentUserProfileStore.profile.addListener(_onProfileChanged);
    widget.shownSignal?.addListener(_onShown);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changesSub?.cancel();
    _changeDebounce?.cancel();
    CurrentUserProfileStore.profile.removeListener(_onProfileChanged);
    widget.shownSignal?.removeListener(_onShown);
    if (widget.workspaceService == null) _workspaceService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshIfStale();
  }

  void _onShown() => _refreshIfStale();

  /// A task / announcement / workspace was changed from this app.
  void _onDataChanged() {
    _changeDebounce?.cancel();
    _changeDebounce = Timer(HomeScreen.changeDebounce, () {
      unawaited(_refresh());
    });
  }

  /// Profile edits are reflected immediately — no Home refetch needed.
  void _onProfileChanged() {
    final name = CurrentUserProfileStore.displayName;
    final data = _data;
    if (!mounted || name == null || data == null || data.userName == name) {
      return;
    }
    setState(() => _data = data.copyWith(userName: name));
  }

  DateTime _now() => (widget.clock ?? DateTime.now)();

  void _refreshIfStale() {
    final loadedAt = _loadedAt;
    if (loadedAt != null &&
        _now().difference(loadedAt) < HomeScreen.staleAfter) {
      return;
    }
    unawaited(_refresh());
  }

  /// Fetches Home data. While data is on screen this is silent (no
  /// full-screen spinner); a failure keeps the last good data visible.
  Future<void> _refresh() {
    final inFlight = _inFlight;
    if (inFlight != null) {
      _rerunRequested = true;
      return inFlight;
    }
    final run = _runRefresh();
    _inFlight = run;
    return run;
  }

  Future<void> _runRefresh() async {
    final generation = ++_generation;
    try {
      final fresh = await _service.fetchHomeData();
      if (!mounted || generation != _generation) return;
      // The profile store may hold a newer name than this fetch saw.
      final name = CurrentUserProfileStore.displayName;
      setState(() {
        _data = name == null ? fresh : fresh.copyWith(userName: name);
        _error = null;
        _initialLoading = false;
        _loadedAt = _now();
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        // Keep showing the last good data; only an empty screen shows
        // the error state.
        if (_data == null) _error = e;
        _initialLoading = false;
      });
    } finally {
      _inFlight = null;
      if (_rerunRequested && mounted) {
        _rerunRequested = false;
        unawaited(_refresh());
      }
    }
  }

  void _retryLoad() {
    setState(() {
      _error = null;
      _initialLoading = _data == null;
    });
    unawaited(_refresh());
  }

  Future<void> _openDeadline(DeadlineItem deadline) async {
    if (_openingDeadlineId != null) return; // ignore double taps
    setState(() => _openingDeadlineId = deadline.id);
    try {
      final target = await resolveTaskTarget(_workspaceService, deadline);
      if (!mounted) return;
      setState(() => _openingDeadlineId = null);
      await openResolvedTask(context, target);
    } on TaskTargetException catch (e) {
      if (!mounted) return;
      setState(() => _openingDeadlineId = null);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
    // The task may have been submitted, graded, edited or deleted.
    if (mounted) unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    final bool isLoading = _initialLoading && _data == null;
    final bool hasError = _data == null && _error != null;
    final HomeData? data = _data;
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
                child: CurrentUserAvatar(radius: 18),
              ),
            ],
          ),

          // --- Body ---
          body: Stack(
            children: [
              if (isLoading)
                _buildLoadingState()
              else if (hasError)
                _buildErrorState(_error)
              else
                RefreshIndicator(
                  color: const Color(0xFF7D0418),
                  onRefresh: _refresh,
                  child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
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
          colors: [Color(0xFFD8E4EB), Color(0xFFD6EAF8)],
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
    final isOpening = _openingDeadlineId == deadline.id;
    return Material(
      color: const Color(0xFFE5E7EB),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
      key: ValueKey('deadline-${deadline.workspaceId}-${deadline.id}'),
      onTap: deadline.canOpen ? () => _openDeadline(deadline) : null,
      child: Padding(
      padding: const EdgeInsets.all(12),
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
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xFF1A1C1E))),
                if (deadline.workspaceName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.workspaces_outline,
                          size: 13, color: Color(0xFF7D0418)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          deadline.workspaceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF7D0418)),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 2),
                Text(deadline.timeRemainingLabel,
                    style: const TextStyle(
                        fontSize: 13, color: Color.fromARGB(255, 44, 45, 45))),
              ],
            ),
          ),
          if (isOpening)
            const Padding(
              padding: EdgeInsets.all(4),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF7D0418),
                ),
              ),
            )
          else
            Icon(
              Icons.chevron_right_rounded,
              color: deadline.canOpen
                  ? const Color(0xFF8C706F)
                  : const Color(0xFFC9CDD1),
              semanticLabel: 'Open task',
            ),
        ],
      ),
      ),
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
        color: Color(0xFFE5E7EB),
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
                      color: Color(0xFF7D0418), size: 24),
                  const SizedBox(width: 8),
                  Text(announcement.category,
                      style: const TextStyle(
                          color: Color(0xFF7D0418),
                          fontSize: 14,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              Text(announcement.postedAgoLabel,
                  style: const TextStyle(
                      fontSize: 14, color: Color(0xFF838786))),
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
                fontSize: 14, color: Color(0xFF1A1C1E), height: 1.3),
          ),
        ],
      ),
    );
  }

  

  
}
