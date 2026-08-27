import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../widgets/detailed_workspace_card.dart';

class WorkspaceSearchDelegate extends SearchDelegate<WorkspaceModel?> {
  final List<WorkspaceModel> workspaces;
  final ValueChanged<String> onSearch;

  WorkspaceSearchDelegate({
    required this.workspaces,
    required this.onSearch,
  });

  @override
  String get searchFieldLabel => 'Search workspaces';

  List<WorkspaceModel> _filtered() {
    final q = query.trim().toLowerCase();

    if (q.isEmpty) {
      return workspaces;
    }

    return workspaces.where((workspace) {
      return workspace.title.toLowerCase().contains(q) ||
          workspace.code.toLowerCase().contains(q) ||
          workspace.instructor.name.toLowerCase().contains(q);
    }).toList();
  }

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);

    return theme.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: Color(0xFF1A1C1E)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(
          color: Color(0xFF838786),
          fontSize: 16,
        ),
        border: InputBorder.none,
      ),
      textTheme: theme.textTheme.copyWith(
        titleLarge: const TextStyle(
          color: Color(0xFF1A1C1E),
          fontSize: 16,
        ),
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    if (query.isEmpty) {
      return const [];
    }

    return [
      IconButton(
        icon: const Icon(Icons.clear_rounded, color: Color(0xFF1A1C1E)),
        onPressed: () {
          query = '';
          showSuggestions(context);
        },
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
      onPressed: () {
        close(context, null);
      },
    );
  }

  @override
  void close(BuildContext context, WorkspaceModel? result) {
    onSearch(query);
    super.close(context, result);
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildList();
  }

  Widget _buildList() {
    final results = _filtered();

    if (results.isEmpty) {
      return const Center(
        child: Text(
          'No workspaces found',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF556066),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      itemCount: results.length,
      itemBuilder: (context, index) {
        return DetailedWorkspaceCard(
          workspace: results[index],
        );
      },
    );
  }
}
