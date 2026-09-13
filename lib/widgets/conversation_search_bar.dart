import 'package:flutter/material.dart';

import '../models/chat_models.dart';

class ConversationSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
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
    required this.matchCount,
    required this.currentMatchIndex,
  });

  @override
  Widget build(BuildContext context) {
    final hasMatches = matchCount > 0;
    final helperText = controller.text.trim().isEmpty
        ? 'Type to search messages'
        : hasMatches
            ? '${currentMatchIndex + 1} of $matchCount matches'
            : 'No matching messages';

    return Container(
      color: const Color(0xFFFAF9FC),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onClose,
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Color(0xFF1A1C1E),
                  size: 22,
                ),
                tooltip: 'Close search',
              ),
              Expanded(
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDEBF2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: kChatAccentColor,
                      width: 1.6,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onChanged: onChanged,
                    cursorColor: kChatAccentColor,
                    style: const TextStyle(
                      color: Color(0xFF1A1C1E),
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Search in this conversation',
                      hintStyle: TextStyle(
                        color: Color(0xFF556066),
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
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
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 18),
            child: Row(
              children: [
                Text(
                  helperText,
                  style: const TextStyle(
                    color: Color(0xFF556066),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: hasMatches ? onPrevious : null,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 20,
                    color: hasMatches
                        ? const Color(0xFF838786)
                        : const Color(0xFFC4C7C5),
                  ),
                  tooltip: 'Previous match',
                ),
                IconButton(
                  onPressed: hasMatches ? onNext : null,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: hasMatches
                        ? const Color(0xFF838786)
                        : const Color(0xFFC4C7C5),
                  ),
                  tooltip: 'Next match',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
