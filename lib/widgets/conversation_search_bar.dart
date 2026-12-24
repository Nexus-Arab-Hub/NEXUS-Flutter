import 'package:flutter/material.dart';

import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

class ConversationSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool loading;
  final VoidCallback? onRetry;
  final int matchCount;
  final int currentMatchIndex;

  const ConversationSearchBar({
    super.key,
    required this.controller,
    this.focusNode,
    required this.onChanged,
    required this.onClose,
    required this.onPrevious,
    required this.onNext,
    this.loading = false,
    this.onRetry,
    required this.matchCount,
    required this.currentMatchIndex,
  });

  @override
  Widget build(BuildContext context) {
    final searching = controller.text.trim().isNotEmpty;
    final nothing = searching && !loading && onRetry == null && matchCount == 0;
    final p = NexusScope.of(context);

    Widget arrow(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      tooltip: tip,
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      onPressed: onTap,
      icon: Icon(icon),
      color: p.ink,
      disabledColor: p.ink3.withValues(alpha: .5),
    );

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onClose,
                icon: Icon(Icons.chevron_left_rounded, color: p.ink, size: 28),
                tooltip: context.l10n.closeSearch,
              ),
              Expanded(
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: p.inputFocusFill,
                    borderRadius: BorderRadius.circular(NexusRadius.lg),
                    border: Border.all(color: p.focusBorder, width: 2),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 19, color: p.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TypingDirection(
                          controller: controller,
                          builder: (_, typingDirection) => TextField(
                            textDirection: typingDirection,
                            controller: controller,
                            focusNode: focusNode,
                            onChanged: onChanged,
                            cursorColor: p.focusBorder,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: context.l10n.searchInThisConversation,
                              hintStyle: TextStyle(
                                color: p.ink3,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ),
                      if (searching && (loading || matchCount > 0))
                        const SizedBox(width: 8),
                      if (searching && loading)
                        Semantics(
                          label: context.l10n.loading,
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.accent,
                            ),
                          ),
                        )
                      else if (searching && matchCount > 0)
                        Semantics(
                          liveRegion: true,
                          label: context.l10n.searchMatchPosition(
                            currentMatchIndex + 1,
                            matchCount,
                          ),
                          excludeSemantics: true,
                          child: Text(
                            '${currentMatchIndex + 1}/$matchCount',
                            key: const ValueKey('search-match-count'),
                            style: NexusText.small(p).copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // One match needs no arrows.
              if (searching && matchCount > 1) ...[
                arrow(
                  Icons.keyboard_arrow_up_rounded,
                  context.l10n.previousMatch,
                  onPrevious,
                ),
                arrow(
                  Icons.keyboard_arrow_down_rounded,
                  context.l10n.nextMatch,
                  onNext,
                ),
              ] else
                const SizedBox(width: 4),
            ],
          ),
          // A second line only when there is something to explain.
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(context.l10n.retry))
          else if (nothing)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text(
                context.l10n.searchLocalEmpty,
                style: NexusText.small(p).copyWith(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}
