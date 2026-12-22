import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

import '../models/workspace_model.dart';
import '../widgets/detailed_workspace_card.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../utils/text_direction.dart';

/// Full-screen workspace search (replaces the Material SearchDelegate with
/// the glass design). Same matching rules as before: title, code or
/// instructor name. Pops with the tapped workspace (to open it), or null.
class WorkspaceSearchScreen extends StatefulWidget {
  /// The full, unfiltered workspace list to search against.
  final List<WorkspaceModel> workspaces;

  /// Called with the current query when the user goes back, so the list
  /// underneath can keep the same filter (as the old delegate did).
  final ValueChanged<String> onSearch;

  final String initialQuery;

  const WorkspaceSearchScreen({
    super.key,
    required this.workspaces,
    required this.onSearch,
    this.initialQuery = '',
  });

  @override
  State<WorkspaceSearchScreen> createState() => _WorkspaceSearchScreenState();
}

class _WorkspaceSearchScreenState extends State<WorkspaceSearchScreen> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialQuery);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _query => _controller.text;

  List<WorkspaceModel> get _results {
    final lower = _query.trim().toLowerCase();
    if (lower.isEmpty) return const [];
    return widget.workspaces.where((workspace) {
      return workspace.title.toLowerCase().contains(lower) ||
          workspace.code.toLowerCase().contains(lower) ||
          workspace.instructor.name.toLowerCase().contains(lower);
    }).toList();
  }

  void _back() {
    widget.onSearch(_query.trim());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            final results = _results;
            final hasQuery = _query.trim().isNotEmpty;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    children: [
                      NexusBackButton(onPressed: _back),
                      const SizedBox(width: 10),
                      Expanded(child: _searchField(p)),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: !hasQuery
                        ? _message(
                            p,
                            key: const ValueKey('hint'),
                            icon: Icons.search_rounded,
                            text: context.l10n.searchWorkspacesHint,
                          )
                        : results.isEmpty
                            ? _message(
                                p,
                                key: ValueKey('empty-$_query'),
                                icon: Icons.layers_clear_outlined,
                                text: 'No workspaces found for "$_query"',
                              )
                            : ListView(
                                key: ValueKey('results-$_query'),
                                padding:
                                    const EdgeInsets.fromLTRB(20, 0, 20, 24),
                                children: [
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 2, bottom: 10),
                                    child: Text(
                                      '${results.length} '
                                      '${results.length == 1 ? 'RESULT' : 'RESULTS'}',
                                      style: NexusText.over(p),
                                    ),
                                  ),
                                  for (var i = 0; i < results.length; i++)
                                    RiseIn(
                                      delay: Duration(
                                          milliseconds:
                                              (i * 40).clamp(0, 320)),
                                      offsetY: 10,
                                      child: DetailedWorkspaceCard(
                                        workspace: results[i],
                                        compact: true,
                                        onTap: () =>
                                            Navigator.pop(context, results[i]),
                                      ),
                                    ),
                                ],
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

  Widget _searchField(NexusPalette p) {
    final focused = _focus.hasFocus;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      height: 50,
      padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
      decoration: BoxDecoration(
        color: focused ? p.inputFocusFill : p.inputFill,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(
          color: focused ? p.focusBorder : p.inputBorder,
          width: focused ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded,
              size: 20, color: focused ? p.accent : p.ink3),
          const SizedBox(width: 10),
          Expanded(
            child: TypingDirection(
              controller: _controller,
              builder: (_, typingDirection) => TextField(
                textDirection: typingDirection,
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              cursorColor: p.focusBorder,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: p.ink,
              ),
              decoration: InputDecoration(
                hintText: context.l10n.searchWorkspaces,
                hintStyle: TextStyle(
                  fontSize: 15,
                  color: p.ink3.withValues(alpha: .8),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            )),
          ),
          if (_query.isNotEmpty)
            IconButton(
              tooltip: context.l10n.clearSearch,
              onPressed: () => setState(_controller.clear),
              icon: Icon(Icons.close_rounded, size: 18, color: p.ink3),
            ),
        ],
      ),
    );
  }

  Widget _message(
    NexusPalette p, {
    required Key key,
    required IconData icon,
    required String text,
  }) {
    return Align(
      key: key,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: GlassSurface(
          radius: 22,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              NexusIconTile(
                icon: icon,
                background: p.soft,
                foreground: p.softInk,
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(text, style: NexusText.body(p))),
            ],
          ),
        ),
      ),
    );
  }
}
