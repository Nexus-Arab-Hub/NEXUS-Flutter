import 'package:flutter/material.dart';
import '../models/course_model.dart';
import '../widgets/detailed_course_card.dart';

class CourseSearchDelegate extends SearchDelegate {
  /// The full, unfiltered course list to search against. The delegate is a
  /// separate full-screen route pushed on top of CoursesScreen, so it can't
  /// just tell the screen underneath to update — it has to render its own
  /// results using this list.
  final List<CourseModel> courses;

  /// Optional: still called so CoursesScreen can sync `_searchText` for
  /// when the user backs out of search (e.g. to keep the filter chips and
  /// search in sync). Not required for the search page itself to work.
  final Function(String) onSearch;

  CourseSearchDelegate({
    required this.courses,
    required this.onSearch,
  });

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
      icon: const Icon(Icons.arrow_back),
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
    // A distinct key per "state" is what drives AnimatedSwitcher to crossfade
    // instead of abruptly swapping content.
    final String stateKey;

    if (query.trim().isEmpty) {
      stateKey = 'hint';
      child = const Center(
        key: ValueKey('hint'),
        child: Text('Search by course name or instructor'),
      );
    } else {
      final lower = query.toLowerCase();
      final results = courses.where((course) {
        return course.title.toLowerCase().contains(lower) ||
            course.code.toLowerCase().contains(lower) ||
            course.instructor.name.toLowerCase().contains(lower);
      }).toList();

      if (results.isEmpty) {
        stateKey = 'empty-$query';
        child = Center(
          key: ValueKey(stateKey),
          child: Text('No courses found for "$query"'),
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
              child: DetailedCourseCard(course: results[index]),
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

class _StaggeredFadeInState extends State<_StaggeredFadeIn> with SingleTickerProviderStateMixin {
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
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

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