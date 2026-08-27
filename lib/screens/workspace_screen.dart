import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/detailed_workspace_card.dart';
import '../services/workspace_service.dart';
import '../search/workspace_search_delegate.dart';
import 'profile_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int _selectedFilter = 0;

  final List<String> _filters = [
    'All Workspaces',
    'Active',
    'Archived',
  ];

  late final LocalWorkspaceService _service;
  late Future<WorkspaceData> _futureWorkspaces;

  final TextEditingController _searchController = TextEditingController();

  String _searchText = '';

  @override
  void initState() {
    super.initState();
    _service = LocalWorkspaceService();
    _futureWorkspaces = _service.loadWorkspaces();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 17.0, top: 12, bottom: 12),
          child: Image.asset('assets/images/logo.jpeg', fit: BoxFit.contain),
        ),
        title: const Text(
          'Workspace',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded, color: Color(0xFF1A1C1E)),
            onPressed: () async {
              final data = await _futureWorkspaces;
              if (!context.mounted) return;
              showSearch(
                context: context,
                delegate: WorkspaceSearchDelegate(
                  workspaces: data.workspaces,
                  onSearch: (value) {
                    setState(() {
                      _searchText = value;
                    });
                  },
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.notifications_none_rounded,
                color: Color(0xFF1A1C1E)),
            onPressed: () {},
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 4.0),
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
                child: const CircleAvatar(
                  radius: 18,
                  backgroundImage: AssetImage(
                    'assets/images/avatar.jpg',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 12),
          // Horizontal Filter Chips
          SizedBox(
            height: 38,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _filters.length,
              itemBuilder: (context, index) {
                final isSelected = _selectedFilter == index;
                return GestureDetector(
                  onTap: () => setState(() => _selectedFilter = index),
                  child: Container(
                    margin: const EdgeInsets.only(right: 40),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF7D0418)
                          : const Color(0xFFD8E4EB),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _filters[index],
                      style: TextStyle(
                        color:
                            isSelected ? Colors.white : const Color(0xFF556066),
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

          // Workspace List
          Expanded(
            child: FutureBuilder<WorkspaceData>(
              future: _futureWorkspaces,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Text(snapshot.error.toString()),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: Text('No workspaces found'),
                  );
                }

                List<WorkspaceModel> workspaces = snapshot.data!.workspaces;

                if (_searchText.isNotEmpty) {
                  workspaces = workspaces.where((workspace) {
                    return workspace.title
                            .toLowerCase()
                            .contains(_searchText.toLowerCase()) ||
                        workspace.code
                            .toLowerCase()
                            .contains(_searchText.toLowerCase()) ||
                        workspace.instructor.name
                            .toLowerCase()
                            .contains(_searchText.toLowerCase());
                  }).toList();
                }

                // Filter
                if (_selectedFilter == 1) {
                  workspaces = workspaces
                      .where(
                          (workspace) => workspace.status == TaskStatus.active)
                      .toList();
                }

                if (_selectedFilter == 2) {
                  workspaces = workspaces
                      .where((workspace) =>
                          workspace.status == TaskStatus.archived)
                      .toList();
                }

                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: workspaces.length,
                  itemBuilder: (context, index) {
                    return DetailedWorkspaceCard(
                      workspace: workspaces[index],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),

      // Floating Plus Button
      floatingActionButton: FloatingActionButton(
        onPressed: () {},
        backgroundColor: const Color(0xFF7D0418),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
      ),
    );
  }
}
