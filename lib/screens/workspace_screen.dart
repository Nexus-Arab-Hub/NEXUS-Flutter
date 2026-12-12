import 'dart:async';

import 'package:flutter/material.dart';

import '../navigation/workspace_requests.dart';

import '../models/announcement_model.dart';
import '../models/workspace_model.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/detailed_workspace_card.dart';
import '../widgets/create_workspace_sheet.dart';
import '../widgets/edit_workspace_sheet.dart';
import '../widgets/join_workspace_sheet.dart';
import '../services/app_data_events.dart';
import '../services/offline_api_cache.dart';
import '../widgets/offline_badge.dart';
import '../services/workspace_service.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'notifications_screen.dart';
import 'workspace_overview_screen.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    this.useParentBackdrop = false,
    this.service,
    this.clock,
  });

  final bool useParentBackdrop;

  /// Clock for staleness checks (tests inject a controllable one).
  final DateTime Function()? clock;

  /// The list is re-fetched when the app resumes after this long, to pick
  /// up changes made by others (the backend pushes none).
  static const Duration staleAfter = Duration(seconds: 30);

  /// Coalesces bursts of local change events into one reload.
  static const Duration changeDebounce = Duration(milliseconds: 400);

  /// Injected in tests; defaults to the real service (owned and disposed
  /// by this screen only when it created it).
  final WorkspaceService? service;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

/// The list filters, in the order the tabs show them. Active is the
/// default: archived workspaces stay out of the way until asked for.
enum WorkspaceFilter { active, archived, all }

extension on WorkspaceFilter {
  String get label => switch (this) {
        WorkspaceFilter.active => currentL10n().active,
        WorkspaceFilter.archived => currentL10n().archived,
        WorkspaceFilter.all => currentL10n().subTabAll,
      };
}

class _WorkspaceScreenState extends State<WorkspaceScreen>
    with WidgetsBindingObserver {
  WorkspaceFilter _filter = WorkspaceFilter.active;

  /// The filter that shows [workspace] (after joining or creating it).
  static WorkspaceFilter _filterShowing(WorkspaceModel workspace) =>
      workspace.status == TaskStatus.archived
          ? WorkspaceFilter.all
          : WorkspaceFilter.active;

  late final WorkspaceService _service;

  bool _isLoading = true;
  String? _errorMessage;
  List<WorkspaceModel> _workspaces = [];

  String _searchText = '';
  final TextEditingController _searchController = TextEditingController();

  /// Latest announcement per workspace (best effort, for the cards).
  final Map<String, AnnouncementModel> _latest = {};

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
    WidgetsBinding.instance.addObserver(this);
    // A workspace created, joined, edited, archived, restored, left or
    // deleted anywhere in the app (e.g. from Home) reaches this tab too.
    _changesSub = AppDataEvents.changes
        .where((c) => c == AppDataChange.workspaces)
        .listen((_) => _onWorkspacesChanged());
    _loadWorkspaces();
    workspaceAddRequests.addListener(_onAddRequest);
    // A request made before this tab was first built (Home's first-run
    // card) is picked up once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onAddRequest());
  }

  /// Join / Create started from another tab (see [workspaceAddRequests]).
  void _onAddRequest() {
    final request = workspaceAddRequests.value;
    if (request == null || !mounted) return;
    workspaceAddRequests.value = null;
    switch (request) {
      case WorkspaceAddRequest.join:
        unawaited(_openJoinSheet());
      case WorkspaceAddRequest.create:
        unawaited(_openCreateSheet());
    }
  }

  StreamSubscription<AppDataChange>? _changesSub;
  Timer? _changeDebounce;
  DateTime? _loadedAt;

  /// Not null while the list is the copy saved for offline use: when it
  /// was saved.
  DateTime? _savedAt;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  void _onWorkspacesChanged() {
    _changeDebounce?.cancel();
    _changeDebounce = Timer(WorkspaceScreen.changeDebounce, () {
      if (mounted) unawaited(_loadWorkspaces());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final loadedAt = _loadedAt;
    if (loadedAt != null &&
        _now().difference(loadedAt) < WorkspaceScreen.staleAfter) {
      return;
    }
    unawaited(_loadWorkspaces());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changesSub?.cancel();
    _changeDebounce?.cancel();
    workspaceAddRequests.removeListener(_onAddRequest);
    _searchController.dispose();
    _fabExtended.dispose();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  int _loadGeneration = 0;

  Future<void> _loadWorkspaces() async {
    final generation = ++_loadGeneration;
    // Don't setState during initState — _isLoading starts true.
    if (mounted && !_isLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      // Every page: the first page alone hid workspaces past the 20th
      // (Home already shows them all).
      final tracked =
          await OfflineApiCache.track(() => _service.loadAllWorkspaces());
      final workspaces = tracked.value;
      await ClassroomColors.prepare(workspaces);
      if (!mounted || generation != _loadGeneration) return;
      // Member counts already looked up stay until their new ones arrive.
      final knownCounts = {
        for (final w in _workspaces)
          if (w.studentsCount > 0) w.id: w.studentsCount,
      };
      setState(() {
        _workspaces = [
          for (final w in workspaces)
            w.studentsCount == 0 && knownCounts.containsKey(w.id)
                ? w.copyWith(studentsCount: knownCounts[w.id])
                : w,
        ];
        _isLoading = false;
        _errorMessage = null;
        _savedAt = tracked.savedAt;
        // Saved (offline) data is not fresh: resuming tries again.
        _loadedAt = tracked.savedAt == null ? _now() : null;
      });
      unawaited(_loadCounts(workspaces, generation));
      unawaited(_loadLatest(workspaces, generation));
    } on WorkspaceServiceException catch (e) {
      if (!mounted || generation != _loadGeneration) return;

      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;

      setState(() {
        _isLoading = false;
        _errorMessage = context.l10n.couldNotLoadWorkspaces;
      });
    }
  }

  Future<void> _loadCounts(List<WorkspaceModel> workspaces, int generation) async {
    final pending = workspaces.where((w) => w.studentsCount == 0).iterator;
    Future<void> worker() async {
      while (mounted && generation == _loadGeneration && pending.moveNext()) {
        final workspace = pending.current;
        try {
          final members = await _service.listAllMembers(workspace.id);
          if (!mounted || generation != _loadGeneration) return;
          setState(() {
            _workspaces = [for (final w in _workspaces)
              if (w.id == workspace.id) w.copyWith(studentsCount: members.length) else w];
          });
        } catch (_) { /* Counts are optional; retain the loaded cards. */ }
      }
    }
    await Future.wait(List.generate(4, (_) => worker()));
  }

  /// The newest announcement of each workspace, four requests at a time.
  /// Optional: a card without one simply shows no "Latest" line.
  Future<void> _loadLatest(
    List<WorkspaceModel> workspaces,
    int generation,
  ) async {
    final pending = workspaces.iterator;
    Future<void> worker() async {
      while (mounted && generation == _loadGeneration && pending.moveNext()) {
        final workspace = pending.current;
        try {
          final page =
              await _service.listAnnouncements(workspace.id, pageSize: 1);
          if (!mounted || generation != _loadGeneration) return;
          if (page.announcements.isNotEmpty) {
            setState(() => _latest[workspace.id] = page.announcements.first);
          }
        } catch (_) {}
      }
    }
    await Future.wait(List.generate(4, (_) => worker()));
  }

  List<WorkspaceModel> get _visibleWorkspaces {
    var workspaces = List<WorkspaceModel>.from(_workspaces);

    if (_searchText.isNotEmpty) {
      final q = _searchText.toLowerCase();
      workspaces = workspaces.where((workspace) {
        return workspace.title.toLowerCase().contains(q) ||
            workspace.code.toLowerCase().contains(q) ||
            workspace.instructor.name.toLowerCase().contains(q) ||
            workspace.description.toLowerCase().contains(q) ||
            workspace.department.toLowerCase().contains(q);
      }).toList();
    }

    switch (_filter) {
      case WorkspaceFilter.active:
        workspaces = workspaces
            .where((workspace) => workspace.status == TaskStatus.active)
            .toList();
      case WorkspaceFilter.archived:
        workspaces = workspaces
            .where((workspace) => workspace.status == TaskStatus.archived)
            .toList();
      case WorkspaceFilter.all:
        break;
    }

    return workspaces;
  }

  /// The "+" menu: the single entry point for joining and creating. The
  /// sheet closes with the choice, then the existing flow opens.
  Future<void> _openAddMenu() async {
    final choice = await showNexusActionSheet<_AddChoice>(
      context,
      title: context.l10n.addAWorkspace,
      actions: [
        NexusSheetAction(
          value: _AddChoice.join,
          icon: Icons.login_rounded,
          label: context.l10n.join,
          caption: context.l10n.enterACodeFromYourInstructor,
          tone: NexusTone.blue,
        ),
        NexusSheetAction(
          value: _AddChoice.create,
          icon: Icons.add_rounded,
          label: context.l10n.create,
          caption: context.l10n.startANewWorkspaceAndInvite,
          tone: NexusTone.maroon,
        ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _AddChoice.join:
        await _openJoinSheet();
      case _AddChoice.create:
        await _openCreateSheet();
    }
  }

  Future<void> _openJoinSheet() async {
    // The sheet runs the request itself (spinner, inline error, code kept)
    // and closes only once joined.
    final joined = await showModalBottomSheet<WorkspaceModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => JoinWorkspaceSheet(onJoin: _service.joinWorkspace),
    );
    if (joined == null || !mounted) return;
    setState(() {
      final exists = _workspaces.any((w) => w.id == joined.id);
      _workspaces = exists
          ? _workspaces.map((w) => w.id == joined.id ? joined : w).toList()
          : [joined, ..._workspaces];
      _filter = _filterShowing(joined);
    });
    _showMessage(context.l10n.joinedWorkspace(joined.title));
    await _openOverview(joined);
  }

  Future<void> _openOverview(WorkspaceModel workspace, {
    EditWorkspaceResult? initialEdit,
  }) async {
    final result = await Navigator.push<WorkspaceOverviewResult>(
      context,
      nexusPushRoute(
        (context) => WorkspaceOverviewScreen(workspace: workspace, initialEdit: initialEdit),
      ),
    );

    if (!mounted || result == null) return;

    if (result.deleted || result.left) {
      setState(() {
        _workspaces =
            _workspaces.where((w) => w.id != result.workspace.id).toList();
      });
      return;
    }

    setState(() {
      _workspaces = _workspaces.map((w) {
        return w.id == result.workspace.id ? result.workspace : w;
      }).toList();
    });
  }

  Future<void> _openCreateSheet() async {
    // Like Join: the sheet creates the workspace itself and closes only on
    // success, so a failure keeps the name, description and cover.
    final done = await showModalBottomSheet<CreatedWorkspace>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CreateWorkspaceSheet(
        onCreate: (form) => _service.createWorkspace(
          name: form.name,
          description: form.description,
        ),
      ),
    );
    if (done == null || !mounted) return;
    final created = done.workspace;
    final result = done.form;
    setState(() {
      _workspaces = [created, ..._workspaces];
      _filter = _filterShowing(created);
    });
    _showMessage(context.l10n.createdWorkspace(created.title));
    await _openOverview(
      created,
      initialEdit: result.coverFile == null
          ? null
          : EditWorkspaceResult(
              name: result.name,
              description: result.description,
              coverFile: result.coverFile,
            ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ==================== BUILD ====================

  /// The "Add workspace" button shows its label until the list scrolls
  /// down. A notifier, so scrolling rebuilds the button only.
  final ValueNotifier<bool> _fabExtended = ValueNotifier(true);

  int get _activeCount =>
      _workspaces.where((w) => w.status == TaskStatus.active).length;
  int get _archivedCount =>
      _workspaces.where((w) => w.status == TaskStatus.archived).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        enabled: !widget.useParentBackdrop,
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            return Stack(
              children: [
                Column(
                  children: [
                    LayoutBuilder(builder: (context, c) {
                      final w = c.maxWidth;
                      final side =
                          w > _maxContent + 40 ? (w - _maxContent) / 2 : 20.0;
                      return Padding(
                        padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                        child: _buildHeader(context, wide: w >= _wideBreakpoint),
                      );
                    }),
                    Expanded(
                      child: NotificationListener<UserScrollNotification>(
                        onNotification: (n) {
                          final extended = nexusFabExtendedAfter(n);
                          if (extended != null) _fabExtended.value = extended;
                          return false;
                        },
                        child: _buildBody(context),
                      ),
                    ),
                  ],
                ),
                // Bottom-right, just above the tab bar (whose height is part
                // of the bottom padding: the bar is drawn over the page).
                // Wide screens have Join / Create in the header instead.
                if (MediaQuery.sizeOf(context).width < _wideBreakpoint)
                PositionedDirectional(
                  end: 20,
                  bottom: MediaQuery.paddingOf(context).bottom +
                      _joinButtonGap,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _fabExtended,
                    builder: (context, extended, _) => _AddButton(
                      onPressed: _openAddMenu,
                      extended: extended,
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, {bool wide = false}) {
    final p = NexusScope.of(context);
    final subtitle = _isLoading
        ? context.l10n.loadingWorkspaces
        : context.l10n.workspacesActiveArchived(_activeCount, _archivedCount);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // One word: shrinks to fit instead of breaking mid-word.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  context.l10n.tabWorkspaces,
                  maxLines: 1,
                  style: AppTypography.asSerif(TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.15,
                    color: p.ink,
                  )),
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: NexusText.small(p)),
            ],
          ),
          ),
        ),
        if (wide && _workspaces.isNotEmpty) ...[
          _addButtons(stretch: false),
          const SizedBox(width: 16),
        ],
        NexusBadgeIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: context.l10n.notifications,
          onPressed: () => Navigator.push(
            context,
            nexusPushRoute((context) => const NotificationsScreen()),
          ),
        ),
        const SizedBox(width: 10),
        const CurrentUserAvatar(radius: 22),
      ],
    );
  }

  /// Join and Create as two labelled buttons: on wide screens in the
  /// header, and in the empty state everywhere (phones use the "+").
  Widget _addButtons({required bool stretch}) {
    final join = NexusButton(
      key: const ValueKey('workspaces-join'),
      label: context.l10n.joinWithCode,
      leadingIcon: Icons.vpn_key_outlined,
      tone: NexusButtonTone.soft,
      compact: !stretch,
      onPressed: _openJoinSheet,
    );
    final create = NexusButton(
      key: const ValueKey('workspaces-create'),
      label: context.l10n.createAWorkspace,
      leadingIcon: Icons.create_new_folder_outlined,
      compact: !stretch,
      onPressed: _openCreateSheet,
    );
    if (stretch) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [create, const SizedBox(height: 10), join],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [join, const SizedBox(width: 10), create],
    );
  }

  Widget _searchField(NexusPalette p) {
    return SizedBox(
      height: 48,
      child: TypingDirection(
        controller: _searchController,
        builder: (_, typingDirection) => TextField(
          textDirection: typingDirection,
        key: const ValueKey('workspaces-search'),
        controller: _searchController,
        onChanged: (v) => setState(() => _searchText = v.trim()),
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 15, color: p.ink),
        decoration: InputDecoration(
          hintText: context.l10n.searchWorkspaces,
          hintStyle: TextStyle(color: p.ink3),
          prefixIcon: Icon(Icons.search_rounded, color: p.ink3),
          suffixIcon: _searchText.isEmpty
              ? null
              : IconButton(
                  tooltip: context.l10n.clearSearch,
                  icon: Icon(Icons.close_rounded, color: p.ink3),
                  onPressed: () => setState(() {
                    _searchController.clear();
                    _searchText = '';
                  }),
                ),
          filled: true,
          fillColor: p.glassTop,
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.glassBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.glassBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.focusBorder, width: 1.5),
          ),
        ),
      )),
    );
  }

  Widget _filters() {
    return NexusSegmentedTabs(
      labels: [for (final f in WorkspaceFilter.values) f.label],
      counts: [
        for (final f in WorkspaceFilter.values)
          switch (f) {
            WorkspaceFilter.active => _activeCount,
            WorkspaceFilter.archived => _archivedCount,
            WorkspaceFilter.all => _workspaces.length,
          },
      ],
      selected: _filter.index,
      onChanged: (index) =>
          setState(() => _filter = WorkspaceFilter.values[index]),
    );
  }

  Widget _buildBody(BuildContext context) {
    final p = NexusScope.of(context);

    if (_isLoading && _workspaces.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: const [NexusListSkeleton()],
      );
    }

    if (_errorMessage != null && _workspaces.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: NexusErrorCard(
            title: context.l10n.couldNotRefreshWorkspaces,
            message: _errorMessage!,
            onRetry: _loadWorkspaces,
          ),
        ),
      );
    }

    final workspaces = _visibleWorkspaces;
    final bottomGap = MediaQuery.paddingOf(context).bottom +
        _joinButtonGap +
        _AddButton.size +
        24;

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      // Spacious and centred on large screens; 1, 2 or 3 columns.
      final side = width > _maxContent + 40 ? (width - _maxContent) / 2 : 20.0;
      final inner = width - side * 2;
      final columns = inner >= 1000 ? 3 : (inner >= 620 ? 2 : 1);
      final wide = width >= _wideBreakpoint;

      return RefreshIndicator(
        color: p.primary,
        onRefresh: _loadWorkspaces,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_savedAt != null && _errorMessage == null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                sliver: SliverToBoxAdapter(
                  child: OfflineBadge(
                    savedAt: _savedAt!,
                    now: _now,
                    onRetry: () => unawaited(_loadWorkspaces()),
                  ),
                ),
              ),
            if (_errorMessage != null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                sliver: SliverToBoxAdapter(
                  child: NexusErrorCard(
                    title: context.l10n.couldNotRefreshWorkspaces,
                    message: _errorMessage!,
                    onRetry: _loadWorkspaces,
                  ),
                ),
              ),
            if (_workspaces.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 16, side, 20),
                sliver: SliverToBoxAdapter(
                  child: wide
                      ? Row(
                          children: [
                            Expanded(child: _searchField(p)),
                            const SizedBox(width: 16),
                            SizedBox(width: 380, child: _filters()),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _searchField(p),
                            const SizedBox(height: 12),
                            _filters(),
                          ],
                        ),
                ),
              ),
            if (_workspaces.isEmpty)
              // First run: say what a workspace is and offer both ways in.
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 24, side, bottomGap),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: GlassSurface(
                        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(Icons.layers_outlined,
                                size: 32, color: p.primary),
                            const SizedBox(height: 12),
                            Text(
                              context.l10n.getStartedTitle,
                              textAlign: TextAlign.center,
                              style: AppTypography.asSerif(TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              )),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.l10n.getStartedBody,
                              textAlign: TextAlign.center,
                              style: NexusText.body(p),
                            ),
                            const SizedBox(height: 18),
                            _addButtons(stretch: true),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (workspaces.isEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 24, side, bottomGap),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded, size: 32, color: p.ink3),
                      const SizedBox(height: 10),
                      Text(
                        _searchText.isNotEmpty
                            ? context.l10n.noWorkspaceMatches(_searchText)
                            : context.l10n.noWorkspacesFound,
                        textAlign: TextAlign.center,
                        style: NexusText.strong(p),
                      ),
                      if (_searchText.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(() {
                            _searchController.clear();
                            _searchText = '';
                          }),
                          child: Text(context.l10n.clearSearch),
                        ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  side, 0, side, wide ? 40 : bottomGap),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 16,
                    mainAxisExtent: DetailedWorkspaceCard.classCardHeightFor(
                      MediaQuery.textScalerOf(context),
                    ),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    childCount: workspaces.length,
                    (context, index) {
                      final workspace = workspaces[index];
                      final latest = _latest[workspace.id];
                      return DetailedWorkspaceCard(
                        key: ValueKey(workspace.id),
                        workspace: workspace,
                        classCard: true,
                        latestTitle: latest?.title,
                        latestTime: latest?.createdAt,
                        onTap: () => _openOverview(workspace),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

/// Content width cap on large screens (cards stay readable, page spacious).
const double _maxContent = 1200;

/// From this width Join / Create sit in the header and the "+" hides.
const double _wideBreakpoint = 900;

/// Space between the tab bar and the floating "+" button.
const double _joinButtonGap = 12;

enum _AddChoice { join, create }

/// Floating "+" at the bottom right: the one entry point for joining or
/// creating a workspace (opens a small menu with both).
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed, this.extended = true});

  static const double size = NexusFab.height;

  final VoidCallback onPressed;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    return NexusFab(
      buttonKey: const ValueKey('workspace-add-button'),
      icon: Icons.add_rounded,
      label: context.l10n.addWorkspaceFab,
      semanticLabel: context.l10n.joinOrCreateAWorkspace,
      onPressed: onPressed,
      extended: extended,
    );
  }
}
