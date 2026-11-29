import 'dart:async';

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/detailed_workspace_card.dart';
import '../widgets/create_workspace_sheet.dart';
import '../widgets/edit_workspace_sheet.dart';
import '../widgets/join_workspace_sheet.dart';
import '../services/workspace_service.dart';
import '../search/workspace_search_screen.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'notifications_screen.dart';
import 'workspace_overview_screen.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    this.useParentBackdrop = false,
    this.service,
  });

  final bool useParentBackdrop;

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

class _WorkspaceScreenState extends State<WorkspaceScreen> {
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

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
    _loadWorkspaces();
  }

  @override
  void dispose() {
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
      final data = await _service.loadWorkspaces();
      await ClassroomColors.prepare(data.workspaces);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _workspaces = data.workspaces;
        _isLoading = false;
      });
      unawaited(_loadCounts(data.workspaces, generation));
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
        _errorMessage = 'Could not load workspaces.';
      });
    }
  }

  Future<void> _loadCounts(List<WorkspaceModel> workspaces, int generation) async {
    final pending = workspaces.where((w) => w.studentsCount == 0).iterator;
    Future<void> worker() async {
      while (mounted && generation == _loadGeneration && pending.moveNext()) {
        final workspace = pending.current;
        try {
          final result = await _service.listMembers(workspace.id, pageSize: 100);
          if (!mounted || generation != _loadGeneration) return;
          setState(() {
            _workspaces = [for (final w in _workspaces)
              if (w.id == workspace.id) w.copyWith(studentsCount: result.members.length) else w];
          });
        } catch (_) { /* Counts are optional; retain the loaded cards. */ }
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
            workspace.instructor.name.toLowerCase().contains(q);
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

  Future<void> _openSearch() async {
    final picked = await Navigator.push<WorkspaceModel>(
      context,
      nexusPushRoute(
        (context) => WorkspaceSearchScreen(
          workspaces: _workspaces,
          initialQuery: _searchText,
          onSearch: (value) {
            setState(() {
              _searchText = value;
            });
          },
        ),
      ),
    );

    if (picked != null && mounted) await _openOverview(picked);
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: RiseIn(child: _buildHeader(context)),
                    ),
                    Expanded(child: _buildBody(context)),
                  ],
                ),
                // Bottom-right, just above the tab bar (whose height is part
                // of the bottom padding: the bar is drawn over the page).
                Positioned(
                  right: 20,
                  bottom: MediaQuery.paddingOf(context).bottom +
                      _joinButtonGap,
                  child: _AddButton(onPressed: _openAddMenu),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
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
              Text(
                context.l10n.tabWorkspaces,
                style: AppTypography.asSerif(TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.56,
                  height: 1.15,
                  color: p.ink,
                )),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: NexusText.small(p)),
            ],
          ),
          ),
        ),
        NexusBadgeIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: context.l10n.notifications,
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
          child: RiseIn(
            child: GlassSurface(
              sheen: true,
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NexusIconTile(
                    icon: Icons.cloud_off_rounded,
                    background: p.soft,
                    foreground: p.softInk,
                    size: 56,
                    radius: 18,
                    iconSize: 26,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: NexusText.body(p),
                  ),
                  const SizedBox(height: 18),
                  NexusButton(
                    label: context.l10n.retry,
                    leadingIcon: Icons.refresh_rounded,
                    compact: true,
                    onPressed: _loadWorkspaces,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final workspaces = _visibleWorkspaces;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (_errorMessage != null)
          SliverToBoxAdapter(child: NexusErrorCard(
            title: context.l10n.couldNotRefreshWorkspaces, message: _errorMessage!,
            onRetry: _loadWorkspaces,
          )),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Join and Create live behind the floating "+".
                RiseIn(
                  delay: const Duration(milliseconds: 60),
                  child: NexusSearchBar(
                    hint: context.l10n.searchByNameOrInstructor,
                    query: _searchText,
                    onTap: _openSearch,
                    onClear: () => setState(() => _searchText = ''),
                  ),
                ),
                const SizedBox(height: 14),
                RiseIn(
                  delay: const Duration(milliseconds: 110),
                  child: NexusSegmentedTabs(
                    labels: [
                      for (final f in WorkspaceFilter.values) f.label,
                    ],
                    counts: [
                      for (final f in WorkspaceFilter.values)
                        switch (f) {
                          WorkspaceFilter.active => _activeCount,
                          WorkspaceFilter.archived => _archivedCount,
                          WorkspaceFilter.all => _workspaces.length,
                        },
                    ],
                    selected: _filter.index,
                    onChanged: (index) => setState(
                      () => _filter = WorkspaceFilter.values[index],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (workspaces.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              child: Align(
                alignment: Alignment.topCenter,
                child: RiseIn(
                  delay: const Duration(milliseconds: 160),
                  child: GlassSurface(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NexusIconTile(
                          icon: Icons.layers_outlined,
                          background: p.soft,
                          foreground: p.softInk,
                          size: 56,
                          radius: 18,
                          iconSize: 26,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.l10n.noWorkspacesFound,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.l10n.joinOneWithACodeOr,
                          textAlign: TextAlign.center,
                          style: NexusText.small(p),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              20, 0, 20,
              MediaQuery.paddingOf(context).bottom +
                  _joinButtonGap +
                  _AddButton.size +
                  16,
            ),
            sliver: SliverList.builder(
              itemCount: workspaces.length,
              itemBuilder: (context, index) {
                final workspace = workspaces[index];
                return DetailedWorkspaceCard(
                  key: ValueKey(workspace.id),
                  workspace: workspace,
                  onTap: () => _openOverview(workspace),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Space between the tab bar and the floating "+" button.
const double _joinButtonGap = 12;

/// The maroon gradient of the floating "+" button.
BoxDecoration _primaryDecoration(NexusPalette p, BorderRadius radius) =>
    BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [p.primaryTop, p.primary, p.primaryBottom],
        stops: const [0, .6, 1],
      ),
      boxShadow: [
        BoxShadow(
          color: p.primary.withValues(alpha: .32),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    );

enum _AddChoice { join, create }

/// Floating "+" at the bottom right: the one entry point for joining or
/// creating a workspace (opens a small menu with both).
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed});

  static const double size = 56;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      // Its own node: without it the label merged into the page's root.
      container: true,
      button: true,
      label: context.l10n.joinOrCreateAWorkspace,
      excludeSemantics: true,
      child: Tooltip(
        message: context.l10n.joinOrCreateAWorkspace,
        excludeFromSemantics: true,
        child: PressScale(
          pressedScale: .9,
          child: Container(
            key: const ValueKey('workspace-add-button'),
            width: size,
            height: size,
            decoration:
                _primaryDecoration(p, BorderRadius.circular(size / 2)),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                child: const Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
