import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

import '../models/workspace_model.dart';
import '../widgets/detailed_workspace_card.dart';

class WorkspaceSearchDelegate extends SearchDelegate {
  /// The full, unfiltered workspace list to search against. The delegate is a
  /// separate full-screen route pushed on top of WorkspaceScreen, so it can't
  /// just tell the screen underneath to update — it has to render its own
  /// results using this list.
  final List<WorkspaceModel> workspaces;

  /// Optional: still called so WorkspaceScreen can sync `_searchText` for
  /// when the user backs out of search (e.g. to keep the filter chips and
  /// search in sync). Not required for the search page itself to work.
  final Function(String) onSearch;

  WorkspaceSearchDelegate({
    required this.workspaces,
    required this.onSearch,
  });

  @override
  String get searchFieldLabel => 'Search workspaces';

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
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear),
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
      icon: const Icon(Icons.chevron_left_rounded, size: 26),
      onPressed: () {
        onSearch(query);
        close(context, null);
      },
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildResultsList(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildResultsList(context);

  Widget _buildResultsList(BuildContext context) {
    Widget child;
    final String stateKey;

    if (query.trim().isEmpty) {
      stateKey = 'hint';
      child = Center(
        key: const ValueKey('hint'),
        child: Text(context.l10n.searchWorkspacesHint),
      );
    } else {
      final lower = query.toLowerCase();
      final results = workspaces.where((workspace) {
        return workspace.title.toLowerCase().contains(lower) ||
            workspace.code.toLowerCase().contains(lower) ||
            workspace.instructor.name.toLowerCase().contains(lower);
      }).toList();

      if (results.isEmpty) {
        stateKey = 'empty-$query';
        child = Center(
          key: ValueKey(stateKey),
          child: Text(context.l10n.noWorkspacesFoundFor(query)),
        );
      } else {
        stateKey = 'results-$query';
        child = ListView.builder(
          key: ValueKey(stateKey),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          itemCount: results.length,
          itemBuilder: (context, index) {
            return _StaggeredFadeIn(
              index: index,
              child: DetailedWorkspaceCard(workspace: results[index]),
            );
          },
        );
      }
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Wraps a search result card with a one-shot fade + slide-up entrance,
/// staggered by [index] so cards cascade in rather than all appearing at
/// once. Re-triggers naturally each time the list rebuilds (e.g. new
/// keystroke), which is what gives the "smooth as you type" feel.
class _StaggeredFadeIn extends StatefulWidget {
  final int index;
  final Widget child;

  const _StaggeredFadeIn({required this.index, required this.child});

  @override
  State<_StaggeredFadeIn> createState() => _StaggeredFadeInState();
}

class _StaggeredFadeInState extends State<_StaggeredFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero)
        .animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));

    // Cap the stagger so long lists don't take forever to finish animating.
    final delay = Duration(milliseconds: (widget.index * 40).clamp(0, 320));
    Future.delayed(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}
