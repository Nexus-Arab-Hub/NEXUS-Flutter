import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../models/workspace_model.dart';
import '../navigation/task_navigation.dart';
import '../services/app_data_events.dart';
import '../services/home_service.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
import '../utils/date_formatting.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/workspace_cover_image.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'announcements_screen.dart';
import 'notifications_screen.dart';
import 'workspace_overview_screen.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../core/theme/app_typography.dart';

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

  final bool useParentBackdrop;

  const HomeScreen({
    super.key,
    this.service,
    this.workspaceService,
    this.shownSignal,
    this.clock,
    this.useParentBackdrop = false,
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

  /// The announcement being opened (role lookup in progress).
  String? _openingAnnouncementId;

  /// Announcements beyond the first [_announcementsPreview] are shown on
  /// request, in place.
  bool _showAllAnnouncements = false;
  static const int _announcementsPreview = 3;

  /// "Your workspaces" strip (same workspace list API as the Workspaces
  /// tab). Best effort: the strip simply hides when it cannot load.
  List<WorkspaceModel> _stripWorkspaces = const [];
  bool _stripLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Member changes do not affect anything Home shows.
    _changesSub = AppDataEvents.changes
        .where((c) => c != AppDataChange.members)
        .listen((_) => _onDataChanged());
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
      // The strip shows the workspaces this same fetch loaded (it used to
      // request the list again on its own).
      await ClassroomColors.prepare(fresh.workspaces);
      if (!mounted || generation != _generation) return;
      // The profile store may hold a newer name than this fetch saw.
      final name = CurrentUserProfileStore.displayName;
      setState(() {
        _data = name == null ? fresh : fresh.copyWith(userName: name);
        _stripWorkspaces = fresh.workspaces
            .where((w) => w.status != TaskStatus.archived)
            .toList();
        _stripLoading = false;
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
        _stripLoading = false;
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

  Future<void> _pullToRefresh() => _refresh();

  /// Opens [announcement] in its workspace's announcements, scrolled to it.
  /// The page needs the viewer's role there (it decides edit / pin /
  /// delete), so it is asked for first, as when opening a deadline.
  Future<void> _openAnnouncement(Announcement announcement) async {
    final workspace = announcement.workspace;
    if (!announcement.canOpen || workspace == null) return;
    if (_openingAnnouncementId != null) return; // ignore double taps
    setState(() => _openingAnnouncementId = announcement.id);
    try {
      final role = await _workspaceService.getMyRole(announcement.workspaceId);
      if (!mounted) return;
      setState(() => _openingAnnouncementId = null);
      await Navigator.push<void>(
        context,
        nexusPushRoute((context) => AnnouncementsScreen(
              workspaceId: announcement.workspaceId,
              role: role,
              workspaceTitle: workspace.title,
              focusAnnouncementId: announcement.id,
            )),
      );
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _openingAnnouncementId = null);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
    // It may have been edited, pinned or deleted meanwhile.
    if (mounted) unawaited(_refresh());
  }

  Future<void> _openWorkspace(WorkspaceModel workspace) async {
    await Navigator.push<WorkspaceOverviewResult>(
      context,
      nexusPushRoute(
        (context) => WorkspaceOverviewScreen(workspace: workspace),
      ),
    );
    if (mounted) unawaited(_refresh());
  }


  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final bool isLoading = _initialLoading && _data == null;
    final bool hasError = _data == null && _error != null;
    final HomeData? data = _data;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        enabled: !widget.useParentBackdrop,
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            if (isLoading) return _buildLoadingState(context);
            if (hasError) return _buildErrorState(context, _error);
            return RefreshIndicator(
              color: NexusScope.of(context).primary,
              onRefresh: _pullToRefresh,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  20, 12, 20, 28 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Header (avatar, greeting, theme, notifications)
                        RiseIn(
                          child: _buildHeader(
                            userName: data!.userName,
                            hasUnread: data.hasUnreadNotifications,
                          ),
                        ),
                        const SizedBox(height: 20),

                        // 2. Upcoming deadlines: the one place for them —
                        // a week-at-a-glance summary, then the deadlines
                        // themselves (each opens its task).
                        _buildUpcomingDeadlines(data.upcomingDeadlines),
                        const SizedBox(height: 26),

                        // 3. Your workspaces
                        RiseIn(
                          delay: const Duration(milliseconds: 170),
                          child: _buildWorkspaceStrip(),
                        ),
                        const SizedBox(height: 22),

                        // 4. Announcements: the one place for them (each
                        // opens where it was posted).
                        _buildAnnouncements(data.announcements),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  // ==================== LOADING / ERROR STATES ====================

  Widget _buildLoadingState(BuildContext context) {
    return Center(
      child: CircularProgressIndicator(
        color: NexusScope.of(context).primary,
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, Object? error) {
    final message = error is HomeServiceException
        ? error.message
        : context.l10n.somethingWentWrongTryAgain;
    final p = NexusScope.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: RiseIn(
          child: GlassSurface(
            sheen: true,
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NexusIconTile(
                  icon: Icons.wifi_off_rounded,
                  background: p.soft,
                  foreground: p.softInk,
                  size: 56,
                  radius: 18,
                  iconSize: 26,
                ),
                const SizedBox(height: 14),
                Text(
                  context.l10n.somethingWentWrong,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: NexusText.body(p).copyWith(fontSize: 13),
                ),
                const SizedBox(height: 18),
                NexusButton(
                  label: context.l10n.retry,
                  leadingIcon: Icons.refresh_rounded,
                  compact: true,
                  onPressed: _retryLoad,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyRow(String message, IconData icon) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      return GlassSurface(
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            NexusIconTile(
              icon: icon,
              background: p.successSoft,
              foreground: p.success,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                message,
                style: NexusText.strong(p).copyWith(fontSize: 13),
              ),
            ),
          ],
        ),
      );
    });
  }

  // ==================== WIDGET BUILDERS ====================

  // 1. Header
  Widget _buildHeader({required String userName, required bool hasUnread}) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      // Same header layout as Workspaces and Chats: title on the leading
      // side, Notifications then the user's avatar (opens Profile) on the
      // trailing side. Home used to put the avatar first and add a
      // dark-mode switch the other tabs lack (it stays in Profile).
      return Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              header: true,
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  userName.trim().isEmpty
                      ? context.l10n.helloNoName
                      : context.l10n.helloName(userName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.asSerif(TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.44,
                    height: 1.2,
                    color: p.ink,
                  )),
                ),
                const SizedBox(height: 2),
                Text(context.l10n.readyToExcel, style: NexusText.small(p)),
              ],
            ),
            ),
          ),
          const SizedBox(width: 8),
          NexusBadgeIconButton(
            icon: Icons.notifications_none_rounded,
            tooltip: context.l10n.notifications,
            showBadge: hasUnread,
            onPressed: () => Navigator.push(
              context,
              nexusPushRoute((context) => const NotificationsScreen()),
            ),
          ),
          const SizedBox(width: 10),
          const NexusAvatarRing(
            size: 46,
            ringWidth: 2.5,
            child: CurrentUserAvatar(radius: 20),
          ),
        ],
      );
    });
  }

  // 2. Hero card (maroon tinted glass): how far through the week we are
  Widget _buildHero({
    required String dateText,
    required List<DeadlineItem> deadlines,
  }) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final now = _now();
      // Same buckets as Notifications and the task screens (TaskStage):
      // overdue = past its deadline, due soon = within 7 days. An overdue
      // task used to be counted as "this week".
      final counts =
          DeadlineCounts.of(deadlines.map((d) => d.dueDate), now: now);
      final upcoming = deadlines.where((d) => !d.dueDate.isBefore(now)).toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      final overdueItems = deadlines.where((d) => d.dueDate.isBefore(now)).toList()
        ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
      final next = upcoming.isNotEmpty
          ? upcoming.first
          : (overdueItems.isNotEmpty ? overdueItems.first : null);
      final workspaceCount = deadlines
          .map((d) => d.workspaceId.isNotEmpty ? d.workspaceId : d.workspaceName)
          .where((k) => k.isNotEmpty)
          .toSet()
          .length;

      final String title;
      final String subline;
      if (next == null) {
        title = l10n.allCaughtUp;
        subline = l10n.noDeadlinesNow;
      } else {
        title = counts.dueSoon > 0
            ? l10n.deadlinesDueSoon(counts.dueSoon)
            : counts.later > 0
                ? l10n.deadlinesUpcoming(counts.later)
                : l10n.deadlinesOverdueTitle(counts.overdue);
        subline = workspaceCount > 0
            ? l10n.nextTaskSummary(
                next.title,
                l10n.deadlinesCount(deadlines.length),
                l10n.workspacesCount(workspaceCount),
              )
            : l10n.nextTask(next.title);
      }
      // How close the next deadline is (fuller = sooner), over a 7-day window.
      final progress = next == null
          ? 0.0
          : (1 - next.dueDate.difference(now).inMinutes / (7 * 24 * 60))
              .clamp(0.06, 1.0)
              .toDouble();

      return ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              color: p.primary.withValues(alpha: p.isDark ? .5 : .82),
              border: Border.all(color: Colors.white.withValues(alpha: .25)),
            ),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: SheenSweep(
                    force: true,
                    opacity: .3,
                    duration: Duration(milliseconds: 9000),
                    delay: Duration(milliseconds: 600),
                  ),
                ),
                Positioned(
                  left: 40,
                  right: 40,
                  top: 0,
                  height: 1.5,
                  child: ColoredBox(color: Colors.white.withValues(alpha: .35)),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: _heroChip(
                              icon: Icons.wb_sunny_outlined,
                              label: dateText,
                              background: Colors.white.withValues(alpha: .18),
                              foreground: Colors.white,
                            ),
                          ),
                          if (counts.overdue > 0 || counts.dueSoon > 0) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: _heroChip(
                                icon: counts.overdue > 0
                                    ? Icons.warning_amber_rounded
                                    : Icons.local_fire_department_outlined,
                                label: counts.overdue > 0
                                    ? l10n.overdueCount(counts.overdue)
                                    : l10n.dueSoonCount(counts.dueSoon),
                                // Soft rose on the maroon hero (no orange).
                                background: const Color(0xFFF6DCDF),
                                foreground: const Color(0xFF7A1426),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        title,
                        style: AppTypography.asSerif(TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.44,
                          height: 1.2,
                          color: Colors.white,
                        )),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFF6DCDF),
                        ),
                      ),
                      if (next != null) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.nextDeadline,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFF6DCDF),
                                ),
                              ),
                            ),
                            Text(
                              formatTimeLeft(next.dueDate, l10n, now: now),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // bar fills on open: fuller = the next deadline is closer
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 8,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: ColoredBox(
                                  color: Colors.white.withValues(alpha: .2),
                                ),
                              ),
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(begin: 0, end: progress),
                                duration: const Duration(milliseconds: 1400),
                                curve: const Cubic(.2, .8, .2, 1),
                                builder: (context, v, _) => FractionallySizedBox(
                                  widthFactor: v,
                                  heightFactor: 1,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Color(0xFFF6DCDF),
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(999),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _heroChip({
    required IconData icon,
    required String label,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 4. Your workspaces (horizontal circles)
  Widget _buildWorkspaceStrip() {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NexusSectionHeader(
            title: context.l10n.yourWorkspaces,
            actionLabel: context.l10n.seeAll,
            onAction: () {},
          ),
          const SizedBox(height: 10),
          if (_stripLoading)
            SizedBox(
              height: 96,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 5; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    Column(
                      children: [
                        LoopAnimation(
                          duration: const Duration(milliseconds: 1200),
                          builder: (context, t, _) => Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.ink3.withValues(
                                alpha: .08 + .08 * math.sin(t * math.pi),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: 40,
                          height: 8,
                          decoration: BoxDecoration(
                            color: p.ink3.withValues(alpha: .1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            )
          else if (_stripWorkspaces.isEmpty)
            _buildEmptyRow(
              context.l10n.noWorkspacesYet,
              Icons.layers_outlined,
            )
          else
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _stripWorkspaces.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final w = _stripWorkspaces[i];
                return PressScale(
                  pressedScale: .92,
                  child: GestureDetector(
                    onTap: () => _openWorkspace(w),
                    child: SizedBox(
                      width: 60,
                      child: Column(
                        children: [
                          ClipOval(
                            child: SizedBox.square(
                              dimension: 58,
                              child: WorkspaceCoverImage(
                                workspace: w,
                                fallback: ClassroomTile(
                                  workspace: w,
                                  size: 58,
                                  circle: true,
                                  shineDelay: Duration(milliseconds: 600 * i),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            w.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    });
  }

  // 2. Upcoming Deadlines
  Widget _buildUpcomingDeadlines(List<DeadlineItem> deadlines) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Every upcoming deadline is listed below, so there is no separate
        // "View all" destination.
        RiseIn(
          delay: const Duration(milliseconds: 60),
          child: NexusSectionHeader(title: context.l10n.upcomingDeadlines),
        ),
        const SizedBox(height: 10),
        // Static summary of the deadlines below (it also covers the empty
        // case: "You're all caught up").
        RiseIn(
          delay: const Duration(milliseconds: 100),
          child: _buildHero(
            dateText: formatShortDate(_now(), context.l10n.localeName),
            deadlines: deadlines,
          ),
        ),
        if (deadlines.isNotEmpty) const SizedBox(height: 12),
        for (var i = 0; i < deadlines.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          RiseIn(
            delay: Duration(milliseconds: 160 + math.min(i, 6) * 60),
            child: _deadlineItem(deadlines[i], i),
          ),
        ],
      ],
    );
  }

  static const List<Color> _dateTileColors = [
    Color(0xFFF2A93B), // amber
    Color(0xFF5B8DEF), // blue
    Color(0xFF2F9E6B), // mint
  ];

  Widget _deadlineItem(DeadlineItem deadline, int index) {
    final now = _now();
    final isOverdue = deadline.dueDate.isBefore(now);
    final isUrgent = isOverdue || deadline.isUrgent;
    final isOpening = _openingDeadlineId == deadline.id;
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final accent = isUrgent
          ? const Color(0xFFE0466A)
          : _dateTileColors[index % _dateTileColors.length];
      final tileColors = [Color.lerp(accent, Colors.white, .1)!, accent];
      final chip = nexusChipColors(accent, p);
      return PressScale(
        enabled: deadline.canOpen && !isOpening,
        pressedScale: .97,
        child: GlassSurface(
          radius: 22,
          padding: EdgeInsets.zero,
          interactive: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey('deadline-${deadline.workspaceId}-${deadline.id}'),
              borderRadius: BorderRadius.circular(22),
              onTap: deadline.canOpen ? () => _openDeadline(deadline) : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    // date tile
                    Container(
                      width: 54,
                      height: 58,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: tileColors,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: tileColors.first.withValues(alpha: .3),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            deadline.dayLabel,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            formatMonthShort(deadline.dueDate, l10n.localeName),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .8,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            deadline.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.strong(p),
                          ),
                          if (deadline.workspaceName.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              deadline.workspaceName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.cap(p),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: chip.bg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule_rounded,
                                    size: 12, color: chip.fg),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    // Time left and the due time itself,
                                    // e.g. "Overdue · 11:58 PM".
                                    '${formatTimeLeft(deadline.dueDate, l10n, now: now)} · '
                                    '${formatTimeOfDay(deadline.dueDate, l10n.localeName)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: chip.fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: isOpening
                          ? SizedBox(
                              key: const ValueKey('opening'),
                              width: 34,
                              height: 34,
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: p.primary,
                                ),
                              ),
                            )
                          : Container(
                              key: const ValueKey('arrow'),
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: deadline.canOpen
                                    ? p.soft
                                    : p.inputBorder.withValues(alpha: .5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                                color: deadline.canOpen ? p.softInk : p.ink3,
                                semanticLabel: context.l10n.openTask,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  // 4. Announcements
  Widget _buildAnnouncements(List<Announcement> announcements) {
    final hasMore = announcements.length > _announcementsPreview;
    final shown = _showAllAnnouncements
        ? announcements
        : announcements.take(_announcementsPreview).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RiseIn(
          delay: const Duration(milliseconds: 300),
          // The only action is revealing the rest of the list here; with
          // nothing more to show there is no action at all.
          child: NexusSectionHeader(
            title: context.l10n.announcements,
            actionLabel: !hasMore
                ? null
                : _showAllAnnouncements
                    ? context.l10n.showLess
                    : context.l10n.showAllCount(announcements.length),
            onAction: !hasMore
                ? null
                : () => setState(
                      () => _showAllAnnouncements = !_showAllAnnouncements,
                    ),
          ),
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          RiseIn(
            delay: const Duration(milliseconds: 340),
            child: _buildEmptyRow(
              context.l10n.noNewAnnouncements,
              Icons.campaign_outlined,
            ),
          )
        else
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            RiseIn(
              delay: Duration(milliseconds: 340 + i * 60),
              child: _announcementCard(shown[i], i),
            ),
          ],
      ],
    );
  }

  /// An announcement that knows its workspace opens there (like a deadline
  /// card: press feedback, an arrow, a spinner while opening). One that
  /// doesn't is a plain, static summary with no tap affordance.
  Widget _announcementCard(Announcement announcement, int index) {
    final canOpen = announcement.canOpen;
    final isOpening =
        canOpen && _openingAnnouncementId == announcement.id;
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final content = Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // The chip takes the free space (start-aligned) so the time
                // sits right next to the arrow at the end.
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: NexusChip(
                      label: announcement.category,
                      accent: index.isEven
                          ? const Color(0xFF5B8DEF)
                          : const Color(0xFFFF7A59),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatActivityTime(announcement.postedAt, context.l10n),
                  style: NexusText.cap(p),
                ),
                if (canOpen) ...[
                  const SizedBox(width: 6),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: isOpening
                        ? SizedBox(
                            key: const ValueKey('opening'),
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.primary,
                            ),
                          )
                        : Icon(
                            Icons.chevron_right_rounded,
                            key: const ValueKey('arrow'),
                            size: 20,
                            color: p.ink3,
                            semanticLabel: context.l10n.openAnnouncement,
                          ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              announcement.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NexusText.strong(p).copyWith(fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              announcement.body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: NexusText.body(p).copyWith(fontSize: 13),
            ),
          ],
        ),
      );

      if (!canOpen) {
        return GlassSurface(
          radius: 24,
          padding: EdgeInsets.zero,
          child: content,
        );
      }

      return PressScale(
        enabled: !isOpening,
        pressedScale: .97,
        child: GlassSurface(
          radius: 24,
          padding: EdgeInsets.zero,
          sheen: true,
          sheenDelay: Duration(milliseconds: 3000 + index * 900),
          interactive: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey(
                'announcement-${announcement.workspaceId}-${announcement.id}',
              ),
              borderRadius: BorderRadius.circular(24),
              onTap: isOpening ? null : () => _openAnnouncement(announcement),
              child: content,
            ),
          ),
        ),
      );
    });
  }
}
