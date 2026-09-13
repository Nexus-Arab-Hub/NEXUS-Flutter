import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/detailed_workspace_card.dart';
import '../widgets/create_workspace_sheet.dart';
import '../widgets/join_workspace_sheet.dart';
import '../services/workspace_service.dart';
import '../search/workspace_search_delegate.dart';
import '../widgets/current_user_avatar.dart';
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
    await showSearch(
      context: context,
      delegate: WorkspaceSearchDelegate(
        workspaces: _workspaces,
        onSearch: (value) {
          setState(() {
            _searchText = value;
          });
        },
      ),
    );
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
      MaterialPageRoute(
        builder: (context) => WorkspaceOverviewScreen(workspace: workspace),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leadingWidth: 56,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16, top: 10, bottom: 10),
          child: Image.asset(
            'assets/images/logo.jpeg',
            fit: BoxFit.contain,
          ),
        ),
        title: const Text(
          'Workspaces',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded, color: Color(0xFF1A1C1E)),
            onPressed: _isLoading ? null : _openSearch,
          ),
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: Color(0xFF1A1C1E),
            ),
            onPressed: () {},
          ),
          const Padding(
            padding: EdgeInsets.only(right: 16.0, left: 4.0),
            child: CurrentUserAvatar(radius: 18),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: Color(0xFF7D0418),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF556066)),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadWorkspaces,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7D0418),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final workspaces = _visibleWorkspaces;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 10, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _openJoinSheet,
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: const Text('Join'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1A1C1E),
                        side: const BorderSide(color: Color(0xFFC9CDD1)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: const Color(0xFF7D0418),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _openCreateSheet,
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 32,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  itemCount: _filters.length,
                  itemBuilder: (context, index) {
                    final isSelected = _selectedFilter == index;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedFilter = index),
                      child: Container(
                        margin: const EdgeInsets.only(right: 28),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF7D0418)
                              : const Color(0xFFD8E4EB),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          _filters[index],
                          style: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : const Color(0xFF556066),
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
        if (workspaces.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text('No workspaces found'),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            sliver: SliverList.builder(
              itemCount: workspaces.length,
              itemBuilder: (context, index) {
                final workspace = workspaces[index];
                return DetailedWorkspaceCard(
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
