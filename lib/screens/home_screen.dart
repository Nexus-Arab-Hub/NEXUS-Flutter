import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../models/home_models.dart';
import '../models/workspace_model.dart';
import '../navigation/announcement_navigation.dart';
import '../navigation/task_navigation.dart';
import '../navigation/workspace_requests.dart';
import '../services/app_data_events.dart';
import '../services/home_service.dart';
import '../services/notifications_seen.dart';
import '../services/user_service.dart';
import '../services/workspace_service.dart';
import '../utils/date_formatting.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/workspace_cover_image.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/offline_badge.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'notifications_screen.dart';
import 'workspace_overview_screen.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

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

  /// Shows the Workspaces tab ("Your workspaces · See all"). Without it
  /// the action is hidden rather than dead.
  final VoidCallback? onOpenWorkspaces;

  /// Starts Join or Create in the Workspaces tab (first-run card).
  final ValueChanged<WorkspaceAddRequest>? onAddWorkspace;

  const HomeScreen({
    super.key,
    this.service,
    this.workspaceService,
    this.shownSignal,
    this.clock,
    this.useParentBackdrop = false,
    this.onOpenWorkspaces,
    this.onAddWorkspace,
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

  /// Why the latest refresh failed; null after a successful one.
  Object? _lastRefreshError;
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
    _changesSub = AppDataEvents.changes.listen((change) {
      final service = _service;
      if (service is ApiHomeService) service.forgetCachedState(change);
      // Member changes do not affect anything Home shows.
      if (change != AppDataChange.members) _onDataChanged();
    });
    CurrentUserProfileStore.profile.addListener(_onProfileChanged);
    widget.shownSignal?.addListener(_onShown);
    NotificationsSeen.seenAt.addListener(_onSeenChanged);
    unawaited(NotificationsSeen.load(clock: _now).then((_) {}, onError: (_) {}));
    unawaited(_showSaved());
    unawaited(_refresh());
  }

  /// Cold start: the last Home saved on this device, at once, instead of a
  /// skeleton until the network answers. The refresh started next replaces
  /// it; if that wins the race, this shows nothing.
  Future<void> _showSaved() async {
    final service = _service;
    if (service is! ApiHomeService) return;
    try {
      final saved = await service.fetchCachedHomeData();
      if (!mounted || _data != null) return;
      await ClassroomColors.prepare(saved.workspaces);
      if (!mounted || _data != null) return;
      final name = CurrentUserProfileStore.displayName;
      setState(() {
        _data = name == null ? saved : saved.copyWith(userName: name);
        _stripWorkspaces = saved.workspaces
            .where((w) => w.status != TaskStatus.archived)
            .toList();
        _stripLoading = false;
        _initialLoading = false;
        // _loadedAt stays unset: this is not fresh data.
      });
    } catch (_) {
      // Nothing saved yet (first run, or signed out): the skeleton shows.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changesSub?.cancel();
    _changeDebounce?.cancel();
    CurrentUserProfileStore.profile.removeListener(_onProfileChanged);
    widget.shownSignal?.removeListener(_onShown);
    NotificationsSeen.seenAt.removeListener(_onSeenChanged);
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

  void _onSeenChanged() {
    if (mounted) setState(() {});
  }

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
        _lastRefreshError = null;
        _initialLoading = false;
        // Saved (offline) data is not fresh: showing Home again or
        // resuming tries the server again.
        if (fresh.savedAt == null) _loadedAt = _now();
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        // Keep showing the last good data; only an empty screen shows
        // the error state.
        if (_data == null) _error = e;
        _lastRefreshError = e;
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
      // The task is gone or out of reach: Home's list is wrong, refetch.
      unawaited(_refresh());
      return;
    }
    // A change made there (submitted, edited, deleted) already refreshes
    // Home through AppDataEvents; others' changes only when stale.
    if (mounted) _refreshIfStale();
  }

  /// The user asked for this refresh, so a failure is reported (automatic
  /// refreshes stay silent and keep the last data on screen).
  Future<void> _pullToRefresh() async {
    await _refresh();
    final error = _lastRefreshError;
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(_errorText(error))));
  }

  String _errorText(Object? error) => error is HomeServiceException
      ? error.message
      : context.l10n.somethingWentWrongTryAgain;

  /// Opens [announcement] in its workspace's announcements, scrolled to it.
  Future<void> _openAnnouncement(Announcement announcement) async {
    if (!announcement.canOpen) return;
    if (_openingAnnouncementId != null) return; // ignore double taps
    setState(() => _openingAnnouncementId = announcement.id);
    await openAnnouncement(
      context,
      _workspaceService,
      announcement,
      onResolved: () => setState(() => _openingAnnouncementId = null),
    );
    // Changes made there refresh Home through AppDataEvents.
    if (mounted) _refreshIfStale();
  }

  Future<void> _openWorkspace(WorkspaceModel workspace) async {
    await Navigator.push<WorkspaceOverviewResult>(
      context,
      nexusPushRoute(
        (context) => WorkspaceOverviewScreen(workspace: workspace),
      ),
    );
    if (mounted) _refreshIfStale();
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
            // Archived workspaces count: their owner is not a new user.
            final firstRun = data!.upcomingDeadlines.isEmpty &&
                !_stripLoading &&
                data.workspaces.isEmpty;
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
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: RiseIn(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. Who and when: greeting + today's date.
                          _buildHeader(
                            userName: data.userName,
                            hasUnread: data.hasUnreadNotifications ||
                                NotificationsSeen.hasNew(
                                  data.announcements,
                                  NotificationsSeen.seenAt.value,
                                ),
                          ),
                          if (data.savedAt != null) ...[
                            const SizedBox(height: 14),
                            OfflineBadge(
                              savedAt: data.savedAt!,
                              now: _now,
                              onRetry: () => unawaited(_pullToRefresh()),
                            ),
                          ],
                          const SizedBox(height: 24),

                          // 2. A new account has nothing to show yet: the
                          // one useful next step is a workspace (O1).
                          if (firstRun) ...[
                            _buildGetStarted(),
                            const SizedBox(height: 28),
                          ] else ...[
                            // 3. What is due: the next task first, then
                            // the rest grouped (the one place for them).
                            _buildUpcomingDeadlines(data.upcomingDeadlines),
                            const SizedBox(height: 28),
                            // 4. Your workspaces.
                            _buildWorkspaceStrip(),
                            const SizedBox(height: 28),
                          ],

                          // 5. What changed.
                          _buildAnnouncements(data.announcements),
                        ],
                      ),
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
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 80, 20, 0),
      children: const [NexusListSkeleton()],
    );
  }

  Widget _buildErrorState(BuildContext context, Object? error) {
    final message = _errorText(error);
    final p = NexusScope.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: GlassSurface(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off_rounded, size: 32, color: p.ink3),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  context.l10n.somethingWentWrong,
                  textAlign: TextAlign.center,
                  style: NexusText.title(p),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: NexusText.body(p),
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
    );
  }

  /// A quiet one-line note inside a section ("No new announcements").
  Widget _buildEmptyRow(String message, IconData icon) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      return GlassSurface(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: p.ink3),
            const SizedBox(width: 12),
            Expanded(child: Text(message, style: NexusText.body(p))),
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
      final l10n = context.l10n;
      // Today's date instead of a slogan: it anchors "Up next" and the
      // relative times below it (C4).
      String today;
      try {
        today = DateFormat.MMMMEEEEd(l10n.localeName).format(_now());
      } catch (_) {
        today = formatShortDate(_now(), l10n.localeName);
      }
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
                        ? l10n.helloNoName
                        : l10n.helloName(userName),
                    // Large system text: wrap before cutting the name.
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.asSerif(TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                      color: p.ink,
                    )),
                  ),
                  const SizedBox(height: 2),
                  Text(today, style: NexusText.small(p)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          NexusBadgeIconButton(
            icon: Icons.notifications_none_rounded,
            tooltip: l10n.notifications,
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

  // 2. First run: no deadlines, no workspaces.
  Widget _buildGetStarted() {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final onAdd = widget.onAddWorkspace;
      return GlassSurface(
        key: const ValueKey('home-get-started'),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.layers_outlined, size: 28, color: p.accent),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                l10n.getStartedTitle,
                style: AppTypography.asSerif(TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  color: p.ink,
                )),
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.getStartedBody, style: NexusText.body(p)),
            if (onAdd != null) ...[
              const SizedBox(height: 20),
              NexusButton(
                key: const ValueKey('home-join-workspace'),
                label: l10n.joinWithCode,
                leadingIcon: Icons.login_rounded,
                onPressed: () => onAdd(WorkspaceAddRequest.join),
              ),
              const SizedBox(height: 10),
              NexusButton(
                key: const ValueKey('home-create-workspace'),
                label: l10n.createAWorkspace,
                leadingIcon: Icons.add_rounded,
                tone: NexusButtonTone.soft,
                onPressed: () => onAdd(WorkspaceAddRequest.create),
              ),
            ],
          ],
        ),
      );
    });
  }

  // 3. Your workspaces
  Widget _buildWorkspaceStrip() {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NexusSectionHeader(
            title: context.l10n.yourWorkspaces,
            // It used to do nothing (N1); now it opens the Workspaces tab,
            // and is hidden where there is no tab to open.
            actionLabel:
                widget.onOpenWorkspaces == null ? null : context.l10n.seeAll,
            onAction: widget.onOpenWorkspaces,
          ),
          const SizedBox(height: 10),
          if (_stripLoading)
            SizedBox(
              height: 92,
              child: Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 16),
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: p.ink3.withValues(alpha: .1),
                      ),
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
              // Tile, gap and a label line at the system text size.
              height: math.max(
                92,
                66 + MediaQuery.textScalerOf(context).scale(12) * 1.5,
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _stripWorkspaces.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final w = _stripWorkspaces[i];
                  return Semantics(
                    button: true,
                    label: w.title,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _openWorkspace(w),
                      child: SizedBox(
                        width: 72,
                        child: ExcludeSemantics(
                          child: Column(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox.square(
                                  dimension: 56,
                                  child: WorkspaceCoverImage(
                                    workspace: w,
                                    fallback: ClassroomTile(
                                      workspace: w,
                                      size: 56,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ContentText(
                                w.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: p.ink2,
                                ),
                              ),
                            ],
                          ),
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

  /// Deadlines listed under "Up next" before "Show all" (Miller / Hick:
  /// a short list to scan; the rest one tap away).
  static const int _deadlinesPreview = 4;
  bool _showAllDeadlines = false;

  // 2. Upcoming deadlines: Up next, then Overdue / Coming up.
  Widget _buildUpcomingDeadlines(List<DeadlineItem> deadlines) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final now = _now();
      final counts =
          DeadlineCounts.of(deadlines.map((d) => d.dueDate), now: now);
      final upcoming = deadlines.where((d) => !d.dueDate.isBefore(now)).toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      final overdue = deadlines.where((d) => d.dueDate.isBefore(now)).toList()
        ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
      final next = upcoming.isEmpty ? null : upcoming.first;
      final rest = [...overdue, ...upcoming.skip(1)];
      final shown =
          _showAllDeadlines ? rest : rest.take(_deadlinesPreview).toList();
      final shownOverdue = shown.where((d) => d.dueDate.isBefore(now));
      final shownLater = shown.where((d) => !d.dueDate.isBefore(now));

      // One line that sums the section up ("2 deadlines due soon · 1
      // overdue"); the numbers are not repeated anywhere else.
      final summary = <String>[
        if (counts.dueSoon > 0) l10n.deadlinesDueSoon(counts.dueSoon),
        if (counts.dueSoon == 0 && counts.later > 0)
          l10n.deadlinesUpcoming(counts.later),
        if (counts.overdue > 0) l10n.overdueCount(counts.overdue),
      ].join(' · ');

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NexusSectionHeader(title: l10n.upcomingDeadlines),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(summary, style: NexusText.small(p)),
          ],
          const SizedBox(height: 12),
          if (_data?.deadlinesIncomplete ?? false) ...[
            Semantics(
              liveRegion: true,
              child: Row(
                key: const Key('deadlines-incomplete'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: p.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.someDeadlinesDidNotLoad,
                      style: NexusText.small(p),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (deadlines.isEmpty && !(_data?.deadlinesIncomplete ?? false))
            _buildAllClear()
          else if (next != null)
            _buildUpNext(next, now),
          if (shownOverdue.isNotEmpty) ...[
            const SizedBox(height: 18),
            _groupLabel(l10n.stageOverdue, danger: true),
            const SizedBox(height: 8),
            for (final d in shownOverdue) ...[
              _deadlineItem(d, now),
              const SizedBox(height: 8),
            ],
          ],
          if (shownLater.isNotEmpty) ...[
            SizedBox(height: shownOverdue.isNotEmpty ? 10 : 18),
            _groupLabel(l10n.comingUp),
            const SizedBox(height: 8),
            for (final d in shownLater) ...[
              _deadlineItem(d, now),
              const SizedBox(height: 8),
            ],
          ],
          if (rest.length > _deadlinesPreview)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showAllDeadlines = !_showAllDeadlines),
                style: TextButton.styleFrom(
                  foregroundColor: p.accent,
                  minimumSize: const Size(48, 44),
                ),
                child: Text(
                  _showAllDeadlines
                      ? l10n.showLess
                      : l10n.showAllCount(rest.length),
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _groupLabel(String text, {bool danger = false}) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      return Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: danger ? p.danger : p.ink3,
          ),
        ),
      );
    });
  }

  /// No deadlines: one calm message (no second "nothing here" line).
  Widget _buildAllClear() {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      return GlassSurface(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: p.successSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded, color: p.success, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.allCaughtUp, style: NexusText.strong(p)),
                  const SizedBox(height: 2),
                  Text(l10n.homeAllClearBody, style: NexusText.small(p)),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  /// The one bold element on Home: the next thing to do and one action
  /// (E1). Tapping anywhere on it opens the task.
  Widget _buildUpNext(DeadlineItem deadline, DateTime now) {
    final isOpening = _openingDeadlineId == deadline.id;
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final local = deadline.dueDate.toLocal();
      // formatDeadlineDate already ends with the time ("Sat, Dec 5 · 5:33 PM").
      final due = formatDeadlineDate(local, l10n.localeName, now: now);
      const onBrand = Colors.white;
      final onBrandSoft = Colors.white.withValues(alpha: .78);
      return Material(
        color: p.primary,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('deadline-${deadline.workspaceId}-${deadline.id}'),
          onTap: deadline.canOpen && !isOpening
              ? () => _openDeadline(deadline)
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        l10n.upNext,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: onBrandSoft,
                        ),
                      ),
                    ),
                    // Time left: the one number that matters here.
                    Flexible(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.schedule_rounded,
                                size: 14, color: onBrand),
                            const SizedBox(width: 5),
                            Flexible(child: Text(
                              formatTimeLeft(deadline.dueDate, l10n, now: now),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: onBrand,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            )),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ContentText(
                  deadline.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.asSerif(const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: onBrand,
                  )),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (deadline.workspaceName.isNotEmpty)
                      deadline.workspaceName,
                    l10n.dueOn(due),
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: onBrandSoft),
                ),
                if (deadline.canOpen) ...[
                  const SizedBox(height: 16),
                  Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isOpening)
                          SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.primary,
                            ),
                          )
                        else
                          Icon(Icons.arrow_forward_rounded,
                              size: 18,
                              color: p.isDark
                                  ? const Color(0xFF7A1426)
                                  : p.primary),
                        const SizedBox(width: 8),
                        Flexible(child: Text(
                          l10n.openTask,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.isDark
                                ? const Color(0xFF7A1426)
                                : p.primary,
                          ),
                        )),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  /// A deadline row: a date stamp coloured only by urgency (red overdue,
  /// amber within 48 h, neutral otherwise), the title, its workspace and
  /// the time left. Colour no longer depends on list position (V2).
  Widget _deadlineItem(DeadlineItem deadline, DateTime now) {
    final isOverdue = deadline.dueDate.isBefore(now);
    final isUrgent = !isOverdue && deadline.isUrgent;
    final isOpening = _openingDeadlineId == deadline.id;
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final l10n = context.l10n;
      final ({Color bg, Color fg}) stamp = isOverdue
          ? (bg: p.dangerSoft, fg: p.danger)
          : isUrgent
              ? nexusToneColors(NexusTone.amber, p)
              : (
                  bg: p.isDark
                      ? const Color(0xFF23262C)
                      : const Color(0xFFEEF0F3),
                  fg: p.ink2,
                );
      final timeLeft = formatTimeLeft(deadline.dueDate, l10n, now: now);
      return GlassSurface(
        padding: EdgeInsets.zero,
        shadow: false,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('deadline-${deadline.workspaceId}-${deadline.id}'),
            onTap: deadline.canOpen && !isOpening
                ? () => _openDeadline(deadline)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    // Minimum, not fixed: grows with the system text size.
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 52),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: stamp.bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          deadline.dayLabel,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            height: 1,
                            color: stamp.fg,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          formatMonthShort(deadline.dueDate, l10n.localeName),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: stamp.fg,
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
                        ContentText(
                          deadline.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (deadline.workspaceName.isNotEmpty)
                              deadline.workspaceName,
                            // e.g. "Overdue · 11:58 PM", "3 days left · 9:00 AM"
                            '$timeLeft · '
                                '${formatTimeOfDay(deadline.dueDate, l10n.localeName)}',
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.small(p).copyWith(
                            color: isOverdue ? p.danger : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox.square(
                    dimension: 24,
                    child: isOpening
                        ? Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.primary,
                            ),
                          )
                        : deadline.canOpen
                            ? Icon(
                                Icons.chevron_right_rounded,
                                size: 22,
                                color: p.ink3,
                                semanticLabel: l10n.openTask,
                              )
                            : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  // 5. Announcements
  Widget _buildAnnouncements(List<Announcement> announcements) {
    final hasMore = announcements.length > _announcementsPreview;
    final shown = _showAllAnnouncements
        ? announcements
        : announcements.take(_announcementsPreview).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The only action is revealing the rest of the list here; with
        // nothing more to show there is no action at all.
        NexusSectionHeader(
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
        const SizedBox(height: 10),
        if (shown.isEmpty)
          _buildEmptyRow(
            context.l10n.noNewAnnouncements,
            Icons.campaign_outlined,
          )
        else
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _announcementCard(shown[i]),
          ],
      ],
    );
  }

  /// An announcement that knows its workspace opens there (a chevron and
  /// a spinner while opening). One that doesn't is a plain, static summary
  /// with no tap affordance.
  Widget _announcementCard(Announcement announcement) {
    final canOpen = announcement.canOpen;
    final isOpening = canOpen && _openingAnnouncementId == announcement.id;
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final content = Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Where it was posted, then when: one meta line.
                Expanded(
                  child: Text(
                    announcement.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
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
            const SizedBox(height: 8),
            ContentText(
              announcement.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NexusText.strong(p),
            ),
            const SizedBox(height: 4),
            ContentText(
              announcement.body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: NexusText.body(p),
            ),
          ],
        ),
      );

      if (!canOpen) {
        return GlassSurface(padding: EdgeInsets.zero, child: content);
      }

      return GlassSurface(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey(
              'announcement-${announcement.workspaceId}-${announcement.id}',
            ),
            onTap: isOpening ? null : () => _openAnnouncement(announcement),
            child: content,
          ),
        ),
      );
    });
  }
}
