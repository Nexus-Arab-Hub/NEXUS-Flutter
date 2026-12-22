import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../navigation/direct_chat_navigation.dart';
import 'nexus_ui/nexus_ui.dart';

/// The next step under a "Locked — Deadline passed" banner (C3): who to ask,
/// and a button that opens the chat with the instructor who set the task.
class LockedNextStep extends StatelessWidget {
  const LockedNextStep({
    super.key,
    required this.instructorId,
    this.resolveName,
    this.openChat = openDirectChat,
  });

  final String instructorId;

  /// Looks up the instructor's real name before the chat opens: a chat that
  /// does not exist yet is created with this name as its title, so the
  /// generic "Instructor" label is only the last resort.
  final Future<String?> Function(String userId)? resolveName;

  /// Opens (or creates, without sending anything) the direct chat. Tests
  /// pass a recorder here.
  final Future<void> Function(
    BuildContext context, {
    required String userId,
    required String name,
  }) openChat;

  Future<void> _open(BuildContext context, String id) async {
    final fallback = context.l10n.instructor;
    String? name;
    try {
      name = await resolveName?.call(id).timeout(const Duration(seconds: 6));
    } catch (_) {
      name = null;
    }
    if (!context.mounted) return;
    final shown = (name ?? '').trim();
    await openChat(
      context,
      userId: id,
      name: shown.isEmpty ? fallback : shown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final id = instructorId.trim();
    return Padding(
      padding: const EdgeInsets.only(top: NexusSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.lockedNextStep, style: NexusText.bodyM(p)),
          if (id.isNotEmpty) ...[
            const SizedBox(height: NexusSpace.sm),
            NexusMiniButton(
              key: const ValueKey('locked-message-instructor'),
              label: l10n.messageInstructor,
              icon: Icons.chat_bubble_outline_rounded,
              tone: NexusTone.maroon,
              onPressed: () => _open(context, id),
            ),
          ],
        ],
      ),
    );
  }
}
