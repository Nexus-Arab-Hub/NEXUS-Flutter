import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/detailed_workspace_card.dart';
import '../widgets/create_workspace_sheet.dart';
import '../widgets/join_workspace_sheet.dart';
import '../services/workspace_service.dart';
import '../search/workspace_search_screen.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'notifications_screen.dart';
import 'workspace_overview_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int _selectedFilter = 0;

  final List<String> _filters = [
    'Workspaces',
    'Active',
    'Archived',
  ];

  late final WorkspaceService _service;

  bool _isLoading = true;
  String? _errorMessage;
  List<WorkspaceModel> _workspaces = [];

  String _searchText = '';

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _loadWorkspaces();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspaces() async {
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
      final withCounts = await Future.wait(
        data.workspaces.map((workspace) async {
          if (workspace.studentsCount > 0) return workspace;
          try {
            final listed =
                await _service.listMembers(workspace.id, pageSize: 100);
            return workspace.copyWith(studentsCount: listed.members.length);
          } catch (_) {
            return workspace;
          }
        }),
      );

      if (!mounted) return;

      setState(() {
        _workspaces = withCounts;
        _isLoading = false;
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load workspaces.';
      });
    }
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

    if (_selectedFilter == 1) {
      workspaces = workspaces
          .where((workspace) => workspace.status == TaskStatus.active)
          .toList();
    }

    if (_selectedFilter == 2) {
      workspaces = workspaces
          .where((workspace) => workspace.status == TaskStatus.archived)
          .toList();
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

  Future<void> _openJoinSheet() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const JoinWorkspaceSheet(),
    );

    if (code == null || !mounted) return;

    try {
      final joined = await _service.joinWorkspace(code);

      if (!mounted) return;

      setState(() {
        final exists = _workspaces.any((w) => w.id == joined.id);
        _workspaces = exists
            ? _workspaces.map((w) => w.id == joined.id ? joined : w).toList()
            : [joined, ..._workspaces];
        _selectedFilter = 0;
      });

      _showMessage('Joined ${joined.title}.');
      await _openOverview(joined);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not join the workspace.');
    }
  }

  Future<void> _openOverview(WorkspaceModel workspace) async {
    final result = await Navigator.push<WorkspaceOverviewResult>(
      context,
      nexusPushRoute(
        (context) => WorkspaceOverviewScreen(workspace: workspace),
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
    final result = await showModalBottomSheet<CreateWorkspaceResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const CreateWorkspaceSheet(),
    );

    if (result == null || !mounted) return;

    try {
      final created = await _service.createWorkspace(
        name: result.name,
        description: result.description,
      );

      if (!mounted) return;

      setState(() {
        _workspaces = [created, ..._workspaces];
        _selectedFilter = 0;
      });

      _showMessage('Workspace created.');
      await _openOverview(created);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not create the workspace.');
    }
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
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: RiseIn(child: _buildHeader(context)),
                ),
                Expanded(child: _buildBody(context)),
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
        ? 'Loading your workspaces…'
        : '$_activeCount active · $_archivedCount archived';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Workspaces',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.56,
                  height: 1.15,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: NexusText.small(p)),
            ],
          ),
        ),
        NexusBadgeIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Notifications',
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

    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: p.primary),
      );
    }

    if (_errorMessage != null) {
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
                    label: 'Retry',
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
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // search + join + create
                RiseIn(
                  delay: const Duration(milliseconds: 60),
                  child: Row(
                    children: [
                      Expanded(
                        child: NexusSearchBar(
                          hint: 'Search by name or instructor',
                          query: _searchText,
                          onTap: _openSearch,
                          onClear: () => setState(() => _searchText = ''),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GlassIconButton(
                        icon: const Icon(Icons.login_rounded),
                        tooltip: 'Join a workspace',
                        onPressed: _openJoinSheet,
                      ),
                      const SizedBox(width: 10),
                      _CreateButton(onPressed: _openCreateSheet),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                RiseIn(
                  delay: const Duration(milliseconds: 110),
                  child: NexusSegmentedTabs(
                    labels: _filters
                        .map((f) => f == 'Workspaces' ? 'All' : f)
                        .toList(),
                    counts: [
                      _workspaces.length,
                      _activeCount,
                      _archivedCount,
                    ],
                    selected: _selectedFilter,
                    onChanged: (index) =>
                        setState(() => _selectedFilter = index),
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
                          'No workspaces found',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Join one with a code or create your own.',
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
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            sliver: SliverList.builder(
              itemCount: workspaces.length,
              itemBuilder: (context, index) {
                final workspace = workspaces[index];
                return RiseIn(
                  key: ValueKey('ws-${workspace.id}-$_selectedFilter'),
                  delay: Duration(milliseconds: 150 + (index.clamp(0, 6)) * 60),
                  child: DetailedWorkspaceCard(
                    workspace: workspace,
                    onTap: () => _openOverview(workspace),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Maroon glass "+" button (create workspace).
class _CreateButton extends StatelessWidget {
  const _CreateButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Tooltip(
      message: 'Create a workspace',
      child: PressScale(
        pressedScale: .9,
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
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
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onPressed,
              child: const Icon(Icons.add_rounded,
                  color: Colors.white, size: 26),
            ),
          ),
        ),
      ),
    );
  }
}
