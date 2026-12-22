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
    final hasMatches = matchCount > 0;
    final helperText = controller.text.trim().isEmpty
        ? context.l10n.searchTypeToSearch
        : loading
        ? context.l10n.loading
        : hasMatches
        ? context.l10n.searchMatchPosition(currentMatchIndex + 1, matchCount)
        : context.l10n.searchLocalEmpty;

    final p = NexusScope.of(context);

    Widget arrow(IconData icon, String tip, VoidCallback? onTap) {
      return Tooltip(
        message: tip,
        child: SizedBox(
          width: 38,
          height: 38,
          child: GlassSurface(
            radius: 13,
            padding: EdgeInsets.zero,
            blurSigma: 10,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(NexusRadius.md),
                onTap: onTap,
                child: SizedBox.expand(
                  child: Center(
                    child: Icon(
                      icon,
                      size: 20,
                      color: onTap == null
                          ? p.ink3.withValues(alpha: .5)
                          : p.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 14, 8),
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
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 14),
            child: Row(
              children: [
                Expanded(
                  child: onRetry != null
                      ? TextButton(
                          onPressed: onRetry,
                          child: Text(context.l10n.retry),
                        )
                      : Text(
                          helperText,
                          style: NexusText.small(
                            p,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                ),
                arrow(
                  Icons.keyboard_arrow_up_rounded,
                  context.l10n.previousMatch,
                  hasMatches ? onPrevious : null,
                ),
                const SizedBox(width: 8),
                arrow(
                  Icons.keyboard_arrow_down_rounded,
                  context.l10n.nextMatch,
                  hasMatches ? onNext : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
